from __future__ import annotations

import uuid
from datetime import UTC, datetime

import redis.asyncio as redis_async
from fastapi import Request, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.reports.schemas import (
    CreateProductReportRequest,
    MyReportDetailResponse,
    MyReportListItem,
    ReportCreatedResponse,
)
from app.models.product import Product, ProductStatus
from app.models.report import Report, ReportStatus, ReportTargetType
from app.models.user import User
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.permissions import ensure_not_self, ensure_owner
from app.shared.rate_limit import enforce_report_rate_limit
from app.shared.urls import build_file_content_url


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _cover_url(request: Request, product: Product) -> str | None:
    if not product.images:
        return None
    for image in product.images:
        if image.is_cover:
            return build_file_content_url(request, image.file_id)
    return build_file_content_url(request, product.images[0].file_id)


async def create_product_report(
    session: AsyncSession,
    redis_client: redis_async.Redis,
    request: Request,
    current_user: User,
    payload: CreateProductReportRequest,
) -> ReportCreatedResponse:
    """Tạo báo cáo vi phạm cho tin đăng kèm snapshot công khai và kiểm soát tần suất."""
    product = (
        await session.execute(
            select(Product)
            .options(selectinload(Product.images))
            .where(Product.id == payload.product_id)
        )
    ).scalar_one_or_none()
    if product is None or product.status == ProductStatus.DELETED:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Không tìm thấy tin đăng để báo cáo.",
        )

    ensure_not_self(
        current_user,
        product.seller_id,
        status_code=status.HTTP_400_BAD_REQUEST,
        code="REPORT_INVALID_TARGET",
        message="Bạn không thể tự báo cáo tin đăng của chính mình.",
    )

    existing_pending = (
        await session.execute(
            select(Report.id)
            .where(
                Report.reporter_id == current_user.id,
                Report.target_type == ReportTargetType.PRODUCT,
                Report.target_id == product.id,
                Report.status == ReportStatus.PENDING,
            )
            .limit(1)
        )
    ).scalar_one_or_none()
    if existing_pending is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="REPORT_ALREADY_PENDING",
            message="Bạn đã gửi báo cáo đang chờ xử lý cho tin đăng này.",
        )

    # Kiểm tra và tiêu thụ hạn mức 10 báo cáo / 24 giờ sau khi vượt qua các kiểm tra nghiệp vụ
    await enforce_report_rate_limit(redis_client, current_user.id)

    snapshot_json = {
        "title": product.title,
        "price_vnd": product.price_vnd,
        "condition": product.condition.value,
        "area": product.area,
        "status": product.status.value,
        "cover_image_url": _cover_url(request, product),
    }

    report = Report(
        reporter_id=current_user.id,
        target_type=ReportTargetType.PRODUCT,
        target_id=product.id,
        target_owner_id=product.seller_id,
        reason_code=payload.reason.value,
        description=payload.description,
        snapshot_json=snapshot_json,
        status=ReportStatus.PENDING,
    )
    session.add(report)
    await session.flush()
    await session.commit()

    return ReportCreatedResponse(
        id=report.id,
        product_id=report.target_id,
        reason=report.reason_code,
        status=report.status,
        created_at=_ensure_utc(report.created_at),
    )


async def list_my_reports(
    session: AsyncSession,
    current_user: User,
    pagination: PaginationQuery,
) -> tuple[list[MyReportListItem], dict[str, int]]:
    """Liệt kê danh sách báo cáo do người dùng hiện tại gửi."""
    total_items = int(
        (
            await session.execute(
                select(func.count(Report.id)).where(Report.reporter_id == current_user.id)
            )
        ).scalar_one()
    )

    reports = (
        (
            await session.execute(
                select(Report)
                .where(Report.reporter_id == current_user.id)
                .order_by(Report.created_at.desc(), Report.id.desc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        MyReportListItem(
            id=item.id,
            product_id=item.target_id,
            product_title_snapshot=str(item.snapshot_json.get("title", "")),
            reason=item.reason_code,
            status=item.status,
            created_at=_ensure_utc(item.created_at),
            resolved_at=_ensure_utc(item.resolved_at) if item.resolved_at is not None else None,
        )
        for item in reports
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def get_my_report_detail(
    session: AsyncSession,
    current_user: User,
    report_id: uuid.UUID,
) -> MyReportDetailResponse:
    """Xem chi tiết một báo cáo thuộc chính người báo cáo."""
    report = (
        await session.execute(select(Report).where(Report.id == report_id))
    ).scalar_one_or_none()
    if report is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="REPORT_NOT_FOUND",
            message="Không tìm thấy báo cáo.",
        )

    ensure_owner(
        current_user,
        report.reporter_id,
        code="FORBIDDEN",
        message="Bạn chỉ có thể xem chi tiết báo cáo do chính mình gửi.",
    )

    return MyReportDetailResponse(
        id=report.id,
        product_id=report.target_id,
        reason=report.reason_code,
        description=report.description,
        status=report.status,
        created_at=_ensure_utc(report.created_at),
        resolution_note=report.resolution_note,
    )

from __future__ import annotations

import uuid
from datetime import UTC, datetime

from fastapi import status
from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.admin.schemas import (
    AdminBanUserRequest,
    AdminBanUserResponse,
    AdminReportDetailResponse,
    AdminReporterSummary,
    AdminReportListItem,
    AdminResolveAction,
    AdminResolveReportRequest,
    AdminResolveReportResponse,
    AdminRestoreProductRequest,
    AdminRestoreProductResponse,
    AdminTargetSummary,
)
from app.models.admin_audit_log import AdminAuditLog
from app.models.product import Product, ProductStatus
from app.models.refresh_session import RefreshSession
from app.models.report import Report, ReportStatus
from app.models.user import User, UserStatus
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.permissions import ensure_not_self


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


async def list_admin_reports(
    session: AsyncSession,
    pagination: PaginationQuery,
    *,
    report_status: ReportStatus | None = None,
) -> tuple[list[AdminReportListItem], dict[str, int]]:
    """Liệt kê danh sách báo cáo vi phạm cho quản trị viên (ưu tiên FIFO theo thời gian tạo)."""
    filters = []
    if report_status is not None:
        filters.append(Report.status == report_status)

    total_items = int(
        (await session.execute(select(func.count(Report.id)).where(*filters))).scalar_one()
    )
    reports = (
        (
            await session.execute(
                select(Report)
                .where(*filters)
                .order_by(Report.created_at.asc(), Report.id.asc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        AdminReportListItem(
            id=item.id,
            target_type=item.target_type,
            target_id=item.target_id,
            reason=item.reason_code,
            status=item.status,
            created_at=_ensure_utc(item.created_at),
        )
        for item in reports
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def get_admin_report_detail(
    session: AsyncSession,
    report_id: uuid.UUID,
) -> AdminReportDetailResponse:
    """Xem chi tiết báo cáo kèm snapshot công khai và trạng thái hiện tại của tin bị báo cáo."""
    report = (
        await session.execute(
            select(Report).options(selectinload(Report.reporter)).where(Report.id == report_id)
        )
    ).scalar_one_or_none()
    if report is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="REPORT_NOT_FOUND",
            message="Không tìm thấy báo cáo.",
        )

    product = (
        await session.execute(select(Product).where(Product.id == report.target_id))
    ).scalar_one_or_none()
    target_status = product.status.value if product is not None else "UNKNOWN"

    return AdminReportDetailResponse(
        id=report.id,
        reporter=AdminReporterSummary(
            display_name=report.reporter.display_name,
            joined_at=_ensure_utc(report.reporter.created_at),
        ),
        target=AdminTargetSummary(
            type=report.target_type,
            id=report.target_id,
            status=target_status,
        ),
        snapshot=dict(report.snapshot_json),
        reason=report.reason_code,
        description=report.description,
        status=report.status,
    )


async def resolve_report(
    session: AsyncSession,
    admin_user: User,
    report_id: uuid.UUID,
    payload: AdminResolveReportRequest,
) -> AdminResolveReportResponse:
    """Xử lý báo cáo vi phạm, cập nhật tin/tài khoản và ghi nhật ký kiểm duyệt trong 1 transaction."""
    report = (
        await session.execute(select(Report).where(Report.id == report_id).with_for_update())
    ).scalar_one_or_none()
    if report is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="REPORT_NOT_FOUND",
            message="Không tìm thấy báo cáo.",
        )

    if report.status != ReportStatus.PENDING:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="REPORT_ALREADY_RESOLVED",
            message="Báo cáo này đã được xử lý trước đó.",
        )

    product = (
        await session.execute(
            select(Product).where(Product.id == report.target_id).with_for_update()
        )
    ).scalar_one_or_none()
    if product is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Không tìm thấy tin đăng gắn với báo cáo.",
        )

    owner = (
        await session.execute(
            select(User).where(User.id == report.target_owner_id).with_for_update()
        )
    ).scalar_one_or_none()
    if owner is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="USER_NOT_FOUND",
            message="Không tìm thấy chủ sở hữu tin đăng.",
        )

    now = datetime.now(UTC)

    if payload.action == AdminResolveAction.REJECT_REPORT:
        report.status = ReportStatus.REJECTED
    elif payload.action == AdminResolveAction.REMOVE_PRODUCT:
        report.status = ReportStatus.RESOLVED
        product.status = ProductStatus.BLOCKED
        product.blocked_reason = payload.note
        product.updated_at = now
    elif payload.action == AdminResolveAction.REMOVE_PRODUCT_AND_BAN_OWNER:
        ensure_not_self(
            admin_user,
            owner.id,
            status_code=status.HTTP_409_CONFLICT,
            code="ADMIN_SELF_BAN_FORBIDDEN",
            message="Quản trị viên không thể tự khóa tài khoản của chính mình.",
        )
        report.status = ReportStatus.RESOLVED
        product.status = ProductStatus.BLOCKED
        product.blocked_reason = payload.note
        product.updated_at = now

        owner.status = UserStatus.BANNED
        owner.ban_reason = payload.note
        owner.banned_at = now
        owner.updated_at = now
        await session.execute(
            update(RefreshSession)
            .where(RefreshSession.user_id == owner.id, RefreshSession.revoked_at.is_(None))
            .values(revoked_at=now)
        )

    report.resolution_note = payload.note
    report.resolved_by = admin_user.id
    report.resolved_at = now

    session.add(
        AdminAuditLog(
            admin_id=admin_user.id,
            action=payload.action.value,
            target_type=report.target_type.value,
            target_id=report.target_id,
            report_id=report.id,
            note=payload.note,
        )
    )
    await session.commit()

    return AdminResolveReportResponse(
        report_id=report.id,
        report_status=report.status,
        action=payload.action,
        product_status=product.status,
        owner_status=owner.status,
        resolved_at=now,
    )


async def ban_user(
    session: AsyncSession,
    admin_user: User,
    target_user_id: uuid.UUID,
    payload: AdminBanUserRequest,
) -> AdminBanUserResponse:
    """Khóa tài khoản người dùng vi phạm, thu hồi phiên đăng nhập và ghi audit log."""
    ensure_not_self(
        admin_user,
        target_user_id,
        status_code=status.HTTP_409_CONFLICT,
        code="ADMIN_SELF_BAN_FORBIDDEN",
        message="Quản trị viên không thể tự khóa tài khoản của chính mình.",
    )

    target = (
        await session.execute(select(User).where(User.id == target_user_id).with_for_update())
    ).scalar_one_or_none()
    if target is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="USER_NOT_FOUND",
            message="Không tìm thấy người dùng.",
        )

    now = datetime.now(UTC)
    target.status = UserStatus.BANNED
    target.ban_reason = payload.reason
    target.banned_at = now
    target.updated_at = now

    await session.execute(
        update(RefreshSession)
        .where(RefreshSession.user_id == target.id, RefreshSession.revoked_at.is_(None))
        .values(revoked_at=now)
    )

    session.add(
        AdminAuditLog(
            admin_id=admin_user.id,
            action="BAN_USER",
            target_type="USER",
            target_id=target.id,
            report_id=None,
            note=payload.reason,
        )
    )
    await session.commit()

    return AdminBanUserResponse(
        user_id=target.id,
        status=target.status,
        ban_reason=payload.reason,
        banned_at=now,
    )


async def restore_blocked_product(
    session: AsyncSession,
    admin_user: User,
    product_id: uuid.UUID,
    payload: AdminRestoreProductRequest | None = None,
) -> AdminRestoreProductResponse:
    """Khôi phục tin đăng bị gỡ nhầm (từ BLOCKED về AVAILABLE) và ghi audit log."""
    product = (
        await session.execute(select(Product).where(Product.id == product_id).with_for_update())
    ).scalar_one_or_none()
    if product is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Không tìm thấy tin đăng.",
        )

    if product.status != ProductStatus.BLOCKED:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="ADMIN_ACTION_INVALID",
            message="Chỉ có thể khôi phục tin đăng đang ở trạng thái bị gỡ (BLOCKED).",
        )

    now = datetime.now(UTC)
    product.status = ProductStatus.AVAILABLE
    product.blocked_reason = None
    product.updated_at = now

    note = payload.note if payload is not None else None
    session.add(
        AdminAuditLog(
            admin_id=admin_user.id,
            action="RESTORE_PRODUCT",
            target_type="PRODUCT",
            target_id=product.id,
            report_id=None,
            note=note,
        )
    )
    await session.commit()

    return AdminRestoreProductResponse(
        product_id=product.id,
        status=product.status,
        restored_at=now,
    )

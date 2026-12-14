from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.features.admin.schemas import (
    AdminBanUserRequest,
    AdminBanUserResponse,
    AdminReportDetailResponse,
    AdminReportListItem,
    AdminResolveReportRequest,
    AdminResolveReportResponse,
    AdminRestoreProductRequest,
    AdminRestoreProductResponse,
)
from app.features.admin.service import (
    ban_user,
    get_admin_report_detail,
    list_admin_reports,
    resolve_report,
    restore_blocked_product,
)
from app.models.report import ReportStatus
from app.models.user import User
from app.shared.dependencies import require_admin
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/reports", response_model=SuccessResponse[list[AdminReportListItem]])
async def get_admin_reports(
    request: Request,
    pagination: PaginationDep,
    _admin: Annotated[User, Depends(require_admin)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
    report_status: Annotated[ReportStatus | None, Query(alias="status")] = None,
) -> SuccessResponse[list[AdminReportListItem]]:
    items, meta = await list_admin_reports(
        session=session,
        pagination=pagination,
        report_status=report_status,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.get("/reports/{report_id}", response_model=SuccessResponse[AdminReportDetailResponse])
async def get_admin_report_by_id(
    report_id: uuid.UUID,
    request: Request,
    _admin: Annotated[User, Depends(require_admin)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[AdminReportDetailResponse]:
    data = await get_admin_report_detail(session=session, report_id=report_id)
    return build_success_response(data=data, request=request)


@router.post(
    "/reports/{report_id}/resolve",
    response_model=SuccessResponse[AdminResolveReportResponse],
)
async def post_resolve_report(
    report_id: uuid.UUID,
    payload: AdminResolveReportRequest,
    request: Request,
    admin_user: Annotated[User, Depends(require_admin)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[AdminResolveReportResponse]:
    data = await resolve_report(
        session=session,
        admin_user=admin_user,
        report_id=report_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.post(
    "/users/{user_id}/ban",
    response_model=SuccessResponse[AdminBanUserResponse],
)
async def post_ban_user(
    user_id: uuid.UUID,
    payload: AdminBanUserRequest,
    request: Request,
    admin_user: Annotated[User, Depends(require_admin)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[AdminBanUserResponse]:
    data = await ban_user(
        session=session,
        admin_user=admin_user,
        target_user_id=user_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.post(
    "/products/{product_id}/restore",
    response_model=SuccessResponse[AdminRestoreProductResponse],
)
async def post_restore_product(
    product_id: uuid.UUID,
    request: Request,
    admin_user: Annotated[User, Depends(require_admin)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
    payload: AdminRestoreProductRequest | None = None,
) -> SuccessResponse[AdminRestoreProductResponse]:
    data = await restore_blocked_product(
        session=session,
        admin_user=admin_user,
        product_id=product_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)

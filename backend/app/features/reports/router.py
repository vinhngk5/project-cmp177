from __future__ import annotations

import uuid
from typing import Annotated

import redis.asyncio as redis_async
from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.core.redis import get_redis_client
from app.features.reports.schemas import (
    CreateProductReportRequest,
    MyReportDetailResponse,
    MyReportListItem,
    ReportCreatedResponse,
)
from app.features.reports.service import (
    create_product_report,
    get_my_report_detail,
    list_my_reports,
)
from app.models.user import User
from app.shared.dependencies import get_current_active_user
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["reports"])


@router.post(
    "/reports/products",
    response_model=SuccessResponse[ReportCreatedResponse],
    status_code=status.HTTP_201_CREATED,
)
async def post_product_report(
    payload: CreateProductReportRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
    redis_client: Annotated[redis_async.Redis, Depends(get_redis_client)],
) -> SuccessResponse[ReportCreatedResponse]:
    data = await create_product_report(
        session=session,
        redis_client=redis_client,
        request=request,
        current_user=current_user,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.get("/me/reports", response_model=SuccessResponse[list[MyReportListItem]])
async def get_my_reports(
    request: Request,
    pagination: PaginationDep,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[MyReportListItem]]:
    items, meta = await list_my_reports(
        session=session,
        current_user=current_user,
        pagination=pagination,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.get("/me/reports/{report_id}", response_model=SuccessResponse[MyReportDetailResponse])
async def get_my_report_by_id(
    report_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[MyReportDetailResponse]:
    data = await get_my_report_detail(
        session=session,
        current_user=current_user,
        report_id=report_id,
    )
    return build_success_response(data=data, request=request)

from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.features.profile import service
from app.features.profile.schemas import (
    MyProfileResponse,
    PublicProfileResponse,
    UpdateMyProfileRequest,
)
from app.models.user import User
from app.shared.dependencies import get_current_active_user, get_optional_user
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(prefix="/users", tags=["Profile"])


@router.get(
    "/me",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[MyProfileResponse],
    summary="Xem hồ sơ cá nhân của tài khoản đang đăng nhập",
)
async def get_my_profile(
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
) -> SuccessResponse[MyProfileResponse]:
    data = service.get_my_profile(request, current_user)
    return build_success_response(data=data, request=request)


@router.patch(
    "/me",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[MyProfileResponse],
    summary="Cập nhật hồ sơ cá nhân của tài khoản đang đăng nhập",
)
async def update_my_profile(
    request: Request,
    payload: UpdateMyProfileRequest,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[MyProfileResponse]:
    data = await service.update_my_profile(request, session, current_user, payload)
    return build_success_response(data=data, request=request)


@router.get(
    "/{user_id}",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[PublicProfileResponse],
    summary="Xem hồ sơ công khai của người dùng kèm thống kê đánh giá",
)
async def get_public_profile(
    request: Request,
    user_id: uuid.UUID,
    session: Annotated[AsyncSession, Depends(get_read_session)],
    viewer: Annotated[User | None, Depends(get_optional_user)],
) -> SuccessResponse[PublicProfileResponse]:
    data = await service.get_public_profile(request, session, user_id, viewer)
    return build_success_response(data=data, request=request)

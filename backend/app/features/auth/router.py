from __future__ import annotations

from typing import Annotated

import redis.asyncio as redis_async
from fastapi import APIRouter, BackgroundTasks, Depends, Request, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_write_session
from app.core.redis import get_redis_client
from app.features.auth import service
from app.features.auth.schemas import (
    AuthUserResponse,
    ForgotPasswordRequest,
    ForgotPasswordResponseData,
    LoginRequest,
    LoginResponseData,
    LogoutRequest,
    RefreshRequest,
    RefreshResponseData,
    RegisterRequest,
    RegisterResponseData,
    ResetPasswordRequest,
    ResetPasswordResponseData,
)
from app.models.user import User
from app.shared.dependencies import get_current_active_user, get_current_user
from app.shared.email import send_password_reset_email
from app.shared.rate_limit import get_client_ip
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(prefix="/auth", tags=["Auth"])


@router.post(
    "/register",
    status_code=status.HTTP_201_CREATED,
    response_model=SuccessResponse[RegisterResponseData],
    summary="Đăng ký tài khoản mới",
)
async def register(
    request: Request,
    payload: RegisterRequest,
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[RegisterResponseData]:
    data = await service.register_user(session, payload)
    return build_success_response(data=data, request=request)


@router.post(
    "/login",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[LoginResponseData],
    summary="Đăng nhập bằng email và mật khẩu",
)
async def login(
    request: Request,
    payload: LoginRequest,
    session: Annotated[AsyncSession, Depends(get_write_session)],
    redis: Annotated[redis_async.Redis, Depends(get_redis_client)],
) -> SuccessResponse[LoginResponseData]:
    client_ip = get_client_ip(request)
    data = await service.login_user(session, redis, client_ip, payload)
    return build_success_response(data=data, request=request)


@router.post(
    "/refresh",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[RefreshResponseData],
    summary="Làm mới Access Token và xoay vòng Refresh Token",
)
async def refresh(
    request: Request,
    payload: RefreshRequest,
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[RefreshResponseData]:
    data = await service.refresh_access_token(session, payload)
    return build_success_response(data=data, request=request)


@router.post(
    "/logout",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Đăng xuất và thu hồi phiên refresh hiện tại",
)
async def logout(
    payload: LogoutRequest,
    current_user: Annotated[User, Depends(get_current_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> Response:
    await service.logout_user(session, current_user, payload)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get(
    "/me",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[AuthUserResponse],
    summary="Lấy thông tin tài khoản đang đăng nhập",
)
async def get_me(
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
) -> SuccessResponse[AuthUserResponse]:
    data = service.get_current_user_profile(current_user)
    return build_success_response(data=data, request=request)


@router.post(
    "/password/forgot",
    status_code=status.HTTP_202_ACCEPTED,
    response_model=SuccessResponse[ForgotPasswordResponseData],
    summary="Yêu cầu gửi email đặt lại mật khẩu",
)
async def forgot_password(
    request: Request,
    payload: ForgotPasswordRequest,
    background_tasks: BackgroundTasks,
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[ForgotPasswordResponseData]:
    data, email_delivery = await service.request_password_reset(session, payload)
    if email_delivery is not None:
        recipient_email, reset_token = email_delivery
        background_tasks.add_task(send_password_reset_email, recipient_email, reset_token)
    return build_success_response(data=data, request=request)


@router.post(
    "/password/reset",
    status_code=status.HTTP_200_OK,
    response_model=SuccessResponse[ResetPasswordResponseData],
    summary="Đặt lại mật khẩu mới bằng token dùng một lần",
)
async def reset_password(
    request: Request,
    payload: ResetPasswordRequest,
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[ResetPasswordResponseData]:
    data = await service.reset_password(session, payload)
    return build_success_response(data=data, request=request)

from __future__ import annotations

from typing import Annotated

from fastapi import Depends, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session
from app.core.security import InvalidTokenError, TokenExpiredError, decode_access_token
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException

_bearer_scheme = HTTPBearer(auto_error=False)


async def _resolve_user_from_credentials(
    credentials: HTTPAuthorizationCredentials,
    session: AsyncSession,
) -> User:
    if credentials.scheme.lower() != "bearer" or not credentials.credentials:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token xác thực không hợp lệ.",
        )

    try:
        payload = decode_access_token(credentials.credentials)
    except TokenExpiredError as exc:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="TOKEN_EXPIRED",
            message="Phiên đăng nhập đã hết hạn. Vui lòng làm mới token.",
        ) from exc
    except InvalidTokenError as exc:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token xác thực không hợp lệ.",
        ) from exc

    stmt = select(User).where(User.id == payload.sub)
    result = await session.execute(stmt)
    user = result.scalar_one_or_none()
    if user is None:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token xác thực không hợp lệ.",
        )

    return user


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer_scheme)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> User:
    """Xác thực Bearer JWT và trả về người dùng tương ứng trong hệ thống."""
    if credentials is None:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_REQUIRED",
            message="Vui lòng đăng nhập để tiếp tục.",
        )
    return await _resolve_user_from_credentials(credentials, session)


async def get_current_active_user(
    current_user: Annotated[User, Depends(get_current_user)],
) -> User:
    """Đảm bảo người dùng hiện tại chưa bị khóa tài khoản."""
    if current_user.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )
    return current_user


async def get_optional_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer_scheme)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> User | None:
    """Trả về người dùng đang đăng nhập nếu có header Bearer, ngược lại trả None cho khách."""
    if credentials is None:
        return None
    user = await _resolve_user_from_credentials(credentials, session)
    if user.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )
    return user


async def require_admin(
    current_user: Annotated[User, Depends(get_current_active_user)],
) -> User:
    """Chỉ cho phép tài khoản có vai trò quản trị viên tiếp tục."""
    if current_user.role != UserRole.ADMIN:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ADMIN_REQUIRED",
            message="Bạn không có quyền thực hiện thao tác quản trị.",
        )
    return current_user

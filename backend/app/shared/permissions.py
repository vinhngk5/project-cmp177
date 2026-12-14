from __future__ import annotations

import uuid

from fastapi import status

from app.models.user import User, UserRole
from app.shared.exceptions import AppException


def ensure_owner(
    current_user: User,
    owner_id: uuid.UUID,
    *,
    allow_admin: bool = False,
    code: str = "FORBIDDEN",
    message: str = "Bạn không có quyền thao tác trên tài nguyên này.",
) -> None:
    """Đảm bảo người dùng hiện tại là chủ sở hữu tài nguyên (hoặc quản trị viên nếu được phép)."""
    if current_user.id == owner_id:
        return
    if allow_admin and current_user.role == UserRole.ADMIN:
        return
    raise AppException(
        status_code=status.HTTP_403_FORBIDDEN,
        code=code,
        message=message,
    )


def ensure_conversation_participant(
    current_user: User,
    buyer_id: uuid.UUID,
    seller_id: uuid.UUID,
    *,
    message: str = "Bạn không có quyền truy cập hội thoại này.",
) -> None:
    """Đảm bảo người dùng hiện tại là một trong hai bên tham gia hội thoại."""
    if current_user.id in (buyer_id, seller_id):
        return
    raise AppException(
        status_code=status.HTTP_403_FORBIDDEN,
        code="FORBIDDEN",
        message=message,
    )


def ensure_not_self(
    current_user: User,
    target_user_id: uuid.UUID,
    *,
    status_code: int = status.HTTP_409_CONFLICT,
    code: str = "CONFLICT",
    message: str = "Không thể tự thực hiện thao tác này với chính mình.",
) -> None:
    """Chặn người dùng tự thực hiện thao tác nghiệp vụ nhắm vào chính tài khoản của mình."""
    if current_user.id == target_user_id:
        raise AppException(
            status_code=status_code,
            code=code,
            message=message,
        )

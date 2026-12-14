from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta

from fastapi import status
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.security import (
    create_access_token,
    generate_opaque_token,
    hash_opaque_token,
    hash_password,
    verify_password,
)
from app.features.auth.schemas import (
    AuthUserResponse,
    ForgotPasswordRequest,
    ForgotPasswordResponseData,
    LoginRequest,
    LoginResponseData,
    LoginUserSummary,
    LogoutRequest,
    RefreshRequest,
    RefreshResponseData,
    RegisterRequest,
    RegisterResponseData,
    ResetPasswordRequest,
    ResetPasswordResponseData,
)
from app.models.password_reset_token import PasswordResetToken
from app.models.refresh_session import RefreshSession
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException

_FORGOT_PASSWORD_MESSAGE = "Nếu email hợp lệ, hướng dẫn đặt lại mật khẩu sẽ được gửi."


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


async def _find_user_by_email(session: AsyncSession, email: str) -> User | None:
    stmt = select(User).where(func.lower(User.email) == email.lower())
    result = await session.execute(stmt)
    return result.scalar_one_or_none()


async def _revoke_all_user_refresh_sessions(
    session: AsyncSession,
    user_id: uuid.UUID,
    revoked_at: datetime,
) -> None:
    stmt = (
        update(RefreshSession)
        .where(
            RefreshSession.user_id == user_id,
            RefreshSession.revoked_at.is_(None),
        )
        .values(revoked_at=revoked_at)
    )
    await session.execute(stmt)


async def register_user(
    session: AsyncSession,
    payload: RegisterRequest,
) -> RegisterResponseData:
    existing_user = await _find_user_by_email(session, payload.email)
    if existing_user is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="AUTH_EMAIL_EXISTS",
            message="Email này đã được đăng ký.",
        )

    user = User(
        display_name=payload.display_name,
        email=payload.email,
        password_hash=hash_password(payload.password),
        role=UserRole.USER,
        status=UserStatus.ACTIVE,
        email_verified=False,
    )
    session.add(user)
    try:
        await session.flush()
    except IntegrityError as exc:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="AUTH_EMAIL_EXISTS",
            message="Email này đã được đăng ký.",
        ) from exc

    await session.refresh(user)
    return RegisterResponseData(
        user=AuthUserResponse.model_validate(user),
        verification_required=False,
    )


async def login_user(
    session: AsyncSession,
    payload: LoginRequest,
) -> LoginResponseData:
    user = await _find_user_by_email(session, payload.email)
    if user is None or not verify_password(payload.password, user.password_hash):
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Email hoặc mật khẩu không chính xác.",
        )

    if user.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )

    access_token, expires_in = create_access_token(user.id, user.role.value)
    raw_refresh_token = generate_opaque_token()
    refresh_expires_at = datetime.now(UTC) + timedelta(days=settings.refresh_token_expire_days)

    refresh_session = RefreshSession(
        user_id=user.id,
        token_hash=hash_opaque_token(raw_refresh_token),
        expires_at=refresh_expires_at,
    )
    session.add(refresh_session)
    await session.flush()

    return LoginResponseData(
        access_token=access_token,
        token_type="Bearer",
        expires_in=expires_in,
        refresh_token=raw_refresh_token,
        refresh_expires_at=refresh_expires_at,
        user=LoginUserSummary.model_validate(user),
    )


async def refresh_access_token(
    session: AsyncSession,
    payload: RefreshRequest,
) -> RefreshResponseData:
    now = datetime.now(UTC)
    token_hash = hash_opaque_token(payload.refresh_token)
    stmt = select(RefreshSession).where(RefreshSession.token_hash == token_hash)
    result = await session.execute(stmt)
    current_session = result.scalar_one_or_none()

    if current_session is None:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Refresh token không hợp lệ.",
        )

    if current_session.revoked_at is not None:
        # Nếu token đã xoay vòng bị đem dùng lại, thu hồi toàn bộ phiên để phòng rò rỉ token
        if current_session.replaced_by_id is not None:
            await _revoke_all_user_refresh_sessions(session, current_session.user_id, now)
            await session.commit()
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Refresh token không hợp lệ hoặc đã bị thu hồi.",
        )

    if _ensure_utc(current_session.expires_at) <= now:
        current_session.revoked_at = now
        await session.commit()
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Refresh token đã hết hạn.",
        )

    user = await session.get(User, current_session.user_id)
    if user is None:
        current_session.revoked_at = now
        await session.commit()
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Refresh token không hợp lệ.",
        )

    if user.status == UserStatus.BANNED:
        current_session.revoked_at = now
        await session.commit()
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )

    new_raw_refresh_token = generate_opaque_token()
    new_refresh_session = RefreshSession(
        user_id=user.id,
        token_hash=hash_opaque_token(new_raw_refresh_token),
        expires_at=now + timedelta(days=settings.refresh_token_expire_days),
    )
    session.add(new_refresh_session)
    await session.flush()

    current_session.revoked_at = now
    current_session.replaced_by_id = new_refresh_session.id
    await session.flush()

    access_token, expires_in = create_access_token(user.id, user.role.value)
    return RefreshResponseData(
        access_token=access_token,
        token_type="Bearer",
        expires_in=expires_in,
        refresh_token=new_raw_refresh_token,
    )


async def logout_user(
    session: AsyncSession,
    current_user: User,
    payload: LogoutRequest,
) -> None:
    token_hash = hash_opaque_token(payload.refresh_token)
    stmt = select(RefreshSession).where(
        RefreshSession.token_hash == token_hash,
        RefreshSession.user_id == current_user.id,
    )
    result = await session.execute(stmt)
    current_session = result.scalar_one_or_none()

    if current_session is not None and current_session.revoked_at is None:
        current_session.revoked_at = datetime.now(UTC)
        await session.flush()


def get_current_user_profile(current_user: User) -> AuthUserResponse:
    return AuthUserResponse.model_validate(current_user)


async def request_password_reset(
    session: AsyncSession,
    payload: ForgotPasswordRequest,
) -> tuple[ForgotPasswordResponseData, tuple[str, str] | None]:
    user = await _find_user_by_email(session, payload.email)
    email_delivery: tuple[str, str] | None = None

    if user is not None and user.status != UserStatus.BANNED:
        raw_reset_token = generate_opaque_token()
        expires_at = datetime.now(UTC) + timedelta(
            minutes=settings.password_reset_token_expire_minutes
        )
        reset_record = PasswordResetToken(
            user_id=user.id,
            token_hash=hash_opaque_token(raw_reset_token),
            expires_at=expires_at,
        )
        session.add(reset_record)
        await session.flush()
        email_delivery = (user.email, raw_reset_token)

    return ForgotPasswordResponseData(message=_FORGOT_PASSWORD_MESSAGE), email_delivery


async def reset_password(
    session: AsyncSession,
    payload: ResetPasswordRequest,
) -> ResetPasswordResponseData:
    now = datetime.now(UTC)
    token_hash = hash_opaque_token(payload.reset_token)
    stmt = select(PasswordResetToken).where(PasswordResetToken.token_hash == token_hash)
    result = await session.execute(stmt)
    reset_record = result.scalar_one_or_none()

    if (
        reset_record is None
        or reset_record.used_at is not None
        or _ensure_utc(reset_record.expires_at) <= now
    ):
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token đặt lại mật khẩu không hợp lệ hoặc đã hết hạn.",
        )

    user = await session.get(User, reset_record.user_id)
    if user is None:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token đặt lại mật khẩu không hợp lệ hoặc đã hết hạn.",
        )

    if user.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )

    user.password_hash = hash_password(payload.new_password)
    reset_record.used_at = now

    # Vô hiệu hóa các token đặt lại mật khẩu chưa dùng khác và thu hồi toàn bộ phiên đăng nhập
    invalidate_other_tokens = (
        update(PasswordResetToken)
        .where(
            PasswordResetToken.user_id == user.id,
            PasswordResetToken.used_at.is_(None),
        )
        .values(used_at=now)
    )
    await session.execute(invalidate_other_tokens)
    await _revoke_all_user_refresh_sessions(session, user.id, now)
    await session.flush()

    return ResetPasswordResponseData(password_reset=True)

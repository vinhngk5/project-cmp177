from __future__ import annotations

import secrets
import uuid
from datetime import UTC, datetime, timedelta

import redis.asyncio as redis_async
from fastapi import status
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.security import (
    create_access_token,
    generate_opaque_token,
    hash_opaque_token,
    hash_password_async,
    verify_password_async,
)
from app.features.auth.oauth import verify_google_id_token
from app.features.auth.schemas import (
    AuthUserResponse,
    ForgotPasswordRequest,
    ForgotPasswordResponseData,
    GoogleOAuthLoginRequest,
    LoginRequest,
    LoginResponseData,
    LoginUserSummary,
    LogoutRequest,
    RefreshRequest,
    RefreshResponseData,
    RegisterRequest,
    RegisterResponseData,
    ResendVerificationEmailRequest,
    ResendVerificationEmailResponseData,
    ResetPasswordRequest,
    ResetPasswordResponseData,
    VerifyEmailRequest,
    VerifyEmailResponseData,
)
from app.models.email_verification_token import EmailVerificationToken
from app.models.password_reset_token import PasswordResetToken
from app.models.refresh_session import RefreshSession
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException
from app.shared.rate_limit import (
    enforce_email_verification_resend_rate_limit,
    enforce_login_rate_limit,
    enforce_oauth_login_rate_limit,
    enforce_password_reset_rate_limit,
    enforce_register_rate_limit,
    record_login_failure,
    reset_login_rate_limit,
)

_FORGOT_PASSWORD_MESSAGE = "Nếu email hợp lệ, hướng dẫn đặt lại mật khẩu sẽ được gửi."
_RESEND_VERIFICATION_MESSAGE = "Nếu email hợp lệ và chưa xác minh, mã xác minh mới sẽ được gửi."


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


def _is_email_domain_allowed(email: str) -> bool:
    allowed_domains = settings.allowed_email_domains
    if not allowed_domains:
        return True
    _, _, domain = email.lower().partition("@")
    return any(domain == allowed or domain.endswith(f".{allowed}") for allowed in allowed_domains)


async def register_user(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: RegisterRequest,
) -> tuple[RegisterResponseData, tuple[str, str] | None]:
    await enforce_register_rate_limit(redis, client_ip)

    if not _is_email_domain_allowed(payload.email):
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="AUTH_EMAIL_DOMAIN_NOT_ALLOWED",
            message="Tên miền email này chưa được hỗ trợ đăng ký.",
        )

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
        password_hash=await hash_password_async(payload.password),
        role=UserRole.USER,
        status=UserStatus.ACTIVE,
        email_verified=False,
    )
    session.add(user)

    verification_delivery: tuple[str, str] | None = None
    verification_required = settings.require_email_verification
    try:
        await session.flush()
        if verification_required:
            raw_verify_token = generate_opaque_token()
            expires_at = datetime.now(UTC) + timedelta(
                minutes=settings.email_verification_token_expire_minutes
            )
            session.add(
                EmailVerificationToken(
                    user_id=user.id,
                    token_hash=hash_opaque_token(raw_verify_token),
                    expires_at=expires_at,
                )
            )
            verification_delivery = (user.email, raw_verify_token)
        await session.commit()
    except IntegrityError as exc:
        await session.rollback()
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="AUTH_EMAIL_EXISTS",
            message="Email này đã được đăng ký.",
        ) from exc

    await session.refresh(user)
    return (
        RegisterResponseData(
            user=AuthUserResponse.model_validate(user),
            verification_required=verification_required,
        ),
        verification_delivery,
    )


async def login_user(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: LoginRequest,
) -> LoginResponseData:
    await enforce_login_rate_limit(redis, client_ip, payload.email)

    user = await _find_user_by_email(session, payload.email)
    if user is None or not await verify_password_async(payload.password, user.password_hash):
        await record_login_failure(redis, client_ip, payload.email)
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

    if settings.require_email_verification and not user.email_verified:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="AUTH_EMAIL_NOT_VERIFIED",
            message="Vui lòng xác minh email trước khi đăng nhập.",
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
    await session.commit()
    await reset_login_rate_limit(redis, client_ip, payload.email)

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
    stmt = select(RefreshSession).where(RefreshSession.token_hash == token_hash).with_for_update()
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
    await session.commit()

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
        await session.commit()


def get_current_user_profile(current_user: User) -> AuthUserResponse:
    return AuthUserResponse.model_validate(current_user)


async def request_password_reset(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: ForgotPasswordRequest,
) -> tuple[ForgotPasswordResponseData, tuple[str, str] | None]:
    await enforce_password_reset_rate_limit(redis, client_ip, payload.email)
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
        await session.commit()
        email_delivery = (user.email, raw_reset_token)

    return ForgotPasswordResponseData(message=_FORGOT_PASSWORD_MESSAGE), email_delivery


async def reset_password(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: ResetPasswordRequest,
) -> ResetPasswordResponseData:
    await enforce_password_reset_rate_limit(redis, client_ip)
    now = datetime.now(UTC)
    token_hash = hash_opaque_token(payload.reset_token)
    stmt = (
        select(PasswordResetToken)
        .where(PasswordResetToken.token_hash == token_hash)
        .with_for_update()
    )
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

    if settings.require_email_verification and not user.email_verified:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="AUTH_EMAIL_NOT_VERIFIED",
            message="Vui lòng xác minh email trước khi đăng nhập.",
        )

    user.password_hash = await hash_password_async(payload.new_password)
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
    await session.commit()

    return ResetPasswordResponseData(password_reset=True)


async def verify_email(
    session: AsyncSession,
    payload: VerifyEmailRequest,
) -> VerifyEmailResponseData:
    now = datetime.now(UTC)
    token_hash = hash_opaque_token(payload.verification_token)
    stmt = (
        select(EmailVerificationToken)
        .where(EmailVerificationToken.token_hash == token_hash)
        .with_for_update()
    )
    record = (await session.execute(stmt)).scalar_one_or_none()

    if record is None or record.used_at is not None or _ensure_utc(record.expires_at) <= now:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token xác minh email không hợp lệ hoặc đã hết hạn.",
        )

    user = await session.get(User, record.user_id)
    if user is None:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Token xác minh email không hợp lệ hoặc đã hết hạn.",
        )

    if user.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Tài khoản của bạn đã bị khóa.",
        )

    user.email_verified = True
    record.used_at = now
    invalidate_others = (
        update(EmailVerificationToken)
        .where(
            EmailVerificationToken.user_id == user.id,
            EmailVerificationToken.used_at.is_(None),
        )
        .values(used_at=now)
    )
    await session.execute(invalidate_others)
    await session.commit()

    return VerifyEmailResponseData(email_verified=True)


async def resend_verification_email(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: ResendVerificationEmailRequest,
) -> tuple[ResendVerificationEmailResponseData, tuple[str, str] | None]:
    await enforce_email_verification_resend_rate_limit(redis, client_ip, payload.email)
    user = await _find_user_by_email(session, payload.email)
    email_delivery: tuple[str, str] | None = None

    if user is not None and user.status != UserStatus.BANNED and not user.email_verified:
        raw_token = generate_opaque_token()
        expires_at = datetime.now(UTC) + timedelta(
            minutes=settings.email_verification_token_expire_minutes
        )
        session.add(
            EmailVerificationToken(
                user_id=user.id,
                token_hash=hash_opaque_token(raw_token),
                expires_at=expires_at,
            )
        )
        await session.commit()
        email_delivery = (user.email, raw_token)

    return ResendVerificationEmailResponseData(message=_RESEND_VERIFICATION_MESSAGE), email_delivery


async def login_with_google_oauth(
    session: AsyncSession,
    redis: redis_async.Redis,
    client_ip: str,
    payload: GoogleOAuthLoginRequest,
) -> LoginResponseData:
    await enforce_oauth_login_rate_limit(redis, client_ip)

    if not settings.google_oauth_client_ids:
        raise AppException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            code="AUTH_OAUTH_NOT_CONFIGURED",
            message="Đăng nhập Google OAuth2 chưa được cấu hình trên máy chủ.",
        )

    google_user = await verify_google_id_token(payload.id_token, settings.google_oauth_client_ids)
    if not _is_email_domain_allowed(google_user.email):
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="AUTH_EMAIL_DOMAIN_NOT_ALLOWED",
            message="Tên miền email này chưa được hỗ trợ đăng nhập.",
        )

    user = await _find_user_by_email(session, google_user.email)
    if user is None:
        user = User(
            display_name=google_user.display_name,
            email=google_user.email,
            password_hash=await hash_password_async(secrets.token_urlsafe(32)),
            role=UserRole.USER,
            status=UserStatus.ACTIVE,
            email_verified=True,
        )
        session.add(user)
        await session.flush()
    else:
        if user.status == UserStatus.BANNED:
            raise AppException(
                status_code=status.HTTP_403_FORBIDDEN,
                code="ACCOUNT_BANNED",
                message="Tài khoản của bạn đã bị khóa.",
            )
        if not user.email_verified:
            user.email_verified = True

    access_token, expires_in = create_access_token(user.id, user.role.value)
    raw_refresh_token = generate_opaque_token()
    refresh_expires_at = datetime.now(UTC) + timedelta(days=settings.refresh_token_expire_days)

    session.add(
        RefreshSession(
            user_id=user.id,
            token_hash=hash_opaque_token(raw_refresh_token),
            expires_at=refresh_expires_at,
        )
    )
    await session.commit()
    await session.refresh(user)

    return LoginResponseData(
        access_token=access_token,
        token_type="Bearer",
        expires_in=expires_in,
        refresh_token=raw_refresh_token,
        refresh_expires_at=refresh_expires_at,
        user=LoginUserSummary.model_validate(user),
    )

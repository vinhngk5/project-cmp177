from __future__ import annotations

import asyncio
import hashlib
import secrets
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

import jwt
from pwdlib import PasswordHash

from app.core.config import settings

_password_hasher = PasswordHash.recommended()


class TokenError(Exception):
    """Lỗi nền khi giải mã hoặc xác thực JWT."""


class TokenExpiredError(TokenError):
    """JWT đã hết hạn sử dụng."""


class InvalidTokenError(TokenError):
    """JWT sai định dạng, sai chữ ký hoặc thiếu thông tin bắt buộc."""


@dataclass(frozen=True, slots=True)
class AccessTokenPayload:
    sub: uuid.UUID
    role: str
    jti: str
    iat: int
    exp: int


def hash_password(password: str) -> str:
    """Băm mật khẩu bằng Argon2."""
    return _password_hasher.hash(password)


def verify_password(plain_password: str, password_hash: str) -> bool:
    """Kiểm tra mật khẩu thô khớp với chuỗi băm Argon2 đã lưu."""
    return _password_hasher.verify(plain_password, password_hash)


async def hash_password_async(password: str) -> str:
    """Băm mật khẩu trên worker thread để không chặn event loop khi tải cao."""
    return await asyncio.to_thread(hash_password, password)


async def verify_password_async(plain_password: str, password_hash: str) -> bool:
    """Kiểm tra mật khẩu trên worker thread để tránh nghẽn event loop."""
    return await asyncio.to_thread(verify_password, plain_password, password_hash)


def create_access_token(user_id: uuid.UUID, role: str) -> tuple[str, int]:
    """Tạo JWT Access Token và trả về cặp (token, thời hạn tính bằng giây)."""
    now = datetime.now(UTC)
    expires_in = settings.access_token_expire_minutes * 60
    expires_at = now + timedelta(seconds=expires_in)

    payload = {
        "sub": str(user_id),
        "role": role,
        "type": "access",
        "jti": uuid.uuid4().hex,
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
    }
    token = jwt.encode(
        payload,
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )
    return token, expires_in


def decode_access_token(token: str) -> AccessTokenPayload:
    """Giải mã và kiểm tra chữ ký, thời hạn và cấu trúc JWT Access Token."""
    try:
        raw_payload = jwt.decode(
            token,
            settings.jwt_secret_key,
            algorithms=[settings.jwt_algorithm],
            options={"require": ["sub", "role", "type", "jti", "iat", "exp"]},
        )
    except jwt.ExpiredSignatureError as exc:
        raise TokenExpiredError("Access token đã hết hạn.") from exc
    except jwt.InvalidTokenError as exc:
        raise InvalidTokenError("Access token không hợp lệ.") from exc

    if raw_payload.get("type") != "access":
        raise InvalidTokenError("Loại token không hợp lệ.")

    try:
        user_id = uuid.UUID(str(raw_payload["sub"]))
        role = str(raw_payload["role"])
        jti = str(raw_payload["jti"])
        iat = int(raw_payload["iat"])
        exp = int(raw_payload["exp"])
    except (ValueError, TypeError, KeyError) as exc:
        raise InvalidTokenError("Nội dung token không hợp lệ.") from exc

    return AccessTokenPayload(
        sub=user_id,
        role=role,
        jti=jti,
        iat=iat,
        exp=exp,
    )


def generate_opaque_token(nbytes: int = 32) -> str:
    """Sinh chuỗi opaque token ngẫu nhiên an toàn bằng CSPRNG."""
    return secrets.token_urlsafe(nbytes)


def hash_opaque_token(raw_token: str) -> str:
    """Băm một chiều opaque token bằng SHA-256 (64 ký tự hex) để lưu DB."""
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

from __future__ import annotations

import asyncio
from dataclasses import dataclass
from typing import Any

from fastapi import status
from google.auth.exceptions import GoogleAuthError
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token

from app.shared.exceptions import AppException

_VALID_GOOGLE_ISSUERS = frozenset({"accounts.google.com", "https://accounts.google.com"})


@dataclass(frozen=True, slots=True)
class GoogleUserInfo:
    sub: str
    email: str
    email_verified: bool
    display_name: str


def _derive_display_name(raw_name: object, email: str) -> str:
    candidate = str(raw_name).strip() if isinstance(raw_name, str) else ""
    if len(candidate) < 2:
        candidate = email.split("@", 1)[0].strip()
    if len(candidate) < 2:
        candidate = "Sinh viên"
    return candidate[:50]


def _verify_google_id_token_sync(token: str, client_ids: list[str]) -> GoogleUserInfo:
    try:
        payload: dict[str, Any] = google_id_token.verify_oauth2_token(  # type: ignore[no-untyped-call]
            token,
            google_requests.Request(),
            audience=None,
        )
    except (GoogleAuthError, ValueError) as exc:
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Google ID token không hợp lệ hoặc đã hết hạn.",
        ) from exc

    issuer = str(payload.get("iss") or "")
    audience = str(payload.get("aud") or "")
    sub = str(payload.get("sub") or "").strip()
    email = str(payload.get("email") or "").strip().lower()
    email_verified = payload.get("email_verified") is True

    if (
        issuer not in _VALID_GOOGLE_ISSUERS
        or audience not in client_ids
        or not sub
        or not email
        or not email_verified
    ):
        raise AppException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="AUTH_INVALID_CREDENTIALS",
            message="Google ID token không hợp lệ hoặc email chưa được xác minh.",
        )

    return GoogleUserInfo(
        sub=sub,
        email=email,
        email_verified=True,
        display_name=_derive_display_name(payload.get("name"), email),
    )


async def verify_google_id_token(token: str, client_ids: list[str]) -> GoogleUserInfo:
    """Xác thực Google ID token ngoài event loop để tránh chặn tác vụ đồng thời."""
    return await asyncio.to_thread(_verify_google_id_token_sync, token, client_ids)

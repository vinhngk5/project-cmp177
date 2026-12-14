from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta

import jwt
import pytest

from app.core.config import settings
from app.core.security import (
    InvalidTokenError,
    TokenExpiredError,
    create_access_token,
    decode_access_token,
    generate_opaque_token,
    hash_opaque_token,
    hash_password,
    verify_password,
)


def test_password_hashing_and_verification() -> None:
    raw_password = "StudentPassword123"
    hashed = hash_password(raw_password)

    assert hashed != raw_password
    assert raw_password not in hashed
    assert verify_password(raw_password, hashed) is True
    assert verify_password("WrongPassword123", hashed) is False


def test_access_token_create_decode_and_errors() -> None:
    user_id = uuid.uuid4()
    token, expires_in = create_access_token(user_id=user_id, role="USER")

    assert expires_in == settings.access_token_expire_minutes * 60
    payload = decode_access_token(token)
    assert payload.sub == user_id
    assert payload.role == "USER"
    assert payload.exp > payload.iat

    # Token hết hạn
    now = datetime.now(UTC)
    expired_token = jwt.encode(
        {
            "sub": str(user_id),
            "role": "USER",
            "type": "access",
            "jti": uuid.uuid4().hex,
            "iat": int((now - timedelta(minutes=20)).timestamp()),
            "exp": int((now - timedelta(minutes=5)).timestamp()),
        },
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )
    with pytest.raises(TokenExpiredError):
        decode_access_token(expired_token)

    # Token sai loại
    wrong_type_token = jwt.encode(
        {
            "sub": str(user_id),
            "role": "USER",
            "type": "refresh",
            "jti": uuid.uuid4().hex,
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(minutes=15)).timestamp()),
        },
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )
    with pytest.raises(InvalidTokenError):
        decode_access_token(wrong_type_token)

    # Token sai chữ ký / định dạng
    with pytest.raises(InvalidTokenError):
        decode_access_token("not-a-valid-jwt")


def test_opaque_token_generation_and_hashing() -> None:
    token_a = generate_opaque_token()
    token_b = generate_opaque_token()

    assert token_a != token_b
    hashed_a = hash_opaque_token(token_a)
    assert len(hashed_a) == 64
    assert hashed_a == hash_opaque_token(token_a)
    assert hashed_a != hash_opaque_token(token_b)

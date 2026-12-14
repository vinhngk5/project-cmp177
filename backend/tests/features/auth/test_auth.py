from __future__ import annotations

import asyncio
import logging
import sys
import uuid
from collections.abc import AsyncGenerator, Generator
from datetime import UTC, datetime, timedelta
from typing import Annotated, Any

import fakeredis.aioredis
import jwt
import pytest
import redis.asyncio as redis_async
from fastapi import Depends, FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.pool import StaticPool

from app.core.config import settings
from app.core.database import Base, get_read_session, get_write_session
from app.core.middleware import RequestIDMiddleware
from app.core.redis import get_redis_client
from app.core.security import create_access_token, hash_opaque_token
from app.main import app
from app.models.password_reset_token import PasswordResetToken
from app.models.refresh_session import RefreshSession
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from app.shared.dependencies import get_optional_user, require_admin
from app.shared.email import send_password_reset_email
from app.shared.exceptions import register_exception_handlers

_AUTH_TEST_TABLES = [
    Base.metadata.tables[StoredFile.__tablename__],
    Base.metadata.tables[User.__tablename__],
    Base.metadata.tables[RefreshSession.__tablename__],
    Base.metadata.tables[PasswordResetToken.__tablename__],
]


class _AuthTestDB:
    def __init__(self) -> None:
        self.engine: AsyncEngine = create_async_engine(
            "sqlite+aiosqlite:///:memory:",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        self.session_factory: async_sessionmaker[AsyncSession] = async_sessionmaker(
            self.engine,
            expire_on_commit=False,
            autoflush=False,
        )

    async def setup(self) -> None:
        async with self.engine.begin() as conn:
            await conn.run_sync(
                lambda sync_conn: Base.metadata.create_all(sync_conn, tables=_AUTH_TEST_TABLES)
            )

    async def teardown(self) -> None:
        await self.engine.dispose()


@pytest.fixture
def auth_test_env() -> Generator[tuple[TestClient, _AuthTestDB]]:
    test_db = _AuthTestDB()
    asyncio.run(test_db.setup())

    async def override_write_session() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    async def override_read_session() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            yield session

    fake_redis: redis_async.Redis = fakeredis.aioredis.FakeRedis(decode_responses=True)

    def override_redis_client() -> redis_async.Redis:
        return fake_redis

    app.dependency_overrides[get_write_session] = override_write_session
    app.dependency_overrides[get_read_session] = override_read_session
    app.dependency_overrides[get_redis_client] = override_redis_client

    try:
        with TestClient(app) as client:
            yield client, test_db
    finally:
        app.dependency_overrides.pop(get_write_session, None)
        app.dependency_overrides.pop(get_read_session, None)
        app.dependency_overrides.pop(get_redis_client, None)
        asyncio.run(fake_redis.aclose())
        asyncio.run(test_db.teardown())


def _register_and_login(
    client: TestClient,
    *,
    email: str = "student@example.com",
    password: str = "Example123",
    display_name: str = "Nguyen Van A",
) -> dict[str, Any]:
    reg_res = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": display_name,
            "email": email,
            "password": password,
            "password_confirmation": password,
        },
    )
    assert reg_res.status_code == 201
    login_res = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login_res.status_code == 200
    data: dict[str, Any] = login_res.json()["data"]
    return data


def test_register_success_and_duplicate_email(
    auth_test_env: tuple[TestClient, _AuthTestDB],
) -> None:
    client, _ = auth_test_env

    res = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "  Nguyen Van A  ",
            "email": "Student.A@Example.COM",
            "password": "Example123",
            "password_confirmation": "Example123",
        },
    )
    assert res.status_code == 201
    body = res.json()
    user_data = body["data"]["user"]
    assert user_data["display_name"] == "Nguyen Van A"
    assert user_data["email"] == "student.a@example.com"
    assert user_data["status"] == "ACTIVE"
    assert user_data["role"] == "USER"
    assert user_data["email_verified"] is False
    assert user_data["created_at"].endswith("Z")
    assert body["data"]["verification_required"] is False
    assert "request_id" in body["meta"]

    # Đăng ký trùng email (khác hoa/thường) phải trả 409 AUTH_EMAIL_EXISTS
    dup_res = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Nguoi Khac",
            "email": "student.a@example.com",
            "password": "Example123",
            "password_confirmation": "Example123",
        },
    )
    assert dup_res.status_code == 409
    assert dup_res.json()["error"]["code"] == "AUTH_EMAIL_EXISTS"


def test_register_validation_errors(auth_test_env: tuple[TestClient, _AuthTestDB]) -> None:
    client, _ = auth_test_env

    # Mật khẩu thiếu chữ số
    res_weak = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Nguyen Van A",
            "email": "weak@example.com",
            "password": "OnlyLettersPassword",
            "password_confirmation": "OnlyLettersPassword",
        },
    )
    assert res_weak.status_code == 422
    assert res_weak.json()["error"]["code"] == "VALIDATION_ERROR"

    # Mật khẩu xác nhận không khớp
    res_mismatch = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Nguyen Van A",
            "email": "mismatch@example.com",
            "password": "Example123",
            "password_confirmation": "Different123",
        },
    )
    assert res_mismatch.status_code == 422
    assert res_mismatch.json()["error"]["code"] == "VALIDATION_ERROR"

    # Tên hiển thị quá ngắn sau trim
    res_name = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": " A ",
            "email": "short@example.com",
            "password": "Example123",
            "password_confirmation": "Example123",
        },
    )
    assert res_name.status_code == 422
    assert res_name.json()["error"]["code"] == "VALIDATION_ERROR"


def test_login_and_me_flow(auth_test_env: tuple[TestClient, _AuthTestDB]) -> None:
    client, _ = auth_test_env
    login_data = _register_and_login(client)

    assert login_data["token_type"] == "Bearer"
    assert login_data["expires_in"] == 900
    assert login_data["refresh_expires_at"].endswith("Z")
    assert login_data["user"]["role"] == "USER"
    assert login_data["user"]["status"] == "ACTIVE"

    # Sai mật khẩu
    bad_pw = client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "WrongPassword9"},
    )
    assert bad_pw.status_code == 401
    assert bad_pw.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"

    # Email không tồn tại
    bad_email = client.post(
        "/api/v1/auth/login",
        json={"email": "nobody@example.com", "password": "Example123"},
    )
    assert bad_email.status_code == 401
    assert bad_email.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"

    # Gọi /auth/me với Bearer hợp lệ
    me_res = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {login_data['access_token']}"},
    )
    assert me_res.status_code == 200
    me_data = me_res.json()["data"]
    assert me_data["id"] == login_data["user"]["id"]
    assert me_data["email"] == "student@example.com"


def test_me_auth_errors_and_banned_user(auth_test_env: tuple[TestClient, _AuthTestDB]) -> None:
    client, test_db = auth_test_env
    login_data = _register_and_login(client)
    user_id = uuid.UUID(login_data["user"]["id"])

    # Thiếu header Authorization
    no_auth = client.get("/api/v1/auth/me")
    assert no_auth.status_code == 401
    assert no_auth.json()["error"]["code"] == "AUTH_REQUIRED"

    # Token không hợp lệ
    invalid_auth = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer invalid.token.value"},
    )
    assert invalid_auth.status_code == 401
    assert invalid_auth.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"

    # Token hết hạn
    now = datetime.now(UTC)
    expired_token = jwt.encode(
        {
            "sub": str(user_id),
            "role": "USER",
            "type": "access",
            "jti": uuid.uuid4().hex,
            "iat": int((now - timedelta(minutes=20)).timestamp()),
            "exp": int((now - timedelta(minutes=1)).timestamp()),
        },
        settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )
    expired_res = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {expired_token}"},
    )
    assert expired_res.status_code == 401
    assert expired_res.json()["error"]["code"] == "TOKEN_EXPIRED"

    # Khóa tài khoản -> bị chặn cả /login lẫn /me
    async def ban_user() -> None:
        async with test_db.session_factory() as session:
            user = await session.get(User, user_id)
            assert user is not None
            user.status = UserStatus.BANNED
            await session.commit()

    asyncio.run(ban_user())

    banned_me = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {login_data['access_token']}"},
    )
    assert banned_me.status_code == 403
    assert banned_me.json()["error"]["code"] == "ACCOUNT_BANNED"

    banned_login = client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "Example123"},
    )
    assert banned_login.status_code == 403
    assert banned_login.json()["error"]["code"] == "ACCOUNT_BANNED"


def test_refresh_rotation_and_reuse_detection(
    auth_test_env: tuple[TestClient, _AuthTestDB],
) -> None:
    client, test_db = auth_test_env
    login_data = _register_and_login(client)
    first_refresh = login_data["refresh_token"]

    # Xoay vòng refresh token lần 1 thành công
    refresh_res = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": first_refresh},
    )
    assert refresh_res.status_code == 200
    rotated = refresh_res.json()["data"]
    second_refresh = rotated["refresh_token"]
    assert second_refresh != first_refresh
    assert rotated["token_type"] == "Bearer"
    assert rotated["expires_in"] == 900

    # Kiểm tra trong DB token cũ đã được gắn revoked_at & replaced_by_id
    async def inspect_sessions() -> tuple[RefreshSession, RefreshSession]:
        async with test_db.session_factory() as session:
            old_row = (
                await session.execute(
                    select(RefreshSession).where(
                        RefreshSession.token_hash == hash_opaque_token(first_refresh)
                    )
                )
            ).scalar_one()
            new_row = (
                await session.execute(
                    select(RefreshSession).where(
                        RefreshSession.token_hash == hash_opaque_token(second_refresh)
                    )
                )
            ).scalar_one()
            return old_row, new_row

    old_row, new_row = asyncio.run(inspect_sessions())
    assert old_row.revoked_at is not None
    assert old_row.replaced_by_id == new_row.id
    assert new_row.revoked_at is None

    # Dùng lại token cũ đã xoay vòng -> 401 và thu hồi luôn toàn bộ phiên của user
    reuse_res = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": first_refresh},
    )
    assert reuse_res.status_code == 401
    assert reuse_res.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"

    # Token mới cũng bị thu hồi theo chính sách phát hiện dùng lại token
    after_reuse_res = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": second_refresh},
    )
    assert after_reuse_res.status_code == 401
    assert after_reuse_res.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"


def test_logout_revokes_only_current_session(
    auth_test_env: tuple[TestClient, _AuthTestDB],
) -> None:
    client, _ = auth_test_env
    session_1 = _register_and_login(client)
    login_2 = client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "Example123"},
    )
    assert login_2.status_code == 200
    session_2 = login_2.json()["data"]

    logout_res = client.post(
        "/api/v1/auth/logout",
        headers={"Authorization": f"Bearer {session_1['access_token']}"},
        json={"refresh_token": session_1["refresh_token"]},
    )
    assert logout_res.status_code == 204
    assert logout_res.content == b""

    # Session 1 không thể refresh nữa
    refresh_1 = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": session_1["refresh_token"]},
    )
    assert refresh_1.status_code == 401

    # Session 2 vẫn refresh bình thường
    refresh_2 = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": session_2["refresh_token"]},
    )
    assert refresh_2.status_code == 200


def test_forgot_and_reset_password_revokes_all_sessions(
    auth_test_env: tuple[TestClient, _AuthTestDB],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _ = auth_test_env
    session_1 = _register_and_login(client)
    session_2 = client.post(
        "/api/v1/auth/login",
        json={"email": "student@example.com", "password": "Example123"},
    ).json()["data"]

    sent_emails: list[tuple[str, str]] = []

    async def fake_send_email(recipient: str, token: str) -> None:
        sent_emails.append((recipient, token))

    monkeypatch.setattr(
        sys.modules["app.features.auth.router"],
        "send_password_reset_email",
        fake_send_email,
    )

    # Email không tồn tại vẫn trả 202 và không gửi email
    unknown_res = client.post(
        "/api/v1/auth/password/forgot",
        json={"email": "unknown@example.com"},
    )
    assert unknown_res.status_code == 202
    assert len(sent_emails) == 0

    # Email hợp lệ trả 202 và gọi task gửi email
    known_res = client.post(
        "/api/v1/auth/password/forgot",
        json={"email": "student@example.com"},
    )
    assert known_res.status_code == 202
    assert len(sent_emails) == 1
    recipient, reset_token = sent_emails[0]
    assert recipient == "student@example.com"
    assert len(reset_token) >= 20

    # Đặt lại mật khẩu mới
    reset_res = client.post(
        "/api/v1/auth/password/reset",
        json={
            "reset_token": reset_token,
            "new_password": "NewPassword456",
            "password_confirmation": "NewPassword456",
        },
    )
    assert reset_res.status_code == 200
    assert reset_res.json()["data"] == {"password_reset": True}

    # Dùng lại reset token lần 2 bị từ chối
    reuse_reset = client.post(
        "/api/v1/auth/password/reset",
        json={
            "reset_token": reset_token,
            "new_password": "AnotherPassword789",
            "password_confirmation": "AnotherPassword789",
        },
    )
    assert reuse_reset.status_code == 401
    assert reuse_reset.json()["error"]["code"] == "AUTH_INVALID_CREDENTIALS"

    # Toàn bộ refresh session cũ đều bị thu hồi
    assert (
        client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": session_1["refresh_token"]},
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": session_2["refresh_token"]},
        ).status_code
        == 401
    )

    # Mật khẩu cũ không đăng nhập được, mật khẩu mới đăng nhập thành công
    assert (
        client.post(
            "/api/v1/auth/login",
            json={"email": "student@example.com", "password": "Example123"},
        ).status_code
        == 401
    )
    assert (
        client.post(
            "/api/v1/auth/login",
            json={"email": "student@example.com", "password": "NewPassword456"},
        ).status_code
        == 200
    )


def test_optional_user_and_require_admin_dependencies(
    auth_test_env: tuple[TestClient, _AuthTestDB],
) -> None:
    client, test_db = auth_test_env
    login_data = _register_and_login(client)
    user_id = uuid.UUID(login_data["user"]["id"])

    mini_app = FastAPI()
    mini_app.add_middleware(RequestIDMiddleware)
    register_exception_handlers(mini_app)

    async def override_read_session() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            yield session

    mini_app.dependency_overrides[get_read_session] = override_read_session

    @mini_app.get("/optional")
    async def optional_route(
        user: Annotated[User | None, Depends(get_optional_user)],
    ) -> dict[str, str | None]:
        return {"user_id": str(user.id) if user else None}

    @mini_app.get("/admin-only")
    async def admin_route(
        admin: Annotated[User, Depends(require_admin)],
    ) -> dict[str, str]:
        return {"admin_id": str(admin.id)}

    mini_client = TestClient(mini_app)

    # Guest truy cập optional route
    guest_res = mini_client.get("/optional")
    assert guest_res.status_code == 200
    assert guest_res.json() == {"user_id": None}

    # User thường truy cập optional route -> có user_id, nhưng admin route -> 403 ADMIN_REQUIRED
    user_headers = {"Authorization": f"Bearer {login_data['access_token']}"}
    auth_optional = mini_client.get("/optional", headers=user_headers)
    assert auth_optional.status_code == 200
    assert auth_optional.json() == {"user_id": str(user_id)}

    forbidden_admin = mini_client.get("/admin-only", headers=user_headers)
    assert forbidden_admin.status_code == 403
    assert forbidden_admin.json()["error"]["code"] == "ADMIN_REQUIRED"

    # Nâng quyền user lên ADMIN -> truy cập admin route thành công
    async def promote_to_admin() -> None:
        async with test_db.session_factory() as session:
            user = await session.get(User, user_id)
            assert user is not None
            user.role = UserRole.ADMIN
            await session.commit()

    asyncio.run(promote_to_admin())
    admin_token, _ = create_access_token(user_id, UserRole.ADMIN.value)
    ok_admin = mini_client.get(
        "/admin-only",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert ok_admin.status_code == 200
    assert ok_admin.json() == {"admin_id": str(user_id)}


def test_send_password_reset_email_skips_when_smtp_unconfigured(
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(settings, "smtp_username", "")
    monkeypatch.setattr(settings, "smtp_password", "")

    with caplog.at_level(logging.WARNING, logger="app.shared.email"):
        asyncio.run(send_password_reset_email("secret.user@example.com", "secret-reset-token"))

    assert any("Chưa cấu hình tài khoản SMTP" in record.message for record in caplog.records)
    assert "secret.user@example.com" not in caplog.text
    assert "secret-reset-token" not in caplog.text

from __future__ import annotations

import asyncio
import importlib
import io
import uuid
from datetime import UTC, datetime, timedelta
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import select

from app.core.config import settings
from app.core.security import create_access_token, hash_password
from app.features.auth import oauth as auth_oauth
from app.features.auth import service as auth_service
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from app.shared import rate_limit
from app.shared.storage import LocalStorageAdapter
from scripts.cleanup_orphan_files import cleanup_orphan_files
from tests.conftest import SharedTestDB


def _make_png(width: int = 200, height: int = 200) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (width, height), color=(30, 120, 200)).save(buf, format="PNG")
    return buf.getvalue()


def _create_user_and_token(
    test_db: SharedTestDB,
    *,
    email: str = "sec.user@example.edu.vn",
    status: UserStatus = UserStatus.ACTIVE,
) -> tuple[uuid.UUID, str]:
    async def _run() -> tuple[uuid.UUID, str]:
        async with test_db.session_factory() as session:
            user = User(
                display_name="Người dùng kiểm thử",
                email=email,
                password_hash=hash_password("Password123"),
                role=UserRole.USER,
                status=status,
                email_verified=True,
            )
            session.add(user)
            await session.commit()
            token, _ = create_access_token(user.id, user.role.value)
            return user.id, token

    return asyncio.run(_run())


def test_security_headers_on_api_and_file_stream(
    api_client: TestClient,
    test_db: SharedTestDB,
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    monkeypatch.setattr(settings, "storage_local_dir", tmp_path)
    _, token = _create_user_and_token(test_db)

    health = api_client.get("/api/v1/health")
    assert health.status_code == 200
    assert health.headers["x-content-type-options"] == "nosniff"
    assert health.headers["x-frame-options"] == "DENY"
    assert health.headers["referrer-policy"] == "no-referrer"

    upload = api_client.post(
        "/api/v1/files/images",
        headers={"Authorization": f"Bearer {token}"},
        files={"file": ("sample.png", _make_png(), "image/png")},
    )
    assert upload.status_code == 201
    file_id = upload.json()["data"]["id"]

    stream = api_client.get(f"/api/v1/files/{file_id}/content")
    assert stream.status_code == 200
    assert stream.headers["x-content-type-options"] == "nosniff"


def test_upload_purpose_via_multipart_form_and_rate_limit(
    api_client: TestClient,
    test_db: SharedTestDB,
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    monkeypatch.setattr(settings, "storage_local_dir", tmp_path)
    monkeypatch.setattr(rate_limit.file_upload_rate_limiter, "max_requests", 2)
    _, token = _create_user_and_token(test_db, email="upload.form@example.edu.vn")
    headers = {"Authorization": f"Bearer {token}"}

    # Ảnh 1200x1200 vượt giới hạn 1024x1024 của avatar -> chứng minh đọc đúng purpose từ Form
    oversized_avatar = api_client.post(
        "/api/v1/files/images",
        headers=headers,
        data={"purpose": "avatar"},
        files={"file": ("big_avatar.png", _make_png(1200, 1200), "image/png")},
    )
    assert oversized_avatar.status_code == 422

    # Lượt 2 hợp lệ với avatar 256x256
    ok_avatar = api_client.post(
        "/api/v1/files/images",
        headers=headers,
        data={"purpose": "avatar"},
        files={"file": ("avatar.png", _make_png(256, 256), "image/png")},
    )
    assert ok_avatar.status_code == 201

    # Lượt 3 vượt giới hạn upload rate limit (2 lượt)
    limited = api_client.post(
        "/api/v1/files/images",
        headers=headers,
        data={"purpose": "product"},
        files={"file": ("third.png", _make_png(), "image/png")},
    )
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "RATE_LIMITED"
    assert "retry-after" in limited.headers


def test_auth_endpoints_rate_limits(
    api_client: TestClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(rate_limit.register_rate_limiter, "max_requests", 2)
    monkeypatch.setattr(rate_limit.password_reset_rate_limiter, "max_requests", 1)
    monkeypatch.setattr(rate_limit.email_verify_resend_rate_limiter, "max_requests", 1)

    for idx in range(2):
        resp = api_client.post(
            "/api/v1/auth/register",
            json={
                "display_name": f"User {idx}",
                "email": f"rl.reg.{idx}@example.edu.vn",
                "password": "Password123",
                "password_confirmation": "Password123",
            },
        )
        assert resp.status_code == 201

    reg_limited = api_client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "User 3",
            "email": "rl.reg.3@example.edu.vn",
            "password": "Password123",
            "password_confirmation": "Password123",
        },
    )
    assert reg_limited.status_code == 429
    assert "retry-after" in reg_limited.headers

    assert (
        api_client.post(
            "/api/v1/auth/password/forgot",
            json={"email": "rl.reg.0@example.edu.vn"},
        ).status_code
        == 202
    )
    forgot_limited = api_client.post(
        "/api/v1/auth/password/forgot",
        json={"email": "rl.reg.0@example.edu.vn"},
    )
    assert forgot_limited.status_code == 429

    assert (
        api_client.post(
            "/api/v1/auth/email/resend",
            json={"email": "rl.reg.0@example.edu.vn"},
        ).status_code
        == 202
    )
    resend_limited = api_client.post(
        "/api/v1/auth/email/resend",
        json={"email": "rl.reg.0@example.edu.vn"},
    )
    assert resend_limited.status_code == 429


def test_websocket_authorization_bearer_header(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    _, token = _create_user_and_token(test_db, email="ws.header@example.edu.vn")
    with api_client.websocket_connect(
        "/api/v1/ws/chat",
        headers={"Authorization": f"Bearer {token}"},
    ) as ws:
        ws.send_json({"event": "ping", "data": {}})
        pong = ws.receive_json()
        assert pong == {"event": "pong", "data": {}}


def test_email_verification_full_flow(
    api_client: TestClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(settings, "require_email_verification", True)
    sent_tokens: list[tuple[str, str]] = []

    async def _fake_send(recipient_email: str, verification_token: str) -> None:
        sent_tokens.append((recipient_email, verification_token))

    auth_router_module = importlib.import_module("app.features.auth.router")
    monkeypatch.setattr(auth_router_module, "send_email_verification_email", _fake_send)

    reg = api_client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Sinh viên mới",
            "email": "verify.me@example.edu.vn",
            "password": "Password123",
            "password_confirmation": "Password123",
        },
    )
    assert reg.status_code == 201
    assert reg.json()["data"]["verification_required"] is True
    assert len(sent_tokens) == 1
    first_token = sent_tokens[0][1]

    # Chưa xác minh -> đăng nhập bị chặn 403 AUTH_EMAIL_NOT_VERIFIED
    blocked_login = api_client.post(
        "/api/v1/auth/login",
        json={"email": "verify.me@example.edu.vn", "password": "Password123"},
    )
    assert blocked_login.status_code == 403
    assert blocked_login.json()["error"]["code"] == "AUTH_EMAIL_NOT_VERIFIED"

    # Gửi lại mã xác minh
    resend = api_client.post(
        "/api/v1/auth/email/resend",
        json={"email": "verify.me@example.edu.vn"},
    )
    assert resend.status_code == 202
    assert len(sent_tokens) == 2
    second_token = sent_tokens[1][1]

    # Xác minh bằng token thứ hai thành công
    verified = api_client.post(
        "/api/v1/auth/email/verify",
        json={"verification_token": second_token},
    )
    assert verified.status_code == 200
    assert verified.json()["data"]["email_verified"] is True

    # Token cũ và token đã dùng đều bị từ chối
    assert (
        api_client.post(
            "/api/v1/auth/email/verify",
            json={"verification_token": first_token},
        ).status_code
        == 401
    )
    assert (
        api_client.post(
            "/api/v1/auth/email/verify",
            json={"verification_token": second_token},
        ).status_code
        == 401
    )

    # Đăng nhập sau khi xác minh thành công
    ok_login = api_client.post(
        "/api/v1/auth/login",
        json={"email": "verify.me@example.edu.vn", "password": "Password123"},
    )
    assert ok_login.status_code == 200
    assert ok_login.json()["data"]["user"]["email_verified"] is True


def test_google_oauth_login_flow(
    api_client: TestClient,
    test_db: SharedTestDB,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # Khi chưa cấu hình GOOGLE_OAUTH_CLIENT_IDS -> 503
    monkeypatch.setattr(settings, "google_oauth_client_ids", [])
    not_configured = api_client.post(
        "/api/v1/auth/oauth/google",
        json={"id_token": "x" * 32},
    )
    assert not_configured.status_code == 503
    assert not_configured.json()["error"]["code"] == "AUTH_OAUTH_NOT_CONFIGURED"

    monkeypatch.setattr(settings, "google_oauth_client_ids", ["google-client-id-1"])

    async def _fake_verify(token: str, client_ids: list[str]) -> auth_oauth.GoogleUserInfo:
        assert client_ids == ["google-client-id-1"]
        if token.startswith("banned"):
            return auth_oauth.GoogleUserInfo(
                sub="sub-banned",
                email="banned.oauth@example.edu.vn",
                email_verified=True,
                display_name="Tài khoản khóa",
            )
        if token.startswith("foreign"):
            return auth_oauth.GoogleUserInfo(
                sub="sub-foreign",
                email="outside@gmail.com",
                email_verified=True,
                display_name="Ngoài trường",
            )
        return auth_oauth.GoogleUserInfo(
            sub="sub-123",
            email="oauth.student@example.edu.vn",
            email_verified=True,
            display_name="Sinh viên Google",
        )

    monkeypatch.setattr(auth_service, "verify_google_id_token", _fake_verify)

    # Lần đầu đăng nhập Google -> tự tạo user với email_verified=True
    first_login = api_client.post(
        "/api/v1/auth/oauth/google",
        json={"id_token": "valid-google-id-token-0001"},
    )
    assert first_login.status_code == 200
    data = first_login.json()["data"]
    assert data["user"]["email_verified"] is True
    assert data["access_token"]
    assert data["refresh_token"]
    first_user_id = data["user"]["id"]

    # Lần thứ hai -> liên kết đúng user đã tạo
    second_login = api_client.post(
        "/api/v1/auth/oauth/google",
        json={"id_token": "valid-google-id-token-0002"},
    )
    assert second_login.status_code == 200
    assert second_login.json()["data"]["user"]["id"] == first_user_id

    # Tôn trọng ALLOWED_EMAIL_DOMAINS
    monkeypatch.setattr(settings, "allowed_email_domains", ["edu.vn"])
    domain_blocked = api_client.post(
        "/api/v1/auth/oauth/google",
        json={"id_token": "foreign-google-id-token-0003"},
    )
    assert domain_blocked.status_code == 422
    assert domain_blocked.json()["error"]["code"] == "AUTH_EMAIL_DOMAIN_NOT_ALLOWED"

    # Chặn tài khoản bị khóa
    _create_user_and_token(
        test_db,
        email="banned.oauth@example.edu.vn",
        status=UserStatus.BANNED,
    )
    banned_resp = api_client.post(
        "/api/v1/auth/oauth/google",
        json={"id_token": "banned-google-id-token-0004"},
    )
    assert banned_resp.status_code == 403
    assert banned_resp.json()["error"]["code"] == "ACCOUNT_BANNED"


def test_cleanup_orphan_files(test_db: SharedTestDB, tmp_path: Path) -> None:
    storage = LocalStorageAdapter(tmp_path)

    async def _run() -> None:
        now = datetime.now(UTC)
        old_time = now - timedelta(hours=48)
        recent_time = now - timedelta(hours=1)

        old_orphan_meta = await storage.save_bytes(b"old-orphan", ".png")
        recent_orphan_meta = await storage.save_bytes(b"recent-orphan", ".png")
        avatar_meta = await storage.save_bytes(b"avatar-used", ".png")

        async with test_db.session_factory() as session:
            user = User(
                display_name="Chủ tệp",
                email="cleanup@example.edu.vn",
                password_hash=hash_password("Password123"),
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
                email_verified=True,
            )
            session.add(user)
            await session.flush()

            old_orphan = StoredFile(
                owner_id=user.id,
                storage_key=old_orphan_meta.storage_key,
                mime_type="image/png",
                size_bytes=old_orphan_meta.size_bytes,
                checksum=old_orphan_meta.checksum,
                created_at=old_time,
            )
            recent_orphan = StoredFile(
                owner_id=user.id,
                storage_key=recent_orphan_meta.storage_key,
                mime_type="image/png",
                size_bytes=recent_orphan_meta.size_bytes,
                checksum=recent_orphan_meta.checksum,
                created_at=recent_time,
            )
            avatar_file = StoredFile(
                owner_id=user.id,
                storage_key=avatar_meta.storage_key,
                mime_type="image/png",
                size_bytes=avatar_meta.size_bytes,
                checksum=avatar_meta.checksum,
                created_at=old_time,
            )
            session.add_all([old_orphan, recent_orphan, avatar_file])
            await session.flush()
            user.avatar_file_id = avatar_file.id
            await session.commit()

            # Dry-run phát hiện đúng 1 tệp mồ côi cũ mà không xóa
            dry_count = await cleanup_orphan_files(session, storage, max_age_hours=24, dry_run=True)
            assert dry_count == 1
            assert (tmp_path / old_orphan_meta.storage_key).exists()

            # Chạy xóa thật -> chỉ xóa old_orphan
            deleted_count = await cleanup_orphan_files(
                session, storage, max_age_hours=24, dry_run=False
            )
            assert deleted_count == 1
            assert not (tmp_path / old_orphan_meta.storage_key).exists()
            assert (tmp_path / recent_orphan_meta.storage_key).exists()
            assert (tmp_path / avatar_meta.storage_key).exists()

            remaining_ids = set((await session.execute(select(StoredFile.id))).scalars().all())
            assert remaining_ids == {recent_orphan.id, avatar_file.id}

    asyncio.run(_run())

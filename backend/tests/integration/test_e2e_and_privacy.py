from __future__ import annotations

import asyncio
import io
import uuid
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from pydantic import ValidationError
from sqlalchemy import select

from app.core.config import Settings, settings
from app.core.security import create_access_token, hash_password
from app.models.category import Category
from app.models.report import Report
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB

_FORBIDDEN_PUBLIC_KEYS = {
    "email",
    "password_hash",
    "ban_reason",
    "phone",
    "phone_number",
    "home_address",
    "db_write_url",
    "db_read_url",
    "jwt_secret_key",
}


def _make_png_bytes(width: int = 320, height: int = 240) -> bytes:
    buf = io.BytesIO()
    img = Image.new("RGB", (width, height), color=(24, 118, 210))
    img.save(buf, format="PNG")
    return buf.getvalue()


def _assert_no_sensitive_leak(
    payload: Any,
    *,
    forbidden_values: tuple[str, ...],
    context: str,
) -> None:
    if isinstance(payload, dict):
        for key, value in payload.items():
            key_lower = str(key).lower()
            assert key_lower not in _FORBIDDEN_PUBLIC_KEYS, (
                f"Phát hiện trường nhạy cảm '{key}' trong {context}"
            )
            _assert_no_sensitive_leak(
                value,
                forbidden_values=forbidden_values,
                context=f"{context}.{key}",
            )
    elif isinstance(payload, list):
        for idx, item in enumerate(payload):
            _assert_no_sensitive_leak(
                item,
                forbidden_values=forbidden_values,
                context=f"{context}[{idx}]",
            )
    elif isinstance(payload, str):
        lowered = payload.lower()
        for secret in forbidden_values:
            assert secret.lower() not in lowered, (
                f"Phát hiện rò rỉ dữ liệu nhạy cảm '{secret}' trong {context}"
            )


def _seed_category_and_admin(test_db: SharedTestDB) -> tuple[uuid.UUID, str]:
    async def _run() -> tuple[uuid.UUID, str]:
        async with test_db.session_factory() as session:
            category = Category(
                name="Sách & giáo trình",
                icon_key="book",
                sort_order=1,
                is_active=True,
            )
            admin = User(
                display_name="Quản trị viên",
                email="admin.e2e@student.local",
                password_hash=hash_password("AdminPass123"),
                role=UserRole.ADMIN,
                status=UserStatus.ACTIVE,
                email_verified=True,
            )
            session.add_all([category, admin])
            await session.commit()
            token, _ = create_access_token(admin.id, admin.role.value)
            return category.id, token

    return asyncio.run(_run())


def test_full_c2c_lifecycle_and_privacy_audit(
    api_client: TestClient,
    test_db: SharedTestDB,
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    monkeypatch.setattr(settings, "storage_local_dir", tmp_path)
    monkeypatch.setattr(settings, "public_app_base_url", "https://market.example.edu.vn")
    category_id, admin_token = _seed_category_and_admin(test_db)

    seller_email = "seller.privacy@example.edu.vn"
    buyer_email = "buyer.privacy@example.edu.vn"
    private_chat_text = "Hẹn gặp cổng sau lúc 17h30 nhé bạn"

    # 1. Đăng ký & đăng nhập Seller và Buyer
    for name, email in (("Người bán E2E", seller_email), ("Người mua E2E", buyer_email)):
        reg = api_client.post(
            "/api/v1/auth/register",
            json={
                "display_name": name,
                "email": email,
                "password": "Password123",
                "password_confirmation": "Password123",
            },
        )
        assert reg.status_code == 201

    seller_login = api_client.post(
        "/api/v1/auth/login",
        json={"email": seller_email, "password": "Password123"},
    )
    assert seller_login.status_code == 200
    seller_data = seller_login.json()["data"]
    seller_token = seller_data["access_token"]
    seller_refresh = seller_data["refresh_token"]
    seller_id = seller_data["user"]["id"]
    seller_headers = {"Authorization": f"Bearer {seller_token}"}

    buyer_login = api_client.post(
        "/api/v1/auth/login",
        json={"email": buyer_email, "password": "Password123"},
    )
    assert buyer_login.status_code == 200
    buyer_token = buyer_login.json()["data"]["access_token"]
    buyer_headers = {"Authorization": f"Bearer {buyer_token}"}

    # 2. Seller upload ảnh và tạo tin đăng
    upload = api_client.post(
        "/api/v1/files/images",
        headers=seller_headers,
        data={"purpose": "PRODUCT_IMAGE"},
        files={"file": ("item.png", _make_png_bytes(), "image/png")},
    )
    assert upload.status_code == 201
    file_id = upload.json()["data"]["id"]

    stream = api_client.get(f"/api/v1/files/{file_id}/content")
    assert stream.status_code == 200
    assert stream.headers["content-type"] == "image/png"

    create_prod = api_client.post(
        "/api/v1/products",
        headers=seller_headers,
        json={
            "title": "Giáo trình Giải tích 2 bản đẹp",
            "category_id": str(category_id),
            "price_vnd": 55000,
            "condition": "GOOD",
            "description": "Sách sạch đẹp, không rách trang, tặng thêm tài liệu ôn thi.",
            "area": "Khu vực Thủ Đức",
            "negotiable": True,
            "image_ids": [file_id],
        },
    )
    assert create_prod.status_code == 201
    product_id = create_prod.json()["data"]["id"]

    # 3. Buyer lưu Wishlist & tạo hội thoại + nhắn tin WebSocket
    wish = api_client.put(f"/api/v1/me/wishlist/{product_id}", headers=buyer_headers)
    assert wish.status_code == 200

    conv = api_client.post(
        "/api/v1/conversations",
        headers=buyer_headers,
        json={"product_id": product_id},
    )
    assert conv.status_code in (200, 201)
    conversation_id = conv.json()["data"]["id"]

    with api_client.websocket_connect(f"/api/v1/ws/chat?token={buyer_token}") as ws:
        ws.send_json(
            {
                "event": "message.send",
                "data": {
                    "conversation_id": conversation_id,
                    "text": private_chat_text,
                    "client_message_id": str(uuid.uuid4()),
                },
            }
        )
        ack = ws.receive_json()
        assert ack["event"] == "message.ack"

    read_resp = api_client.post(
        f"/api/v1/conversations/{conversation_id}/read",
        headers=seller_headers,
    )
    assert read_resp.status_code == 200

    # 4. Xác nhận mua -> SOLD -> Đánh giá 5 sao
    req_confirm = api_client.post(
        f"/api/v1/products/{product_id}/purchase-confirmations",
        headers=buyer_headers,
        json={"conversation_id": conversation_id},
    )
    assert req_confirm.status_code == 201
    confirmation_id = req_confirm.json()["data"]["id"]

    decision = api_client.post(
        f"/api/v1/purchase-confirmations/{confirmation_id}/decision",
        headers=seller_headers,
        json={"decision": "CONFIRM"},
    )
    assert decision.status_code == 200
    assert decision.json()["data"]["status"] == "COMPLETED"

    review = api_client.post(
        f"/api/v1/purchase-confirmations/{confirmation_id}/review",
        headers=buyer_headers,
        json={"rating": 5, "comment": "Sách đúng mô tả, giao dịch đúng giờ."},
    )
    assert review.status_code == 201

    # 5. Kiểm toán quyền riêng tư trên toàn bộ các API công khai
    forbidden_values = (seller_email, buyer_email, private_chat_text)
    public_endpoints = [
        "/api/v1/health",
        "/api/v1/categories",
        "/api/v1/products",
        f"/api/v1/products/{product_id}",
        f"/api/v1/products/{product_id}/share-metadata",
        f"/api/v1/users/{seller_id}",
        f"/api/v1/users/{seller_id}/products",
        f"/api/v1/users/{seller_id}/reviews",
    ]
    for endpoint in public_endpoints:
        resp = api_client.get(endpoint)
        assert resp.status_code == 200, f"Endpoint {endpoint} trả {resp.status_code}"
        _assert_no_sensitive_leak(
            resp.json(),
            forbidden_values=forbidden_values,
            context=endpoint,
        )

    # 6. Seller tạo tin vi phạm -> Buyer báo cáo -> Admin gỡ tin & khóa Seller
    upload_2 = api_client.post(
        "/api/v1/files/images",
        headers=seller_headers,
        data={"purpose": "PRODUCT_IMAGE"},
        files={"file": ("item2.png", _make_png_bytes(), "image/png")},
    )
    assert upload_2.status_code == 201
    file_id_2 = upload_2.json()["data"]["id"]

    create_prod_2 = api_client.post(
        "/api/v1/products",
        headers=seller_headers,
        json={
            "title": "Tin đăng vi phạm cần kiểm duyệt",
            "category_id": str(category_id),
            "price_vnd": 99000,
            "condition": "FAIR",
            "description": "Mô tả sản phẩm để kiểm thử luồng báo cáo và xử lý của admin.",
            "area": "Quận 10",
            "negotiable": False,
            "image_ids": [file_id_2],
        },
    )
    assert create_prod_2.status_code == 201
    product_2_id = create_prod_2.json()["data"]["id"]

    report_resp = api_client.post(
        "/api/v1/reports/products",
        headers=buyer_headers,
        json={
            "product_id": product_2_id,
            "reason": "SCAM",
            "description": "Nội dung có dấu hiệu lừa đảo cần kiểm tra.",
        },
    )
    assert report_resp.status_code == 201
    report_id = report_resp.json()["data"]["id"]

    # Xác minh snapshot_json của report không chứa dữ liệu nhạy cảm
    async def _get_snapshot() -> dict[str, Any]:
        async with test_db.session_factory() as session:
            row = (
                await session.execute(select(Report).where(Report.id == uuid.UUID(report_id)))
            ).scalar_one()
            return row.snapshot_json

    snapshot = asyncio.run(_get_snapshot())
    _assert_no_sensitive_leak(
        snapshot,
        forbidden_values=forbidden_values,
        context="report.snapshot_json",
    )

    resolve = api_client.post(
        f"/api/v1/admin/reports/{report_id}/resolve",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={
            "action": "REMOVE_PRODUCT_AND_BAN_OWNER",
            "note": "Xác nhận vi phạm quy định cộng đồng.",
        },
    )
    assert resolve.status_code == 200

    # Tin bị khóa không còn hiển thị công khai và refresh token của Seller đã bị thu hồi
    assert api_client.get(f"/api/v1/products/{product_2_id}").status_code == 404
    refresh_after_ban = api_client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": seller_refresh},
    )
    assert refresh_after_ban.status_code in (401, 403)


def test_allowed_email_domains_restriction(
    api_client: TestClient,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(settings, "allowed_email_domains", ["edu.vn"])

    rejected = api_client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Ngoài trường",
            "email": "someone@gmail.com",
            "password": "Password123",
            "password_confirmation": "Password123",
        },
    )
    assert rejected.status_code == 422
    assert rejected.json()["error"]["code"] == "AUTH_EMAIL_DOMAIN_NOT_ALLOWED"

    accepted = api_client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Sinh viên Bách Khoa",
            "email": "sv01@hcmut.edu.vn",
            "password": "Password123",
            "password_confirmation": "Password123",
        },
    )
    assert accepted.status_code == 201


def test_production_settings_validation() -> None:
    base_prod_kwargs: dict[str, Any] = {
        "app_env": "production",
        "cors_origins": ["https://market.example.com"],
        "public_app_base_url": "https://market.example.com",
        "db_write_url": "postgresql+asyncpg://u:p@postgres:5432/prod_db",
        "db_read_url": "postgresql+asyncpg://u:p@postgres:5432/prod_db",
        "db_echo": False,
        "jwt_secret_key": "A" * 64,
        "allowed_email_domains": [" @EDU.VN ", "hcmut.edu.vn"],
    }

    valid = Settings(_env_file=None, **base_prod_kwargs)
    assert valid.allowed_email_domains == ["edu.vn", "hcmut.edu.vn"]

    with pytest.raises(ValidationError, match="CORS_ORIGINS"):
        Settings(_env_file=None, **{**base_prod_kwargs, "cors_origins": ["*"]})

    with pytest.raises(ValidationError, match="DB_ECHO"):
        Settings(_env_file=None, **{**base_prod_kwargs, "db_echo": True})

    with pytest.raises(ValidationError, match="JWT_SECRET_KEY"):
        Settings(
            _env_file=None,
            **{
                **base_prod_kwargs,
                "jwt_secret_key": "change-me-to-a-random-secret-key-at-least-32-chars",
            },
        )

    with pytest.raises(ValidationError, match="PUBLIC_APP_BASE_URL"):
        Settings(
            _env_file=None,
            **{**base_prod_kwargs, "public_app_base_url": "http://localhost:3000"},
        )

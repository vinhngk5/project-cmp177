from __future__ import annotations

import asyncio
import io
import uuid
from pathlib import Path

from fastapi.testclient import TestClient
from PIL import Image

from app.core.security import create_access_token
from app.main import app as fastapi_app
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.product_image import ProductImage
from app.models.user import User, UserRole, UserStatus
from app.shared.storage import LocalStorageAdapter, StorageAdapter, get_storage_adapter
from tests.conftest import SharedTestDB


def _make_image_bytes(
    fmt: str = "PNG",
    size: tuple[int, int] = (200, 150),
) -> bytes:
    buf = io.BytesIO()
    img = Image.new("RGB", size, color=(20, 120, 220))
    img.save(buf, format=fmt)
    return buf.getvalue()


def _create_users(db: SharedTestDB) -> tuple[uuid.UUID, uuid.UUID, uuid.UUID]:
    async def _seed() -> tuple[uuid.UUID, uuid.UUID, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            u1 = User(
                display_name="Chủ tệp",
                email="u1@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            u2 = User(
                display_name="Người khác",
                email="u2@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, u1, u2])
            await session.commit()
            return u1.id, u2.id, cat.id

    return asyncio.run(_seed())


def test_upload_stream_and_delete_file(
    api_client: TestClient,
    test_db: SharedTestDB,
    tmp_path: Path,
) -> None:
    u1_id, u2_id, _ = _create_users(test_db)
    token_u1, _ = create_access_token(u1_id, UserRole.USER)
    token_u2, _ = create_access_token(u2_id, UserRole.USER)

    adapter = LocalStorageAdapter(tmp_path)

    def _override_storage() -> StorageAdapter:
        return adapter

    fastapi_app.dependency_overrides[get_storage_adapter] = _override_storage
    try:
        # Upload PNG hợp lệ
        png_bytes = _make_image_bytes("PNG", (320, 240))
        resp = api_client.post(
            "/api/v1/files/images",
            headers={"Authorization": f"Bearer {token_u1}"},
            files={"file": ("sample.png", png_bytes, "image/png")},
        )
        assert resp.status_code == 201
        data = resp.json()["data"]
        file_id = data["id"]
        assert data["mime_type"] == "image/png"
        assert data["width"] == 320
        assert data["height"] == 240
        assert data["status"] == "TEMPORARY"

        # Stream nội dung tệp qua FastAPI kèm ETag và Cache-Control
        content_resp = api_client.get(f"/api/v1/files/{file_id}/content")
        assert content_resp.status_code == 200
        assert content_resp.headers["content-type"] == "image/png"
        assert "etag" in content_resp.headers
        assert content_resp.content == png_bytes

        # Người khác không được xóa -> 403 FILE_FORBIDDEN
        del_other = api_client.delete(
            f"/api/v1/files/{file_id}",
            headers={"Authorization": f"Bearer {token_u2}"},
        )
        assert del_other.status_code == 403
        assert del_other.json()["error"]["code"] == "FILE_FORBIDDEN"

        # Chủ tệp xóa tệp tạm thành công
        del_ok = api_client.delete(
            f"/api/v1/files/{file_id}",
            headers={"Authorization": f"Bearer {token_u1}"},
        )
        assert del_ok.status_code == 200
        assert del_ok.json()["data"]["deleted"] is True

        # Tệp đã xóa -> 404
        assert api_client.get(f"/api/v1/files/{file_id}/content").status_code == 404
    finally:
        fastapi_app.dependency_overrides.pop(get_storage_adapter, None)


def test_upload_validation_and_attached_delete_conflict(
    api_client: TestClient,
    test_db: SharedTestDB,
    tmp_path: Path,
) -> None:
    u1_id, _, cat_id = _create_users(test_db)
    token_u1, _ = create_access_token(u1_id, UserRole.USER)
    adapter = LocalStorageAdapter(tmp_path)

    def _override_storage() -> StorageAdapter:
        return adapter

    fastapi_app.dependency_overrides[get_storage_adapter] = _override_storage
    try:
        # Tệp không phải ảnh (giả mạo content-type) -> 422 FILE_INVALID
        bad = api_client.post(
            "/api/v1/files/images",
            headers={"Authorization": f"Bearer {token_u1}"},
            files={"file": ("fake.png", b"not-an-image", "image/png")},
        )
        assert bad.status_code == 422
        assert bad.json()["error"]["code"] == "FILE_INVALID"

        # Avatar vượt 1024x1024 -> 422 FILE_INVALID
        big_avatar = _make_image_bytes("PNG", (1200, 800))
        bad_avatar = api_client.post(
            "/api/v1/files/images?purpose=avatar",
            headers={"Authorization": f"Bearer {token_u1}"},
            files={"file": ("avatar.png", big_avatar, "image/png")},
        )
        assert bad_avatar.status_code == 422
        assert bad_avatar.json()["error"]["code"] == "FILE_INVALID"

        # Avatar vượt 2MB -> 413 FILE_TOO_LARGE
        oversized = b"\x00" * (2 * 1024 * 1024 + 10)
        too_large = api_client.post(
            "/api/v1/files/images?purpose=avatar",
            headers={"Authorization": f"Bearer {token_u1}"},
            files={"file": ("huge.png", oversized, "image/png")},
        )
        assert too_large.status_code == 413
        assert too_large.json()["error"]["code"] == "FILE_TOO_LARGE"

        # Upload hợp lệ rồi gắn vào Product -> xóa phải báo 409 FILE_ALREADY_ATTACHED
        ok_resp = api_client.post(
            "/api/v1/files/images",
            headers={"Authorization": f"Bearer {token_u1}"},
            files={"file": ("ok.webp", _make_image_bytes("WEBP"), "image/webp")},
        )
        assert ok_resp.status_code == 201
        file_id = uuid.UUID(ok_resp.json()["data"]["id"])

        async def _attach() -> None:
            async with test_db.session_factory() as session:
                prod = Product(
                    seller_id=u1_id,
                    category_id=cat_id,
                    title="Sản phẩm gắn ảnh",
                    description="Mô tả sản phẩm đủ dài để hợp lệ.",
                    price_vnd=50_000,
                    condition=ProductCondition.GOOD,
                    area="Thủ Đức",
                    status=ProductStatus.AVAILABLE,
                )
                session.add(prod)
                await session.flush()
                session.add(
                    ProductImage(
                        product_id=prod.id,
                        file_id=file_id,
                        image_url=f"/api/v1/files/{file_id}/content",
                        sort_order=0,
                        is_cover=True,
                    )
                )
                await session.commit()

        asyncio.run(_attach())

        conflict = api_client.delete(
            f"/api/v1/files/{file_id}",
            headers={"Authorization": f"Bearer {token_u1}"},
        )
        assert conflict.status_code == 409
        assert conflict.json()["error"]["code"] == "FILE_ALREADY_ATTACHED"
    finally:
        fastapi_app.dependency_overrides.pop(get_storage_adapter, None)

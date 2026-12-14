from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.category import Category
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_write_fixtures(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách & giáo trình", icon_key="book", sort_order=1, is_active=True)
            owner = User(
                display_name="Chủ Tin",
                email="owner@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            other = User(
                display_name="Người Khác",
                email="other@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, owner, other])
            await session.flush()

            f1 = StoredFile(
                owner_id=owner.id,
                storage_key="2026/12/f1.webp",
                mime_type="image/webp",
                size_bytes=500,
                checksum="c1",
            )
            f2 = StoredFile(
                owner_id=owner.id,
                storage_key="2026/12/f2.webp",
                mime_type="image/webp",
                size_bytes=600,
                checksum="c2",
            )
            f_other = StoredFile(
                owner_id=other.id,
                storage_key="2026/12/f_other.webp",
                mime_type="image/webp",
                size_bytes=700,
                checksum="c3",
            )
            session.add_all([f1, f2, f_other])
            await session.commit()
            return {
                "cat": cat.id,
                "owner": owner.id,
                "other": other.id,
                "f1": f1.id,
                "f2": f2.id,
                "f_other": f_other.id,
            }

    return asyncio.run(_seed())


def test_product_write_full_lifecycle_and_owner_permissions(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_write_fixtures(test_db)
    owner_token, _ = create_access_token(ids["owner"], UserRole.USER)
    other_token, _ = create_access_token(ids["other"], UserRole.USER)

    # Không được gắn ảnh của người khác -> 403 PRODUCT_FORBIDDEN
    bad_img = api_client.post(
        "/api/v1/products",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "title": "Giáo trình Giải tích 1",
            "description": "Sách còn rất tốt, chưa viết gì nhiều.",
            "price_vnd": 45_000,
            "category_id": str(ids["cat"]),
            "condition": "GOOD",
            "area": "Thủ Đức",
            "negotiable": True,
            "image_ids": [str(ids["f_other"])],
        },
    )
    assert bad_img.status_code == 403
    assert bad_img.json()["error"]["code"] == "PRODUCT_FORBIDDEN"

    # Tạo tin hợp lệ -> 201
    create_resp = api_client.post(
        "/api/v1/products",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "title": "Giáo trình Giải tích 1",
            "description": "Sách còn rất tốt, chưa viết gì nhiều.",
            "price_vnd": 45_000,
            "category_id": str(ids["cat"]),
            "condition": "GOOD",
            "area": "Thủ Đức",
            "negotiable": True,
            "image_ids": [str(ids["f1"]), str(ids["f2"])],
        },
    )
    assert create_resp.status_code == 201
    product_id = create_resp.json()["data"]["id"]
    assert len(create_resp.json()["data"]["images"]) == 2

    # Người khác sửa tin -> 403 PRODUCT_FORBIDDEN
    patch_other = api_client.patch(
        f"/api/v1/products/{product_id}",
        headers={"Authorization": f"Bearer {other_token}"},
        json={"price_vnd": 10_000},
    )
    assert patch_other.status_code == 403
    assert patch_other.json()["error"]["code"] == "PRODUCT_FORBIDDEN"

    # Chủ tin sửa tin -> 200
    patch_ok = api_client.patch(
        f"/api/v1/products/{product_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"title": "Giáo trình Giải tích 1 - bản mới", "price_vnd": 40_000},
    )
    assert patch_ok.status_code == 200
    assert patch_ok.json()["data"]["price_vnd"] == 40_000

    # Ẩn tin -> HIDDEN, ẩn lần nữa -> 400 PRODUCT_STATE_CONFLICT
    hide_ok = api_client.post(
        f"/api/v1/products/{product_id}/hide",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert hide_ok.status_code == 200
    assert hide_ok.json()["data"]["status"] == "HIDDEN"

    hide_again = api_client.post(
        f"/api/v1/products/{product_id}/hide",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert hide_again.status_code == 400
    assert hide_again.json()["error"]["code"] == "PRODUCT_STATE_CONFLICT"

    # Hiện lại -> AVAILABLE
    pub_ok = api_client.post(
        f"/api/v1/products/{product_id}/publish",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert pub_ok.status_code == 200
    assert pub_ok.json()["data"]["status"] == "AVAILABLE"

    # Danh sách tin của tôi -> 1 tin
    my_resp = api_client.get(
        "/api/v1/users/me/products",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert my_resp.status_code == 200
    assert my_resp.json()["meta"]["total_items"] == 1

    # Đánh dấu SOLD -> 200, đánh dấu lại -> 409
    sold_ok = api_client.post(
        f"/api/v1/products/{product_id}/mark-sold",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert sold_ok.status_code == 200
    assert sold_ok.json()["data"]["status"] == "SOLD"

    sold_again = api_client.post(
        f"/api/v1/products/{product_id}/mark-sold",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert sold_again.status_code == 409

    # Soft delete -> 200 status=DELETED
    del_ok = api_client.delete(
        f"/api/v1/products/{product_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert del_ok.status_code == 200
    assert del_ok.json()["data"]["status"] == "DELETED"

    # Tin đã xóa mềm không còn trong /users/me/products
    my_after = api_client.get(
        "/api/v1/users/me/products",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert my_after.status_code == 200
    assert my_after.json()["meta"]["total_items"] == 0

from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_wishlist_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            seller = User(
                display_name="Người Bán",
                email="wseller@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            buyer = User(
                display_name="Người Mua",
                email="wbuyer@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, seller, buyer])
            await session.flush()

            prod = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Giáo trình Xác suất Thống kê",
                description="Sách mới tinh, chưa ghi chép.",
                price_vnd=55_000,
                condition=ProductCondition.LIKE_NEW,
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            session.add(prod)
            await session.commit()
            return {"seller": seller.id, "buyer": buyer.id, "product": prod.id}

    return asyncio.run(_seed())


def test_wishlist_idempotent_add_list_and_remove(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_wishlist_data(test_db)
    seller_token, _ = create_access_token(ids["seller"], UserRole.USER)
    buyer_token, _ = create_access_token(ids["buyer"], UserRole.USER)

    # Chủ tin không được tự lưu tin của mình -> 409 WISHLIST_SELF_PRODUCT
    self_resp = api_client.put(
        f"/api/v1/me/wishlist/{ids['product']}",
        headers={"Authorization": f"Bearer {seller_token}"},
    )
    assert self_resp.status_code == 409
    assert self_resp.json()["error"]["code"] == "WISHLIST_SELF_PRODUCT"

    # Buyer thêm yêu thích lần 1 và lần 2 (idempotent)
    add1 = api_client.put(
        f"/api/v1/me/wishlist/{ids['product']}",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert add1.status_code == 200
    assert add1.json()["data"]["is_favorite"] is True

    add2 = api_client.put(
        f"/api/v1/me/wishlist/{ids['product']}",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert add2.status_code == 200
    assert add2.json()["data"]["created_at"] == add1.json()["data"]["created_at"]

    # Danh sách wishlist phân trang
    list_resp = api_client.get(
        "/api/v1/me/wishlist",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert list_resp.status_code == 200
    assert list_resp.json()["meta"]["total_items"] == 1
    assert list_resp.json()["data"][0]["product_id"] == str(ids["product"])

    # Xóa 2 lần liên tiếp (idempotent)
    del1 = api_client.delete(
        f"/api/v1/me/wishlist/{ids['product']}",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert del1.status_code == 200
    assert del1.json()["data"]["is_favorite"] is False

    del2 = api_client.delete(
        f"/api/v1/me/wishlist/{ids['product']}",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert del2.status_code == 200
    assert del2.json()["data"]["is_favorite"] is False

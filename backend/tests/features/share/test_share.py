from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_share_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            seller = User(
                display_name="Chủ Chia Sẻ",
                email="share@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, seller])
            await session.flush()

            p_avail = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Giáo trình Giải tích 1",
                description="Sách tốt",
                price_vnd=45_000,
                condition=ProductCondition.GOOD,
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            p_free_sold = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Đèn bàn tặng bạn",
                description="Cho tặng",
                price_vnd=0,
                condition=ProductCondition.FAIR,
                area="Thủ Đức",
                status=ProductStatus.SOLD,
            )
            p_hidden = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Tin ẩn",
                description="Đang ẩn",
                price_vnd=10_000,
                condition=ProductCondition.GOOD,
                area="Thủ Đức",
                status=ProductStatus.HIDDEN,
            )
            session.add_all([p_avail, p_free_sold, p_hidden])
            await session.commit()
            return {"avail": p_avail.id, "sold": p_free_sold.id, "hidden": p_hidden.id}

    return asyncio.run(_seed())


def test_share_metadata_public_and_unavailable(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_share_data(test_db)

    r_avail = api_client.get(f"/api/v1/products/{ids['avail']}/share-metadata")
    assert r_avail.status_code == 200
    d1 = r_avail.json()["data"]
    assert d1["price_text"] == "45.000 đ"
    assert d1["availability"] == "AVAILABLE"
    assert d1["canonical_url"].endswith(f"/p/{ids['avail']}")
    assert set(d1.keys()) == {"title", "price_text", "canonical_url", "availability"}

    r_sold = api_client.get(f"/api/v1/products/{ids['sold']}/share-metadata")
    assert r_sold.status_code == 200
    assert r_sold.json()["data"]["price_text"] == "Cho tặng"
    assert r_sold.json()["data"]["availability"] == "SOLD"

    r_hidden = api_client.get(f"/api/v1/products/{ids['hidden']}/share-metadata")
    assert r_hidden.status_code == 404
    assert r_hidden.json()["error"]["code"] == "PRODUCT_UNAVAILABLE"

from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.product_image import ProductImage
from app.models.purchase_confirmation import PurchaseConfirmation, PurchaseConfirmationStatus
from app.models.review import Review
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_browse_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat_books = Category(
                name="Sách & giáo trình", icon_key="book", sort_order=1, is_active=True
            )
            cat_elec = Category(name="Đồ điện tử", icon_key="devices", sort_order=2, is_active=True)
            cat_inactive = Category(
                name="Danh mục ẩn", icon_key="hidden", sort_order=9, is_active=False
            )
            session.add_all([cat_books, cat_elec, cat_inactive])
            await session.flush()

            seller = User(
                display_name="Nguyễn Văn Bán",
                email="seller@example.com",
                password_hash="hashed",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
                school="ĐH Quốc Gia",
            )
            buyer = User(
                display_name="Trần Thị Mua",
                email="buyer@example.com",
                password_hash="hashed",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            admin = User(
                display_name="Quản trị viên",
                email="admin@example.com",
                password_hash="hashed",
                role=UserRole.ADMIN,
                status=UserStatus.ACTIVE,
            )
            banned_seller = User(
                display_name="Bị Khóa",
                email="banned@example.com",
                password_hash="hashed",
                role=UserRole.USER,
                status=UserStatus.BANNED,
            )
            session.add_all([seller, buyer, admin, banned_seller])
            await session.flush()

            file_cover = StoredFile(
                owner_id=seller.id,
                storage_key="2026/12/cover.webp",
                mime_type="image/webp",
                size_bytes=1024,
                checksum="abc123",
            )
            session.add(file_cover)
            await session.flush()

            p_avail_book = Product(
                seller_id=seller.id,
                category_id=cat_books.id,
                title="Giáo trình Giải tích 1",
                price_vnd=45_000,
                condition=ProductCondition.GOOD,
                description="Sách còn mới, ghi chú ít.",
                area="Thủ Đức",
                negotiable=True,
                status=ProductStatus.AVAILABLE,
            )
            p_avail_elec = Product(
                seller_id=seller.id,
                category_id=cat_elec.id,
                title="Tai nghe Bluetooth",
                price_vnd=250_000,
                condition=ProductCondition.LIKE_NEW,
                description="Pin trâu, âm thanh tốt.",
                area="Quận 1",
                negotiable=False,
                status=ProductStatus.AVAILABLE,
            )
            p_sold = Product(
                seller_id=seller.id,
                category_id=cat_books.id,
                title="Sách Giải tích 2 đã bán",
                price_vnd=50_000,
                condition=ProductCondition.GOOD,
                description="Đã bán cho bạn cùng lớp.",
                area="Thủ Đức",
                negotiable=False,
                status=ProductStatus.SOLD,
            )
            p_hidden = Product(
                seller_id=seller.id,
                category_id=cat_books.id,
                title="Tin đang ẩn",
                price_vnd=30_000,
                condition=ProductCondition.FAIR,
                description="Đang tạm ẩn bởi chủ tin.",
                area="Thủ Đức",
                negotiable=False,
                status=ProductStatus.HIDDEN,
            )
            p_deleted = Product(
                seller_id=seller.id,
                category_id=cat_books.id,
                title="Tin đã xóa mềm",
                price_vnd=20_000,
                condition=ProductCondition.POOR,
                description="Đã xóa mềm.",
                area="Thủ Đức",
                negotiable=False,
                status=ProductStatus.DELETED,
            )
            p_banned_owner = Product(
                seller_id=banned_seller.id,
                category_id=cat_books.id,
                title="Tin của người bị khóa",
                price_vnd=90_000,
                condition=ProductCondition.GOOD,
                description="Không được hiển thị công khai.",
                area="Thủ Đức",
                negotiable=False,
                status=ProductStatus.AVAILABLE,
            )
            session.add_all(
                [p_avail_book, p_avail_elec, p_sold, p_hidden, p_deleted, p_banned_owner]
            )
            await session.flush()

            session.add(
                ProductImage(
                    product_id=p_avail_book.id,
                    file_id=file_cover.id,
                    image_url=f"/api/v1/files/{file_cover.id}/content",
                    sort_order=0,
                    is_cover=True,
                )
            )

            from app.models.conversation import Conversation

            conv = Conversation(
                product_id=p_sold.id,
                buyer_id=buyer.id,
                seller_id=seller.id,
            )
            session.add(conv)
            await session.flush()

            conf = PurchaseConfirmation(
                product_id=p_sold.id,
                conversation_id=conv.id,
                buyer_id=buyer.id,
                seller_id=seller.id,
                status=PurchaseConfirmationStatus.COMPLETED,
            )
            session.add(conf)
            await session.flush()

            session.add(
                Review(
                    transaction_confirmation_id=conf.id,
                    seller_id=seller.id,
                    buyer_id=buyer.id,
                    product_id=p_sold.id,
                    rating=5,
                    comment="Rất uy tín",
                )
            )
            await session.commit()

            return {
                "cat_books": cat_books.id,
                "cat_elec": cat_elec.id,
                "seller": seller.id,
                "buyer": buyer.id,
                "admin": admin.id,
                "banned_seller": banned_seller.id,
                "p_avail_book": p_avail_book.id,
                "p_avail_elec": p_avail_elec.id,
                "p_sold": p_sold.id,
                "p_hidden": p_hidden.id,
                "p_deleted": p_deleted.id,
                "p_banned_owner": p_banned_owner.id,
                "file_cover": file_cover.id,
            }

    return asyncio.run(_seed())


def test_list_active_categories(api_client: TestClient, test_db: SharedTestDB) -> None:
    _seed_browse_data(test_db)
    resp = api_client.get("/api/v1/categories")
    assert resp.status_code == 200
    items = resp.json()["data"]
    assert len(items) == 2
    assert [item["name"] for item in items] == ["Sách & giáo trình", "Đồ điện tử"]


def test_list_products_search_filter_sort_pagination(
    api_client: TestClient, test_db: SharedTestDB
) -> None:
    ids = _seed_browse_data(test_db)

    # Mặc định chỉ trả AVAILABLE của seller ACTIVE
    resp = api_client.get("/api/v1/products?sort=price_asc&page=1&page_size=10")
    assert resp.status_code == 200
    body = resp.json()
    assert body["meta"]["total_items"] == 2
    assert body["meta"]["total_pages"] == 1
    assert [p["price_vnd"] for p in body["data"]] == [45_000, 250_000]
    assert body["data"][0]["cover_image_url"].endswith(f"/api/v1/files/{ids['file_cover']}/content")

    # Tìm kiếm theo từ khóa q
    resp_q = api_client.get("/api/v1/products", params={"q": "Giải tích"})
    assert resp_q.status_code == 200
    assert len(resp_q.json()["data"]) == 1
    assert resp_q.json()["data"][0]["id"] == str(ids["p_avail_book"])

    # Lọc theo category + khoảng giá
    resp_filter = api_client.get(
        "/api/v1/products",
        params={"category_id": str(ids["cat_elec"]), "min_price": 100_000, "max_price": 300_000},
    )
    assert resp_filter.status_code == 200
    assert len(resp_filter.json()["data"]) == 1
    assert resp_filter.json()["data"][0]["id"] == str(ids["p_avail_elec"])

    # min_price > max_price -> 400 PRODUCT_QUERY_INVALID
    resp_bad = api_client.get(
        "/api/v1/products", params={"min_price": 500_000, "max_price": 100_000}
    )
    assert resp_bad.status_code == 400
    assert resp_bad.json()["error"]["code"] == "PRODUCT_QUERY_INVALID"


def test_product_detail_visibility_rules(api_client: TestClient, test_db: SharedTestDB) -> None:
    ids = _seed_browse_data(test_db)
    seller_token, _ = create_access_token(ids["seller"], UserRole.USER)
    buyer_token, _ = create_access_token(ids["buyer"], UserRole.USER)
    admin_token, _ = create_access_token(ids["admin"], UserRole.ADMIN)

    # Guest xem tin AVAILABLE kèm thống kê seller review
    resp_pub = api_client.get(f"/api/v1/products/{ids['p_avail_book']}")
    assert resp_pub.status_code == 200
    data = resp_pub.json()["data"]
    assert data["seller"]["review_average"] == 5.0
    assert data["seller"]["review_count"] == 1
    assert "email" not in data["seller"]

    # Guest không xem được tin HIDDEN hoặc tin của seller BANNED
    assert api_client.get(f"/api/v1/products/{ids['p_hidden']}").status_code == 404
    assert api_client.get(f"/api/v1/products/{ids['p_banned_owner']}").status_code == 404

    # Buyer khác cũng không xem được tin HIDDEN
    resp_buyer = api_client.get(
        f"/api/v1/products/{ids['p_hidden']}",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert resp_buyer.status_code == 404

    # Owner xem được tin HIDDEN nhưng không xem được tin DELETED
    resp_owner = api_client.get(
        f"/api/v1/products/{ids['p_hidden']}",
        headers={"Authorization": f"Bearer {seller_token}"},
    )
    assert resp_owner.status_code == 200
    assert (
        api_client.get(
            f"/api/v1/products/{ids['p_deleted']}",
            headers={"Authorization": f"Bearer {seller_token}"},
        ).status_code
        == 404
    )

    # Admin xem được cả tin DELETED
    resp_admin = api_client.get(
        f"/api/v1/products/{ids['p_deleted']}",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert resp_admin.status_code == 200


def test_list_seller_public_products(api_client: TestClient, test_db: SharedTestDB) -> None:
    ids = _seed_browse_data(test_db)
    resp = api_client.get(f"/api/v1/users/{ids['seller']}/products")
    assert resp.status_code == 200
    body = resp.json()
    # Gồm 2 AVAILABLE + 1 SOLD = 3 (ẩn HIDDEN và DELETED)
    assert body["meta"]["total_items"] == 3
    statuses = {item["status"] for item in body["data"]}
    assert statuses == {"AVAILABLE", "SOLD"}

    # Seller bị BANNED trả 404
    assert api_client.get(f"/api/v1/users/{ids['banned_seller']}/products").status_code == 404

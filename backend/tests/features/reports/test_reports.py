from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_report_data(db: SharedTestDB) -> dict[str, object]:
    async def _seed() -> dict[str, object]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            seller = User(
                display_name="Chủ Tin Report",
                email="rseller@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            reporter = User(
                display_name="Người Báo Cáo",
                email="reporter@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            other = User(
                display_name="Người Khác",
                email="rother@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, seller, reporter, other])
            await session.flush()

            product_ids: list[uuid.UUID] = []
            for idx in range(11):
                prod = Product(
                    seller_id=seller.id,
                    category_id=cat.id,
                    title=f"Tin đăng kiểm thử báo cáo số {idx}",
                    description="Mô tả tin đăng kiểm thử.",
                    price_vnd=50_000,
                    condition=ProductCondition.GOOD,
                    area="Thủ Đức",
                    status=ProductStatus.AVAILABLE,
                )
                session.add(prod)
                await session.flush()
                product_ids.append(prod.id)

            await session.commit()
            return {
                "seller": seller.id,
                "reporter": reporter.id,
                "other": other.id,
                "products": product_ids,
            }

    return asyncio.run(_seed())


def test_report_create_duplicate_validation_and_rate_limit(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_report_data(test_db)
    seller_id = ids["seller"]
    reporter_id = ids["reporter"]
    other_id = ids["other"]
    products = ids["products"]
    assert isinstance(seller_id, uuid.UUID)
    assert isinstance(reporter_id, uuid.UUID)
    assert isinstance(other_id, uuid.UUID)
    assert isinstance(products, list)

    seller_token, _ = create_access_token(seller_id, UserRole.USER)
    reporter_token, _ = create_access_token(reporter_id, UserRole.USER)
    other_token, _ = create_access_token(other_id, UserRole.USER)

    # Chủ tin không thể tự report -> 400 REPORT_INVALID_TARGET
    self_rep = api_client.post(
        "/api/v1/reports/products",
        headers={"Authorization": f"Bearer {seller_token}"},
        json={"product_id": str(products[0]), "reason": "SPAM"},
    )
    assert self_rep.status_code == 400
    assert self_rep.json()["error"]["code"] == "REPORT_INVALID_TARGET"

    # Lý do OTHER thiếu mô tả >= 10 ký tự -> 422
    bad_other = api_client.post(
        "/api/v1/reports/products",
        headers={"Authorization": f"Bearer {reporter_token}"},
        json={"product_id": str(products[0]), "reason": "OTHER", "description": "ngắn"},
    )
    assert bad_other.status_code == 422

    # Tạo report hợp lệ -> 201
    r1 = api_client.post(
        "/api/v1/reports/products",
        headers={"Authorization": f"Bearer {reporter_token}"},
        json={
            "product_id": str(products[0]),
            "reason": "MISLEADING",
            "description": "Ảnh không đúng với mô tả sản phẩm.",
        },
    )
    assert r1.status_code == 201
    report_id = r1.json()["data"]["id"]

    # Báo cáo trùng PENDING cùng sản phẩm -> 409 REPORT_ALREADY_PENDING
    r_dup = api_client.post(
        "/api/v1/reports/products",
        headers={"Authorization": f"Bearer {reporter_token}"},
        json={"product_id": str(products[0]), "reason": "SPAM"},
    )
    assert r_dup.status_code == 409
    assert r_dup.json()["error"]["code"] == "REPORT_ALREADY_PENDING"

    # Xem danh sách & chi tiết report của chính mình; người khác bị 403
    my_list = api_client.get(
        "/api/v1/me/reports",
        headers={"Authorization": f"Bearer {reporter_token}"},
    )
    assert my_list.status_code == 200
    assert my_list.json()["meta"]["total_items"] == 1

    my_detail = api_client.get(
        f"/api/v1/me/reports/{report_id}",
        headers={"Authorization": f"Bearer {reporter_token}"},
    )
    assert my_detail.status_code == 200
    assert my_detail.json()["data"]["reason"] == "MISLEADING"

    other_detail = api_client.get(
        f"/api/v1/me/reports/{report_id}",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert other_detail.status_code == 403

    # Gửi tiếp 9 report khác (tổng 10) thành công, lần thứ 11 bị 429 REPORT_RATE_LIMITED
    for idx in range(1, 10):
        resp = api_client.post(
            "/api/v1/reports/products",
            headers={"Authorization": f"Bearer {reporter_token}"},
            json={"product_id": str(products[idx]), "reason": "SPAM"},
        )
        assert resp.status_code == 201

    rate_limited = api_client.post(
        "/api/v1/reports/products",
        headers={"Authorization": f"Bearer {reporter_token}"},
        json={"product_id": str(products[10]), "reason": "SPAM"},
    )
    assert rate_limited.status_code == 429
    assert rate_limited.json()["error"]["code"] == "REPORT_RATE_LIMITED"
    assert "retry-after" in rate_limited.headers

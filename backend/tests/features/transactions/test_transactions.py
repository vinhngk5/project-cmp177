from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.models.category import Category
from app.models.conversation import Conversation
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_txn_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            seller = User(
                display_name="Người Bán TXN",
                email="tseller@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            buyer1 = User(
                display_name="Người Mua 1",
                email="tbuyer1@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            buyer2 = User(
                display_name="Người Mua 2",
                email="tbuyer2@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, seller, buyer1, buyer2])
            await session.flush()

            prod = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Bàn học gấp gọn sinh viên",
                description="Bàn gỗ chắc chắn, còn mới 90%.",
                price_vnd=120_000,
                condition=ProductCondition.GOOD,
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            session.add(prod)
            await session.flush()

            conv1 = Conversation(product_id=prod.id, buyer_id=buyer1.id, seller_id=seller.id)
            conv2 = Conversation(product_id=prod.id, buyer_id=buyer2.id, seller_id=seller.id)
            session.add_all([conv1, conv2])
            await session.commit()
            return {
                "seller": seller.id,
                "buyer1": buyer1.id,
                "buyer2": buyer2.id,
                "product": prod.id,
                "conv1": conv1.id,
                "conv2": conv2.id,
            }

    return asyncio.run(_seed())


def test_purchase_confirmation_decision_conflict_and_review_flow(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_txn_data(test_db)
    seller_token, _ = create_access_token(ids["seller"], UserRole.USER)
    buyer1_token, _ = create_access_token(ids["buyer1"], UserRole.USER)
    buyer2_token, _ = create_access_token(ids["buyer2"], UserRole.USER)

    # Buyer 1 và Buyer 2 cùng gửi yêu cầu xác nhận
    r1 = api_client.post(
        f"/api/v1/products/{ids['product']}/purchase-confirmations",
        headers={"Authorization": f"Bearer {buyer1_token}"},
        json={"conversation_id": str(ids["conv1"]), "buyer_note": "Đã nhận bàn"},
    )
    assert r1.status_code == 201
    conf1_id = r1.json()["data"]["id"]

    r2 = api_client.post(
        f"/api/v1/products/{ids['product']}/purchase-confirmations",
        headers={"Authorization": f"Bearer {buyer2_token}"},
        json={"conversation_id": str(ids["conv2"])},
    )
    assert r2.status_code == 201
    conf2_id = r2.json()["data"]["id"]

    # Buyer 1 không thể review trước khi Seller confirm -> 400
    early_rev = api_client.post(
        f"/api/v1/purchase-confirmations/{conf1_id}/review",
        headers={"Authorization": f"Bearer {buyer1_token}"},
        json={"rating": 5, "comment": "Rất tốt"},
    )
    assert early_rev.status_code == 400

    # Buyer 1 không có quyền tự confirm -> 403
    wrong_decider = api_client.post(
        f"/api/v1/purchase-confirmations/{conf1_id}/decision",
        headers={"Authorization": f"Bearer {buyer1_token}"},
        json={"decision": "CONFIRM"},
    )
    assert wrong_decider.status_code == 403

    # Seller CONFIRM cho Buyer 1 -> COMPLETED & Product -> SOLD
    confirm_resp = api_client.post(
        f"/api/v1/purchase-confirmations/{conf1_id}/decision",
        headers={"Authorization": f"Bearer {seller_token}"},
        json={"decision": "CONFIRM"},
    )
    assert confirm_resp.status_code == 200
    assert confirm_resp.json()["data"]["status"] == "COMPLETED"
    assert confirm_resp.json()["data"]["product_status"] == "SOLD"

    # Seller cố gắng CONFIRM yêu cầu của Buyer 2 (đã bị auto-reject) -> 409
    conflict_resp = api_client.post(
        f"/api/v1/purchase-confirmations/{conf2_id}/decision",
        headers={"Authorization": f"Bearer {seller_token}"},
        json={"decision": "CONFIRM"},
    )
    assert conflict_resp.status_code == 409

    # Buyer 1 thấy giao dịch trong pending-reviews
    pending = api_client.get(
        "/api/v1/me/pending-reviews",
        headers={"Authorization": f"Bearer {buyer1_token}"},
    )
    assert pending.status_code == 200
    assert pending.json()["meta"]["total_items"] == 1
    assert pending.json()["data"][0]["confirmation_id"] == conf1_id

    # Buyer 1 tạo review 5 sao -> 201, gửi lại lần 2 -> 409 REVIEW_ALREADY_EXISTS
    rev_ok = api_client.post(
        f"/api/v1/purchase-confirmations/{conf1_id}/review",
        headers={"Authorization": f"Bearer {buyer1_token}"},
        json={"rating": 5, "comment": "Giao dịch đúng hẹn, sản phẩm như mô tả."},
    )
    assert rev_ok.status_code == 201
    assert rev_ok.json()["data"]["rating"] == 5

    rev_dup = api_client.post(
        f"/api/v1/purchase-confirmations/{conf1_id}/review",
        headers={"Authorization": f"Bearer {buyer1_token}"},
        json={"rating": 4},
    )
    assert rev_dup.status_code == 409
    assert rev_dup.json()["error"]["code"] == "REVIEW_ALREADY_EXISTS"

    # Public reviews của seller cập nhật đúng điểm trung bình
    pub_reviews = api_client.get(f"/api/v1/users/{ids['seller']}/reviews")
    assert pub_reviews.status_code == 200
    assert pub_reviews.json()["data"]["average_rating"] == 5.0
    assert pub_reviews.json()["data"]["review_count"] == 1
    assert len(pub_reviews.json()["data"]["items"]) == 1

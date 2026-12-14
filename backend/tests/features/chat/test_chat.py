from __future__ import annotations

import asyncio
import uuid

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app.core.security import create_access_token
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_chat_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            seller = User(
                display_name="Người Bán Chat",
                email="cseller@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            buyer = User(
                display_name="Người Mua Chat",
                email="cbuyer@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            outsider = User(
                display_name="Người Ngoài",
                email="coutsider@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            banned = User(
                display_name="Bị Khóa",
                email="cbanned@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.BANNED,
            )
            session.add_all([cat, seller, buyer, outsider, banned])
            await session.flush()

            prod_avail = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Giáo trình Đại số tuyến tính",
                description="Sách còn đẹp, giao tại Thủ Đức.",
                price_vnd=40_000,
                condition=ProductCondition.GOOD,
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            prod_sold = Product(
                seller_id=seller.id,
                category_id=cat.id,
                title="Sách đã bán",
                description="Đã giao xong.",
                price_vnd=30_000,
                condition=ProductCondition.GOOD,
                area="Thủ Đức",
                status=ProductStatus.SOLD,
            )
            session.add_all([prod_avail, prod_sold])
            await session.commit()
            return {
                "seller": seller.id,
                "buyer": buyer.id,
                "outsider": outsider.id,
                "banned": banned.id,
                "prod_avail": prod_avail.id,
                "prod_sold": prod_sold.id,
            }

    return asyncio.run(_seed())


def test_chat_rest_conversations_messages_and_read(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_chat_data(test_db)
    seller_token, _ = create_access_token(ids["seller"], UserRole.USER)
    buyer_token, _ = create_access_token(ids["buyer"], UserRole.USER)
    outsider_token, _ = create_access_token(ids["outsider"], UserRole.USER)

    # Chủ tin không thể tự chat với chính mình -> 400
    self_chat = api_client.post(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {seller_token}"},
        json={"product_id": str(ids["prod_avail"])},
    )
    assert self_chat.status_code == 400

    # Không tạo mới hội thoại cho tin đã SOLD -> 409 PRODUCT_NOT_AVAILABLE
    sold_chat = api_client.post(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {buyer_token}"},
        json={"product_id": str(ids["prod_sold"])},
    )
    assert sold_chat.status_code == 409
    assert sold_chat.json()["error"]["code"] == "PRODUCT_NOT_AVAILABLE"

    # Buyer tạo hội thoại lần 1 (is_new=True) và lần 2 (is_new=False)
    c1 = api_client.post(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {buyer_token}"},
        json={"product_id": str(ids["prod_avail"])},
    )
    assert c1.status_code == 201
    conv_id = c1.json()["data"]["id"]
    assert c1.json()["data"]["is_new"] is True

    c2 = api_client.post(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {buyer_token}"},
        json={"product_id": str(ids["prod_avail"])},
    )
    assert c2.status_code == 201
    assert c2.json()["data"]["id"] == conv_id
    assert c2.json()["data"]["is_new"] is False

    # Outsider không được đọc lịch sử hội thoại -> 403
    outsider_resp = api_client.get(
        f"/api/v1/conversations/{conv_id}/messages",
        headers={"Authorization": f"Bearer {outsider_token}"},
    )
    assert outsider_resp.status_code == 403

    # Gửi tin qua WebSocket và kiểm tra ack + new + chống trùng client_message_id
    client_msg_id = str(uuid.uuid4())
    with (
        api_client.websocket_connect(f"/api/v1/ws/chat?token={seller_token}") as ws_seller,
        api_client.websocket_connect(f"/api/v1/ws/chat?token={buyer_token}") as ws_buyer,
    ):
        ws_buyer.send_json(
            {
                "event": "message.send",
                "data": {
                    "conversation_id": conv_id,
                    "client_message_id": client_msg_id,
                    "text": "Món này còn không bạn?",
                },
            }
        )
        ack = ws_buyer.receive_json()
        assert ack["event"] == "message.ack"
        assert ack["data"]["client_message_id"] == client_msg_id
        msg_id = ack["data"]["message_id"]

        new_msg = ws_seller.receive_json()
        assert new_msg["event"] == "message.new"
        assert new_msg["data"]["message"]["id"] == msg_id

        # Gửi lại trùng client_message_id -> trả ack với cùng message_id
        ws_buyer.send_json(
            {
                "event": "message.send",
                "data": {
                    "conversation_id": conv_id,
                    "client_message_id": client_msg_id,
                    "text": "Món này còn không bạn?",
                },
            }
        )
        ack_dup = ws_buyer.receive_json()
        assert ack_dup["event"] == "message.ack"
        assert ack_dup["data"]["message_id"] == msg_id

    # Seller xem danh sách hội thoại -> unread_count == 1
    list_seller = api_client.get(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {seller_token}"},
    )
    assert list_seller.status_code == 200
    assert list_seller.json()["data"][0]["unread_count"] == 1

    # Seller đánh dấu đã đọc -> unread_count == 0
    read_resp = api_client.post(
        f"/api/v1/conversations/{conv_id}/read",
        headers={"Authorization": f"Bearer {seller_token}"},
    )
    assert read_resp.status_code == 200
    assert read_resp.json()["data"]["unread_count"] == 0

    # Buyer tải lịch sử tin nhắn thấy read_at không còn None
    msgs = api_client.get(
        f"/api/v1/conversations/{conv_id}/messages",
        headers={"Authorization": f"Bearer {buyer_token}"},
    )
    assert msgs.status_code == 200
    assert len(msgs.json()["data"]) == 1
    assert msgs.json()["data"][0]["read_at"] is not None


def test_ws_auth_close_codes(api_client: TestClient, test_db: SharedTestDB) -> None:
    ids = _seed_chat_data(test_db)
    banned_token, _ = create_access_token(ids["banned"], UserRole.USER)

    with (
        pytest.raises(WebSocketDisconnect) as exc_unauth,
        api_client.websocket_connect("/api/v1/ws/chat?token=invalid-token"),
    ):
        pass
    assert exc_unauth.value.code == 4401

    with (
        pytest.raises(WebSocketDisconnect) as exc_banned,
        api_client.websocket_connect(f"/api/v1/ws/chat?token={banned_token}"),
    ):
        pass
    assert exc_banned.value.code == 4403

from __future__ import annotations

import asyncio
import uuid
from collections.abc import AsyncGenerator, Generator
from typing import Any

import fakeredis.aioredis
import pytest
import redis.asyncio as redis_async
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.pool import StaticPool

from app.core.database import Base, get_read_session, get_write_session
from app.core.redis import get_redis_client
from app.core.security import create_access_token
from app.main import app
from app.models.category import Category
from app.models.conversation import Conversation
from app.models.password_reset_token import PasswordResetToken
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.product_image import ProductImage
from app.models.purchase_confirmation import PurchaseConfirmation, PurchaseConfirmationStatus
from app.models.refresh_session import RefreshSession
from app.models.review import Review
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus

_PROFILE_TEST_TABLES = [
    Base.metadata.tables[StoredFile.__tablename__],
    Base.metadata.tables[User.__tablename__],
    Base.metadata.tables[RefreshSession.__tablename__],
    Base.metadata.tables[PasswordResetToken.__tablename__],
    Base.metadata.tables[Category.__tablename__],
    Base.metadata.tables[Product.__tablename__],
    Base.metadata.tables[ProductImage.__tablename__],
    Base.metadata.tables[Conversation.__tablename__],
    Base.metadata.tables[PurchaseConfirmation.__tablename__],
    Base.metadata.tables[Review.__tablename__],
]


class _ProfileTestDB:
    def __init__(self) -> None:
        self.engine: AsyncEngine = create_async_engine(
            "sqlite+aiosqlite:///:memory:",
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )
        self.session_factory: async_sessionmaker[AsyncSession] = async_sessionmaker(
            self.engine,
            expire_on_commit=False,
            autoflush=False,
        )

    async def setup(self) -> None:
        async with self.engine.begin() as conn:
            await conn.run_sync(
                lambda sync_conn: Base.metadata.create_all(sync_conn, tables=_PROFILE_TEST_TABLES)
            )

    async def teardown(self) -> None:
        await self.engine.dispose()


@pytest.fixture
def profile_test_env() -> Generator[tuple[TestClient, _ProfileTestDB]]:
    test_db = _ProfileTestDB()
    asyncio.run(test_db.setup())
    fake_redis: redis_async.Redis = fakeredis.aioredis.FakeRedis(decode_responses=True)

    async def override_write_session() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    async def override_read_session() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            yield session

    def override_redis_client() -> redis_async.Redis:
        return fake_redis

    app.dependency_overrides[get_write_session] = override_write_session
    app.dependency_overrides[get_read_session] = override_read_session
    app.dependency_overrides[get_redis_client] = override_redis_client

    try:
        with TestClient(app) as client:
            yield client, test_db
    finally:
        app.dependency_overrides.pop(get_write_session, None)
        app.dependency_overrides.pop(get_read_session, None)
        app.dependency_overrides.pop(get_redis_client, None)
        asyncio.run(fake_redis.aclose())
        asyncio.run(test_db.teardown())


def _register_and_login(
    client: TestClient,
    *,
    email: str,
    display_name: str = "Nguyen Van A",
    password: str = "Example123",
) -> dict[str, Any]:
    reg_res = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": display_name,
            "email": email,
            "password": password,
            "password_confirmation": password,
        },
    )
    assert reg_res.status_code == 201
    login_res = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login_res.status_code == 200
    data: dict[str, Any] = login_res.json()["data"]
    return data


def test_get_my_profile_success_and_auth_guards(
    profile_test_env: tuple[TestClient, _ProfileTestDB],
) -> None:
    client, test_db = profile_test_env

    # Thiếu Bearer token -> 401
    unauth = client.get("/api/v1/users/me")
    assert unauth.status_code == 401
    assert unauth.json()["error"]["code"] == "AUTH_REQUIRED"

    login_data = _register_and_login(client, email="me@example.com")
    headers = {"Authorization": f"Bearer {login_data['access_token']}"}

    res = client.get("/api/v1/users/me", headers=headers)
    assert res.status_code == 200
    data = res.json()["data"]
    assert data["id"] == login_data["user"]["id"]
    assert data["display_name"] == "Nguyen Van A"
    assert data["school"] is None
    assert data["school_disclaimer"] == "Thông tin do người dùng tự khai báo"
    assert data["bio"] is None
    assert data["default_area"] is None
    assert data["avatar_url"] is None
    assert data["created_at"].endswith("Z")

    # Tài khoản bị BANNED -> 403 ACCOUNT_BANNED
    user_id = uuid.UUID(login_data["user"]["id"])

    async def ban_user() -> None:
        async with test_db.session_factory() as session:
            user = await session.get(User, user_id)
            assert user is not None
            user.status = UserStatus.BANNED
            await session.commit()

    asyncio.run(ban_user())

    banned_res = client.get("/api/v1/users/me", headers=headers)
    assert banned_res.status_code == 403
    assert banned_res.json()["error"]["code"] == "ACCOUNT_BANNED"


def test_patch_my_profile_partial_update_clear_and_validation(
    profile_test_env: tuple[TestClient, _ProfileTestDB],
) -> None:
    client, _ = profile_test_env
    login_data = _register_and_login(client, email="patch@example.com")
    headers = {"Authorization": f"Bearer {login_data['access_token']}"}

    # Cập nhật đầy đủ các trường hồ sơ
    res = client.patch(
        "/api/v1/users/me",
        headers=headers,
        json={
            "display_name": "  Tran Thi B  ",
            "school": "  Đại học Bách Khoa  ",
            "bio": "  Sinh viên năm 3, thanh lý giáo trình.  ",
            "default_area": "  Khu vực Thủ Đức  ",
        },
    )
    assert res.status_code == 200
    data = res.json()["data"]
    assert data["display_name"] == "Tran Thi B"
    assert data["school"] == "Đại học Bách Khoa"
    assert data["bio"] == "Sinh viên năm 3, thanh lý giáo trình."
    assert data["default_area"] == "Khu vực Thủ Đức"

    # Cập nhật 1 phần (chỉ bio) không làm mất các trường khác
    partial_res = client.patch(
        "/api/v1/users/me",
        headers=headers,
        json={"bio": "Cập nhật giới thiệu ngắn."},
    )
    assert partial_res.status_code == 200
    partial_data = partial_res.json()["data"]
    assert partial_data["display_name"] == "Tran Thi B"
    assert partial_data["school"] == "Đại học Bách Khoa"
    assert partial_data["default_area"] == "Khu vực Thủ Đức"
    assert partial_data["bio"] == "Cập nhật giới thiệu ngắn."

    # Gửi null để xóa trường nullable
    clear_res = client.patch(
        "/api/v1/users/me",
        headers=headers,
        json={"school": None, "bio": "   ", "default_area": None},
    )
    assert clear_res.status_code == 200
    cleared = clear_res.json()["data"]
    assert cleared["school"] is None
    assert cleared["bio"] is None
    assert cleared["default_area"] is None
    assert cleared["display_name"] == "Tran Thi B"

    # Validation 422
    assert (
        client.patch("/api/v1/users/me", headers=headers, json={"display_name": None}).status_code
        == 422
    )
    assert (
        client.patch("/api/v1/users/me", headers=headers, json={"display_name": " A "}).status_code
        == 422
    )
    assert (
        client.patch("/api/v1/users/me", headers=headers, json={"school": "S" * 81}).status_code
        == 422
    )
    assert (
        client.patch("/api/v1/users/me", headers=headers, json={"bio": "B" * 201}).status_code
        == 422
    )
    assert (
        client.patch("/api/v1/users/me", headers=headers, json={"default_area": "X"}).status_code
        == 422
    )


def test_patch_my_profile_avatar_ownership_and_removal(
    profile_test_env: tuple[TestClient, _ProfileTestDB],
) -> None:
    client, test_db = profile_test_env
    user_a = _register_and_login(client, email="avatar.a@example.com")
    user_b = _register_and_login(client, email="avatar.b@example.com")
    headers_a = {"Authorization": f"Bearer {user_a['access_token']}"}

    user_a_id = uuid.UUID(user_a["user"]["id"])
    user_b_id = uuid.UUID(user_b["user"]["id"])
    own_file_id = uuid.uuid4()
    other_file_id = uuid.uuid4()

    async def seed_files() -> None:
        async with test_db.session_factory() as session:
            session.add_all(
                [
                    StoredFile(
                        id=own_file_id,
                        owner_id=user_a_id,
                        storage_key=f"avatars/{own_file_id}.webp",
                        mime_type="image/webp",
                        size_bytes=12000,
                        checksum="a" * 64,
                    ),
                    StoredFile(
                        id=other_file_id,
                        owner_id=user_b_id,
                        storage_key=f"avatars/{other_file_id}.webp",
                        mime_type="image/webp",
                        size_bytes=15000,
                        checksum="b" * 64,
                    ),
                ]
            )
            await session.commit()

    asyncio.run(seed_files())

    # File không tồn tại -> 400 PROFILE_INVALID_DATA
    missing_res = client.patch(
        "/api/v1/users/me",
        headers=headers_a,
        json={"avatar_file_id": str(uuid.uuid4())},
    )
    assert missing_res.status_code == 400
    assert missing_res.json()["error"]["code"] == "PROFILE_INVALID_DATA"

    # File thuộc user khác -> 403 FORBIDDEN
    other_res = client.patch(
        "/api/v1/users/me",
        headers=headers_a,
        json={"avatar_file_id": str(other_file_id)},
    )
    assert other_res.status_code == 403
    assert other_res.json()["error"]["code"] == "FORBIDDEN"

    # File thuộc chính mình -> 200 và sinh avatar_url
    ok_res = client.patch(
        "/api/v1/users/me",
        headers=headers_a,
        json={"avatar_file_id": str(own_file_id)},
    )
    assert ok_res.status_code == 200
    assert ok_res.json()["data"]["avatar_url"].endswith(f"/api/v1/files/{own_file_id}/content")

    # Gửi null để gỡ ảnh đại diện
    remove_res = client.patch(
        "/api/v1/users/me",
        headers=headers_a,
        json={"avatar_file_id": None},
    )
    assert remove_res.status_code == 200
    assert remove_res.json()["data"]["avatar_url"] is None


def test_get_public_profile_privacy_stats_and_products(
    profile_test_env: tuple[TestClient, _ProfileTestDB],
) -> None:
    client, test_db = profile_test_env
    seller = _register_and_login(
        client,
        email="private.seller@example.com",
        display_name="Seller Uy Tin",
    )
    buyer_1 = _register_and_login(client, email="buyer1@example.com", display_name="Buyer 1")
    buyer_2 = _register_and_login(client, email="buyer2@example.com", display_name="Buyer 2")

    seller_headers = {"Authorization": f"Bearer {seller['access_token']}"}
    client.patch(
        "/api/v1/users/me",
        headers=seller_headers,
        json={
            "school": "Đại học Khoa học Tự nhiên",
            "bio": "Bán đồ cũ sinh viên giá mềm",
            "default_area": "Khu vực riêng tư không lộ",
        },
    )

    seller_id = uuid.UUID(seller["user"]["id"])
    buyer_1_id = uuid.UUID(buyer_1["user"]["id"])
    buyer_2_id = uuid.UUID(buyer_2["user"]["id"])
    cover_file_id = uuid.uuid4()

    async def seed_marketplace_data() -> None:
        async with test_db.session_factory() as session:
            category = Category(name="Sách & giáo trình", sort_order=1, is_active=True)
            session.add(category)
            await session.flush()

            cover_file = StoredFile(
                id=cover_file_id,
                owner_id=seller_id,
                storage_key=f"products/{cover_file_id}.jpg",
                mime_type="image/jpeg",
                size_bytes=50000,
                checksum="c" * 64,
            )
            session.add(cover_file)
            await session.flush()

            p_avail_1 = Product(
                seller_id=seller_id,
                category_id=category.id,
                title="Giáo trình Giải tích 1",
                price_vnd=45000,
                condition=ProductCondition.GOOD,
                description="Còn mới",
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            p_avail_2 = Product(
                seller_id=seller_id,
                category_id=category.id,
                title="Bàn học gấp gọn",
                price_vnd=120000,
                condition=ProductCondition.LIKE_NEW,
                description="Ít dùng",
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            p_hidden = Product(
                seller_id=seller_id,
                category_id=category.id,
                title="Tin đang ẩn",
                price_vnd=30000,
                condition=ProductCondition.FAIR,
                description="Ẩn",
                area="Thủ Đức",
                status=ProductStatus.HIDDEN,
            )
            p_blocked = Product(
                seller_id=seller_id,
                category_id=category.id,
                title="Tin bị gỡ",
                price_vnd=30000,
                condition=ProductCondition.FAIR,
                description="Bị gỡ",
                area="Thủ Đức",
                status=ProductStatus.BLOCKED,
            )
            session.add_all([p_avail_1, p_avail_2, p_hidden, p_blocked])
            await session.flush()

            session.add(
                ProductImage(
                    product_id=p_avail_1.id,
                    file_id=cover_file.id,
                    image_url=f"/api/v1/files/{cover_file.id}/content",
                    sort_order=0,
                    is_cover=True,
                )
            )

            conv_1 = Conversation(product_id=p_avail_1.id, buyer_id=buyer_1_id, seller_id=seller_id)
            conv_2 = Conversation(product_id=p_avail_2.id, buyer_id=buyer_2_id, seller_id=seller_id)
            session.add_all([conv_1, conv_2])
            await session.flush()

            conf_1 = PurchaseConfirmation(
                product_id=p_avail_1.id,
                conversation_id=conv_1.id,
                buyer_id=buyer_1_id,
                seller_id=seller_id,
                status=PurchaseConfirmationStatus.COMPLETED,
            )
            conf_2 = PurchaseConfirmation(
                product_id=p_avail_2.id,
                conversation_id=conv_2.id,
                buyer_id=buyer_2_id,
                seller_id=seller_id,
                status=PurchaseConfirmationStatus.COMPLETED,
            )
            conf_pending = PurchaseConfirmation(
                product_id=p_hidden.id,
                conversation_id=conv_1.id,
                buyer_id=buyer_1_id,
                seller_id=seller_id,
                status=PurchaseConfirmationStatus.PENDING,
            )
            session.add_all([conf_1, conf_2, conf_pending])
            await session.flush()

            session.add_all(
                [
                    Review(
                        transaction_confirmation_id=conf_1.id,
                        seller_id=seller_id,
                        buyer_id=buyer_1_id,
                        product_id=p_avail_1.id,
                        rating=5,
                        comment="Giao dịch nhanh gọn",
                    ),
                    Review(
                        transaction_confirmation_id=conf_2.id,
                        seller_id=seller_id,
                        buyer_id=buyer_2_id,
                        product_id=p_avail_2.id,
                        rating=4,
                        comment="Đồ đúng mô tả",
                    ),
                ]
            )
            await session.commit()

    asyncio.run(seed_marketplace_data())

    # Guest xem hồ sơ công khai
    res = client.get(f"/api/v1/users/{seller_id}")
    assert res.status_code == 200
    data = res.json()["data"]

    # Kiểm tra strict Privacy DTO allowlist
    for forbidden_field in (
        "email",
        "password_hash",
        "ban_reason",
        "banned_at",
        "default_area",
        "role",
        "status",
    ):
        assert forbidden_field not in data
    assert "private.seller@example.com" not in res.text
    assert "Khu vực riêng tư không lộ" not in res.text

    # Kiểm tra thống kê uy tín & danh sách sản phẩm công khai
    assert data["display_name"] == "Seller Uy Tin"
    assert data["school"] == "Đại học Khoa học Tự nhiên"
    assert data["review_count"] == 2
    assert data["review_average"] == 4.5
    assert data["completed_confirmations_count"] == 2

    titles = {item["title"] for item in data["products"]}
    assert titles == {"Giáo trình Giải tích 1", "Bàn học gấp gọn"}
    book_item = next(item for item in data["products"] if item["title"] == "Giáo trình Giải tích 1")
    assert book_item["cover_image_url"].endswith(f"/api/v1/files/{cover_file_id}/content")


def test_get_public_profile_not_found_and_banned_visibility(
    profile_test_env: tuple[TestClient, _ProfileTestDB],
) -> None:
    client, test_db = profile_test_env
    target = _register_and_login(client, email="target@example.com")
    viewer = _register_and_login(client, email="viewer@example.com")
    target_id = uuid.UUID(target["user"]["id"])
    viewer_id = uuid.UUID(viewer["user"]["id"])

    # UUID không tồn tại -> 404 USER_NOT_FOUND
    missing = client.get(f"/api/v1/users/{uuid.uuid4()}")
    assert missing.status_code == 404
    assert missing.json()["error"]["code"] == "USER_NOT_FOUND"

    # Khóa target và nâng quyền viewer lên ADMIN
    async def update_roles_and_status() -> None:
        async with test_db.session_factory() as session:
            target_user = await session.get(User, target_id)
            viewer_user = await session.get(User, viewer_id)
            assert target_user is not None and viewer_user is not None
            target_user.status = UserStatus.BANNED
            target_user.ban_reason = "Vi phạm nghiêm trọng nội bộ"
            viewer_user.role = UserRole.ADMIN
            await session.commit()

    asyncio.run(update_roles_and_status())

    # Guest không thấy tài khoản BANNED -> 404 USER_NOT_FOUND (không lộ ban_reason)
    guest_res = client.get(f"/api/v1/users/{target_id}")
    assert guest_res.status_code == 404
    assert guest_res.json()["error"]["code"] == "USER_NOT_FOUND"
    assert "Vi phạm nghiêm trọng nội bộ" not in guest_res.text

    # Admin vẫn xem được hồ sơ công khai để kiểm duyệt
    admin_token, _ = create_access_token(viewer_id, UserRole.ADMIN.value)
    admin_res = client.get(
        f"/api/v1/users/{target_id}",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert admin_res.status_code == 200
    assert admin_res.json()["data"]["id"] == str(target_id)

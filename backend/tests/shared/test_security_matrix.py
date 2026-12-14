from __future__ import annotations

import asyncio
import uuid
from collections.abc import AsyncGenerator, Generator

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

from app.core.config import settings
from app.core.database import Base, get_read_session, get_write_session
from app.core.redis import RedisManager, get_redis_client
from app.main import app
from app.models.password_reset_token import PasswordResetToken
from app.models.refresh_session import RefreshSession
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException
from app.shared.permissions import (
    ensure_conversation_participant,
    ensure_not_self,
    ensure_owner,
)
from app.shared.rate_limit import (
    RedisSlidingWindowRateLimiter,
    enforce_report_rate_limit,
    login_rate_limiter,
    report_rate_limiter,
)

_AUTH_TEST_TABLES = [
    Base.metadata.tables[StoredFile.__tablename__],
    Base.metadata.tables[User.__tablename__],
    Base.metadata.tables[RefreshSession.__tablename__],
    Base.metadata.tables[PasswordResetToken.__tablename__],
]


class _SecurityTestDB:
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
                lambda sync_conn: Base.metadata.create_all(sync_conn, tables=_AUTH_TEST_TABLES)
            )

    async def teardown(self) -> None:
        await self.engine.dispose()


@pytest.fixture
def security_client() -> Generator[tuple[TestClient, redis_async.Redis]]:
    test_db = _SecurityTestDB()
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
            yield client, fake_redis
    finally:
        app.dependency_overrides.pop(get_write_session, None)
        app.dependency_overrides.pop(get_read_session, None)
        app.dependency_overrides.pop(get_redis_client, None)
        asyncio.run(fake_redis.aclose())
        asyncio.run(test_db.teardown())


def _make_user(role: UserRole = UserRole.USER) -> User:
    return User(
        id=uuid.uuid4(),
        display_name="Sinh Vien Test",
        email=f"{uuid.uuid4().hex}@example.com",
        password_hash="hashed",
        role=role,
        status=UserStatus.ACTIVE,
        email_verified=False,
    )


def test_permission_helpers_owner_participant_and_not_self() -> None:
    owner = _make_user(UserRole.USER)
    other = _make_user(UserRole.USER)
    admin = _make_user(UserRole.ADMIN)

    # Chủ sở hữu luôn được phép
    ensure_owner(owner, owner.id)

    # Người khác bị từ chối 403 FORBIDDEN
    with pytest.raises(AppException) as exc_other:
        ensure_owner(other, owner.id)
    assert exc_other.value.status_code == 403
    assert exc_other.value.code == "FORBIDDEN"

    # Admin chỉ được phép khi allow_admin=True
    with pytest.raises(AppException) as exc_admin_denied:
        ensure_owner(admin, owner.id, allow_admin=False)
    assert exc_admin_denied.value.status_code == 403
    ensure_owner(admin, owner.id, allow_admin=True)

    # Kiểm tra participant hội thoại
    ensure_conversation_participant(owner, owner.id, other.id)
    ensure_conversation_participant(other, owner.id, other.id)
    with pytest.raises(AppException) as exc_outsider:
        ensure_conversation_participant(admin, owner.id, other.id)
    assert exc_outsider.value.status_code == 403
    assert exc_outsider.value.code == "FORBIDDEN"

    # Kiểm tra chặn tự thao tác
    ensure_not_self(owner, other.id, code="WISHLIST_SELF_PRODUCT")
    with pytest.raises(AppException) as exc_self:
        ensure_not_self(owner, owner.id, code="WISHLIST_SELF_PRODUCT")
    assert exc_self.value.status_code == 409
    assert exc_self.value.code == "WISHLIST_SELF_PRODUCT"


def test_login_rate_limit_blocks_after_five_failures_and_resets_on_success(
    security_client: tuple[TestClient, redis_async.Redis],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _ = security_client
    current_time = [1_700_000_000.0]
    monkeypatch.setattr(login_rate_limiter, "_clock", lambda: current_time[0])
    monkeypatch.setattr(settings, "trust_proxy_headers", True)

    email = "ratelimit@example.com"
    password = "ValidPassword123"
    reg = client.post(
        "/api/v1/auth/register",
        json={
            "display_name": "Rate Limit User",
            "email": email,
            "password": password,
            "password_confirmation": password,
        },
    )
    assert reg.status_code == 201

    # Sai 3 lần rồi đăng nhập đúng -> bộ đếm phải được reset về 0
    for _ in range(3):
        res = client.post(
            "/api/v1/auth/login",
            json={"email": email, "password": "WrongPassword1"},
            headers={"X-Forwarded-For": "203.0.113.10"},
        )
        assert res.status_code == 401

    ok_res = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
        headers={"X-Forwarded-For": "203.0.113.10"},
    )
    assert ok_res.status_code == 200

    # Sai 5 lần liên tiếp -> 401; lần thứ 6 -> 429 RATE_LIMITED kèm Retry-After
    for _ in range(5):
        res = client.post(
            "/api/v1/auth/login",
            json={"email": email, "password": "WrongPassword2"},
            headers={"X-Forwarded-For": "203.0.113.10"},
        )
        assert res.status_code == 401

    blocked = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
        headers={"X-Forwarded-For": "203.0.113.10"},
    )
    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"
    retry_after = int(blocked.headers["Retry-After"])
    assert 0 < retry_after <= settings.login_rate_limit_window_seconds

    # IP khác hoặc email khác không bị khóa chéo
    other_ip = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
        headers={"X-Forwarded-For": "203.0.113.99"},
    )
    assert other_ip.status_code == 200

    other_email = client.post(
        "/api/v1/auth/login",
        json={"email": "other@example.com", "password": "WrongPassword2"},
        headers={"X-Forwarded-For": "203.0.113.10"},
    )
    assert other_email.status_code == 401

    # Qua cửa sổ 15 phút -> IP cũ được phép đăng nhập lại
    current_time[0] += settings.login_rate_limit_window_seconds + 1
    after_window = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
        headers={"X-Forwarded-For": "203.0.113.10"},
    )
    assert after_window.status_code == 200


def test_report_rate_limit_ten_per_day_and_window_expiry(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    fake_redis: redis_async.Redis = fakeredis.aioredis.FakeRedis(decode_responses=True)
    current_time = [1_700_000_000.0]
    monkeypatch.setattr(report_rate_limiter, "_clock", lambda: current_time[0])
    user_id = uuid.uuid4()

    async def run_report_checks() -> None:
        for _ in range(10):
            await enforce_report_rate_limit(fake_redis, user_id)

        with pytest.raises(AppException) as exc_info:
            await enforce_report_rate_limit(fake_redis, user_id)
        assert exc_info.value.status_code == 429
        assert exc_info.value.code == "REPORT_RATE_LIMITED"
        assert int(exc_info.value.headers["Retry-After"]) > 0

        # Hết 24 giờ -> cho phép báo cáo trở lại
        current_time[0] += 86401
        await enforce_report_rate_limit(fake_redis, user_id)
        await fake_redis.aclose()

    asyncio.run(run_report_checks())


def test_redis_manager_lifecycle_and_uninitialized_error() -> None:
    manager = RedisManager()
    with pytest.raises(RuntimeError):
        manager.get_client()

    manager.init_redis()
    client = manager.get_client()
    assert client is not None
    asyncio.run(manager.close())
    with pytest.raises(RuntimeError):
        manager.get_client()


def test_sliding_window_limiter_remaining_and_reset() -> None:
    fake_redis: redis_async.Redis = fakeredis.aioredis.FakeRedis(decode_responses=True)
    limiter = RedisSlidingWindowRateLimiter(
        max_requests=2,
        window_seconds=60,
        key_prefix="rl:test",
    )

    async def run_checks() -> None:
        first = await limiter.consume(fake_redis, "k1")
        assert first.allowed is True
        assert first.remaining == 1

        second = await limiter.consume(fake_redis, "k1")
        assert second.allowed is True
        assert second.remaining == 0

        third = await limiter.consume(fake_redis, "k1")
        assert third.allowed is False
        assert third.retry_after > 0

        await limiter.reset(fake_redis, "k1")
        after_reset = await limiter.check(fake_redis, "k1")
        assert after_reset.allowed is True
        assert after_reset.remaining == 2
        await fake_redis.aclose()

    asyncio.run(run_checks())

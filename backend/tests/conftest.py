from __future__ import annotations

import asyncio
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

import app.models  # noqa: F401
from app.core.config import settings
from app.core.database import Base, get_read_session, get_write_session
from app.core.redis import get_redis_client
from app.main import app as fastapi_app


class SharedTestDB:
    """Cơ sở dữ liệu SQLite in-memory dùng chung cho các bài kiểm thử API."""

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
            await conn.run_sync(Base.metadata.create_all)

    async def teardown(self) -> None:
        await self.engine.dispose()


@pytest.fixture
def test_db() -> Generator[SharedTestDB]:
    db = SharedTestDB()
    asyncio.run(db.setup())
    try:
        yield db
    finally:
        asyncio.run(db.teardown())


@pytest.fixture
def fake_redis() -> Generator[redis_async.Redis]:
    client = fakeredis.aioredis.FakeRedis(decode_responses=True)
    try:
        yield client
    finally:
        asyncio.run(client.aclose())


@pytest.fixture(autouse=True)
def _isolate_env_defaults(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(settings, "require_email_verification", False)


@pytest.fixture
def api_client(
    test_db: SharedTestDB,
    fake_redis: redis_async.Redis,
) -> Generator[TestClient]:

    async def _override_read() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            yield session

    async def _override_write() -> AsyncGenerator[AsyncSession]:
        async with test_db.session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    async def _override_redis() -> redis_async.Redis:
        return fake_redis

    fastapi_app.dependency_overrides[get_read_session] = _override_read
    fastapi_app.dependency_overrides[get_write_session] = _override_write
    fastapi_app.dependency_overrides[get_redis_client] = _override_redis
    try:
        with TestClient(fastapi_app) as client:
            yield client
    finally:
        fastapi_app.dependency_overrides.clear()

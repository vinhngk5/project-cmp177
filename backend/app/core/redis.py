from __future__ import annotations

import redis.asyncio as redis_async

from app.core.config import settings


class RedisManager:
    """Quản lý vòng đời kết nối Redis dùng chung cho rate limit và trạng thái phân tán."""

    def __init__(self) -> None:
        self._client: redis_async.Redis | None = None

    def init_redis(self) -> None:
        """Khởi tạo async Redis client từ cấu hình hệ thống."""
        self._client = redis_async.from_url(
            settings.redis_url,
            encoding="utf-8",
            decode_responses=True,
        )

    async def close(self) -> None:
        """Đóng connection pool Redis khi ứng dụng tắt."""
        if self._client is not None:
            await self._client.aclose()
            self._client = None

    def get_client(self) -> redis_async.Redis:
        if self._client is None:
            raise RuntimeError("RedisManager chưa được khởi tạo!")
        return self._client


redis_manager = RedisManager()


def get_redis_client() -> redis_async.Redis:
    """Dependency cung cấp Redis async client cho các endpoint."""
    return redis_manager.get_client()

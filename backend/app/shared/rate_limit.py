from __future__ import annotations

import math
import time
import uuid
from collections.abc import Callable
from dataclasses import dataclass

import redis.asyncio as redis_async
from fastapi import Request, status

from app.core.config import settings
from app.shared.exceptions import AppException


@dataclass(frozen=True, slots=True)
class RateLimitStatus:
    allowed: bool
    remaining: int
    retry_after: int


class RedisSlidingWindowRateLimiter:
    """Giới hạn tần suất phân tán bằng Sliding Window trên Redis ZSET (an toàn nhiều worker)."""

    def __init__(
        self,
        *,
        max_requests: int,
        window_seconds: int,
        key_prefix: str,
        clock: Callable[[], float] = time.time,
    ) -> None:
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self.key_prefix = key_prefix
        self._clock = clock

    def _build_key(self, identifier: str) -> str:
        return f"{self.key_prefix}:{identifier}"

    def _compute_retry_after(
        self,
        oldest_entries: list[tuple[str, float]],
        now_ms: int,
        window_ms: int,
    ) -> int:
        if not oldest_entries:
            return self.window_seconds
        oldest_score = float(oldest_entries[0][1])
        remaining_ms = (oldest_score + window_ms) - now_ms
        return max(1, math.ceil(remaining_ms / 1000))

    async def check(self, redis: redis_async.Redis, identifier: str) -> RateLimitStatus:
        """Kiểm tra trạng thái giới hạn hiện tại mà chưa ghi nhận thêm lượt mới."""
        key = self._build_key(identifier)
        now_ms = int(self._clock() * 1000)
        window_ms = self.window_seconds * 1000
        cutoff_ms = now_ms - window_ms

        async with redis.pipeline(transaction=True) as pipe:
            pipe.zremrangebyscore(key, "-inf", cutoff_ms)
            pipe.zcard(key)
            pipe.zrange(key, 0, 0, withscores=True)
            results = await pipe.execute()

        current_count = int(results[1])
        oldest_entries: list[tuple[str, float]] = results[2]

        if current_count >= self.max_requests:
            retry_after = self._compute_retry_after(oldest_entries, now_ms, window_ms)
            return RateLimitStatus(allowed=False, remaining=0, retry_after=retry_after)

        return RateLimitStatus(
            allowed=True,
            remaining=max(0, self.max_requests - current_count),
            retry_after=0,
        )

    async def record(self, redis: redis_async.Redis, identifier: str) -> RateLimitStatus:
        """Ghi nhận thêm một sự kiện vào cửa sổ trượt và trả về trạng thái cập nhật."""
        key = self._build_key(identifier)
        now_ms = int(self._clock() * 1000)
        window_ms = self.window_seconds * 1000
        cutoff_ms = now_ms - window_ms
        member = f"{now_ms}:{uuid.uuid4().hex}"

        async with redis.pipeline(transaction=True) as pipe:
            pipe.zremrangebyscore(key, "-inf", cutoff_ms)
            pipe.zadd(key, {member: now_ms})
            pipe.zcard(key)
            pipe.pexpire(key, window_ms + 1000)
            pipe.zrange(key, 0, 0, withscores=True)
            results = await pipe.execute()

        current_count = int(results[2])
        oldest_entries: list[tuple[str, float]] = results[4]
        allowed = current_count <= self.max_requests
        retry_after = 0 if allowed else self._compute_retry_after(oldest_entries, now_ms, window_ms)
        return RateLimitStatus(
            allowed=allowed,
            remaining=max(0, self.max_requests - current_count),
            retry_after=retry_after,
        )

    async def consume(self, redis: redis_async.Redis, identifier: str) -> RateLimitStatus:
        """Kiểm tra và tiêu thụ 1 lượt nếu còn hạn mức trong cửa sổ hiện tại."""
        current = await self.check(redis, identifier)
        if not current.allowed:
            return current
        return await self.record(redis, identifier)

    async def reset(self, redis: redis_async.Redis, identifier: str) -> None:
        """Xóa toàn bộ bộ đếm của định danh (ví dụ sau khi đăng nhập thành công)."""
        await redis.delete(self._build_key(identifier))


def get_client_ip(request: Request) -> str:
    """Trích xuất địa chỉ IP client an toàn theo cấu hình proxy."""
    if settings.trust_proxy_headers:
        forwarded_for = request.headers.get("x-forwarded-for")
        if forwarded_for:
            first_ip = forwarded_for.split(",")[0].strip()
            if first_ip:
                return first_ip
    if request.client is not None and request.client.host:
        return request.client.host
    return "unknown"


login_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.login_rate_limit_max_attempts,
    window_seconds=settings.login_rate_limit_window_seconds,
    key_prefix="rl:login",
)

report_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.report_rate_limit_per_day,
    window_seconds=86400,
    key_prefix="rl:report",
)

register_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.register_rate_limit_max_attempts,
    window_seconds=settings.register_rate_limit_window_seconds,
    key_prefix="rl:register",
)

password_reset_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.password_reset_rate_limit_max_attempts,
    window_seconds=settings.password_reset_rate_limit_window_seconds,
    key_prefix="rl:pwd_reset",
)

email_verify_resend_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.password_reset_rate_limit_max_attempts,
    window_seconds=settings.password_reset_rate_limit_window_seconds,
    key_prefix="rl:email_verify",
)

oauth_login_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.oauth_login_rate_limit_max_attempts,
    window_seconds=settings.oauth_login_rate_limit_window_seconds,
    key_prefix="rl:oauth_login",
)

file_upload_rate_limiter = RedisSlidingWindowRateLimiter(
    max_requests=settings.file_upload_rate_limit_max_attempts,
    window_seconds=settings.file_upload_rate_limit_window_seconds,
    key_prefix="rl:file_upload",
)


def _login_identifier(client_ip: str, email: str) -> str:
    return f"{client_ip}:{email.strip().lower()}"


async def enforce_login_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
    email: str,
) -> None:
    """Chặn đăng nhập nếu cặp IP + email đã vượt ngưỡng sai trong cửa sổ thời gian."""
    limit_status = await login_rate_limiter.check(redis, _login_identifier(client_ip, email))
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã đăng nhập sai quá nhiều lần. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def record_login_failure(
    redis: redis_async.Redis,
    client_ip: str,
    email: str,
) -> None:
    await login_rate_limiter.record(redis, _login_identifier(client_ip, email))


async def reset_login_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
    email: str,
) -> None:
    await login_rate_limiter.reset(redis, _login_identifier(client_ip, email))


async def enforce_report_rate_limit(
    redis: redis_async.Redis,
    user_id: uuid.UUID,
) -> None:
    """Giới hạn số lượng báo cáo mỗi người dùng trong 24 giờ."""
    limit_status = await report_rate_limiter.consume(redis, str(user_id))
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="REPORT_RATE_LIMITED",
            message="Bạn đã gửi quá số lượng báo cáo cho phép trong 24 giờ.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def enforce_register_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
) -> None:
    """Giới hạn tần suất đăng ký tài khoản theo địa chỉ IP."""
    limit_status = await register_rate_limiter.consume(redis, client_ip)
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã gửi quá nhiều yêu cầu đăng ký. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def enforce_password_reset_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
    identifier: str = "",
) -> None:
    """Giới hạn tần suất yêu cầu quên hoặc đặt lại mật khẩu."""
    key = f"{client_ip}:{identifier.strip().lower()}" if identifier else client_ip
    limit_status = await password_reset_rate_limiter.consume(redis, key)
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã gửi quá nhiều yêu cầu đặt lại mật khẩu. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def enforce_email_verification_resend_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
    email: str,
) -> None:
    """Giới hạn tần suất gửi lại email xác minh tài khoản."""
    key = _login_identifier(client_ip, email)
    limit_status = await email_verify_resend_rate_limiter.consume(redis, key)
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã yêu cầu gửi lại email xác minh quá nhiều lần. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def enforce_oauth_login_rate_limit(
    redis: redis_async.Redis,
    client_ip: str,
) -> None:
    """Giới hạn tần suất đăng nhập OAuth2 theo địa chỉ IP."""
    limit_status = await oauth_login_rate_limiter.consume(redis, client_ip)
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã gửi quá nhiều yêu cầu đăng nhập. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )


async def enforce_file_upload_rate_limit(
    redis: redis_async.Redis,
    user_id: uuid.UUID,
) -> None:
    """Giới hạn tần suất tải ảnh lên theo từng người dùng."""
    limit_status = await file_upload_rate_limiter.consume(redis, str(user_id))
    if not limit_status.allowed:
        raise AppException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            code="RATE_LIMITED",
            message="Bạn đã tải ảnh lên quá số lượng cho phép. Vui lòng thử lại sau.",
            headers={"Retry-After": str(limit_status.retry_after)},
        )

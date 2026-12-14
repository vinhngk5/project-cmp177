import logging
import time
import uuid

from starlette.datastructures import Headers, MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.logging import request_id_ctx

REQUEST_ID_HEADER = "X-Request-ID"
_SILENT_SUCCESS_PATHS: frozenset[str] = frozenset({"/api/v1/health"})

http_logger = logging.getLogger("app.http")


class RequestIDMiddleware:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        headers = Headers(scope=scope)
        request_id = (headers.get(REQUEST_ID_HEADER) or "").strip() or f"req_{uuid.uuid4().hex}"

        # Starlette's request.state đọc trực tiếp từ scope["state"]
        scope.setdefault("state", {})["request_id"] = request_id
        ctx_token = request_id_ctx.set(request_id)

        start_time = time.perf_counter()
        status_code = 500

        async def send_wrapper(message: Message) -> None:
            nonlocal status_code
            if message["type"] == "http.response.start":
                status_code = int(message["status"])
                response_headers = MutableHeaders(scope=message)
                response_headers[REQUEST_ID_HEADER] = request_id
                response_headers.setdefault("X-Content-Type-Options", "nosniff")
                response_headers.setdefault("X-Frame-Options", "DENY")
                response_headers.setdefault("Referrer-Policy", "no-referrer")
            await send(message)

        try:
            await self.app(scope, receive, send_wrapper)
        finally:
            duration_ms = (time.perf_counter() - start_time) * 1000
            method = scope.get("method", "-")
            path = scope.get("path", "-")

            # Bỏ qua log INFO từ health check khi phản hồi thành công để tránh spam file log
            if not (path in _SILENT_SUCCESS_PATHS and status_code < 400):
                if status_code >= 500:
                    log_method = http_logger.error
                elif status_code >= 400:
                    log_method = http_logger.warning
                else:
                    log_method = http_logger.info
                log_method("%s %s -> %d (%.1fms)", method, path, status_code, duration_ms)

            request_id_ctx.reset(ctx_token)

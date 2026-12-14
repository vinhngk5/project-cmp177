from __future__ import annotations

import atexit
import contextlib
import logging
import queue
import re
import sys
import time
from contextvars import ContextVar
from logging.handlers import QueueHandler, QueueListener, TimedRotatingFileHandler
from pathlib import Path

from app.core.config import settings

REDACTED_VALUE = "[REDACTED]"
REDACTED_EMAIL = "[REDACTED_EMAIL]"

# Lưu request_id theo từng tác vụ async hiện tại
request_id_ctx: ContextVar[str] = ContextVar("request_id", default="-")

# Giữ tham chiếu QueueListener đang chạy để flush và đóng sạch khi tắt ứng dụng
_log_listener: QueueListener | None = None

# Regex che thông tin nhạy cảm xuất hiện trong chuỗi log
_QUERY_SECRET_RE = re.compile(
    r"(?i)([?&](?:token|access_token|refresh_token|reset_token|password|api_key)=)([^&\s]+)"
)
_BEARER_TOKEN_RE = re.compile(r"(?i)(Bearer\s+)([A-Za-z0-9\-._~+/]+=*)")
_JSON_SECRET_RE = re.compile(
    r'(?i)("(?:password|password_hash|password_confirmation|new_password|access_token|refresh_token|reset_token|authorization)"\s*:\s*")([^"]*)(")'
)
_EMAIL_RE = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")


def redact_sensitive_text(text: str) -> str:
    """Che token trong query string, Bearer header, mật khẩu JSON và email."""
    scrubbed = _QUERY_SECRET_RE.sub(rf"\1{REDACTED_VALUE}", text)
    scrubbed = _BEARER_TOKEN_RE.sub(rf"\1{REDACTED_VALUE}", scrubbed)
    scrubbed = _JSON_SECRET_RE.sub(rf"\1{REDACTED_VALUE}\3", scrubbed)
    return _EMAIL_RE.sub(REDACTED_EMAIL, scrubbed)


class RequestContextFilter(logging.Filter):
    """Tự động bổ sung thuộc tính request_id vào LogRecord ngay trên coroutine gốc."""

    def filter(self, record: logging.LogRecord) -> bool:
        record.request_id = request_id_ctx.get()
        return True


class SensitiveDataRedactionFilter(logging.Filter):
    """Tự động che token, mật khẩu và email trước khi đưa bản ghi vào hàng đợi log."""

    def filter(self, record: logging.LogRecord) -> bool:
        message = record.getMessage()
        record.msg = redact_sensitive_text(message)
        record.args = None
        return True


class UTCFormatter(logging.Formatter):
    """Định dạng log theo mốc thời gian ISO-8601 UTC và che dữ liệu nhạy cảm kể cả trong traceback."""

    converter = staticmethod(time.gmtime)

    def __init__(self) -> None:
        super().__init__(
            fmt="%(asctime)sZ | %(levelname)-8s | %(request_id)s | %(name)s | %(message)s",
            datefmt="%Y-%m-%dT%H:%M:%S",
        )

    def format(self, record: logging.LogRecord) -> str:
        formatted = super().format(record)
        return redact_sensitive_text(formatted)


def get_log_listener() -> QueueListener | None:
    """Trả về QueueListener hiện tại để kiểm tra trạng thái khi cần."""
    return _log_listener


def shutdown_logging() -> None:
    """Xả sạch hàng đợi log, dừng QueueListener và đóng toàn bộ handler."""
    global _log_listener

    listener = _log_listener
    _log_listener = None

    if listener is not None:
        listener.stop()
        for target_handler in listener.handlers:
            with contextlib.suppress(ValueError, OSError):
                target_handler.flush()
            with contextlib.suppress(ValueError, OSError):
                target_handler.close()

    root_logger = logging.getLogger()
    for existing_handler in list(root_logger.handlers):
        root_logger.removeHandler(existing_handler)
        with contextlib.suppress(ValueError, OSError):
            existing_handler.close()


def setup_logging(
    *,
    log_level: str | None = None,
    log_dir: Path | None = None,
    log_to_file: bool | None = None,
    retention_days: int | None = None,
) -> None:
    """Khởi tạo cấu hình logging non-blocking với QueueHandler và QueueListener."""
    global _log_listener

    shutdown_logging()

    resolved_level = getattr(logging, (log_level or settings.log_level).upper(), logging.INFO)
    resolved_dir = log_dir if log_dir is not None else settings.log_dir
    resolved_to_file = settings.log_to_file if log_to_file is None else log_to_file
    resolved_retention = settings.log_retention_days if retention_days is None else retention_days

    formatter = UTCFormatter()
    target_handlers: list[logging.Handler] = []

    console_handler = logging.StreamHandler(sys.stdout)
    console_handler.setFormatter(formatter)
    target_handlers.append(console_handler)

    if resolved_to_file:
        resolved_dir.mkdir(parents=True, exist_ok=True)
        file_handler = TimedRotatingFileHandler(
            filename=resolved_dir / "app.log",
            when="midnight",
            interval=1,
            backupCount=resolved_retention,
            encoding="utf-8",
            utc=True,
        )
        file_handler.setFormatter(formatter)
        target_handlers.append(file_handler)

    log_queue: queue.SimpleQueue[logging.LogRecord] = queue.SimpleQueue()

    # Gắn filter ở QueueHandler để bắt đúng request_id từ ContextVar trước khi sang thread nền
    queue_handler = QueueHandler(log_queue)
    queue_handler.addFilter(RequestContextFilter())
    queue_handler.addFilter(SensitiveDataRedactionFilter())

    listener = QueueListener(log_queue, *target_handlers, respect_handler_level=True)
    listener.start()
    _log_listener = listener

    # Đặt root logger ở mức WARNING để tự động cắt log INFO nhiễu từ mọi thư viện bên thứ 3
    root_logger = logging.getLogger()
    root_logger.setLevel(logging.WARNING)
    root_logger.addHandler(queue_handler)

    # Chỉ mở mức log theo cấu hình (mặc định INFO) cho riêng namespace của ứng dụng
    app_logger = logging.getLogger("app")
    app_logger.setLevel(resolved_level)
    app_logger.propagate = True

    # Tắt hoàn toàn access log mặc định của Uvicorn để tránh trùng lặp với RequestIDMiddleware
    uvicorn_access_logger = logging.getLogger("uvicorn.access")
    uvicorn_access_logger.handlers.clear()
    uvicorn_access_logger.propagate = False
    uvicorn_access_logger.disabled = True

    # Bỏ handler riêng của Uvicorn để lỗi WARNING/ERROR đi qua pipeline logging chung
    for logger_name in ("uvicorn", "uvicorn.error"):
        uv_logger = logging.getLogger(logger_name)
        uv_logger.handlers.clear()
        uv_logger.propagate = True


atexit.register(shutdown_logging)

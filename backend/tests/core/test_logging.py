import logging
from concurrent.futures import ThreadPoolExecutor
from logging.handlers import QueueHandler, TimedRotatingFileHandler
from pathlib import Path

from fastapi.testclient import TestClient

from app.core.logging import (
    REDACTED_EMAIL,
    REDACTED_VALUE,
    get_log_listener,
    redact_sensitive_text,
    request_id_ctx,
    setup_logging,
    shutdown_logging,
)
from app.core.middleware import REQUEST_ID_HEADER
from app.main import app


def test_redact_sensitive_text_scrubs_token_bearer_password_and_email() -> None:
    raw_log = (
        "WS /api/v1/ws/chat?token=eyJhbGciOiJIUzI1NiJ9.secret.sig "
        "Authorization: Bearer abc.def.ghi "
        '{"password": "MySecret123"} user=real@hcmut.edu.vn'
    )
    scrubbed = redact_sensitive_text(raw_log)

    assert "eyJhbGciOiJIUzI1NiJ9" not in scrubbed
    assert "abc.def.ghi" not in scrubbed
    assert "MySecret123" not in scrubbed
    assert "real@hcmut.edu.vn" not in scrubbed
    assert f"?token={REDACTED_VALUE}" in scrubbed
    assert f"Bearer {REDACTED_VALUE}" in scrubbed
    assert f'"password": "{REDACTED_VALUE}"' in scrubbed
    assert REDACTED_EMAIL in scrubbed


def test_setup_logging_uses_queue_listener_and_flushes_on_shutdown(
    tmp_path: Path,
) -> None:
    setup_logging(log_level="INFO", log_dir=tmp_path, log_to_file=True, retention_days=30)
    try:
        root_handlers = logging.getLogger().handlers
        assert len(root_handlers) == 1
        assert isinstance(root_handlers[0], QueueHandler)

        listener = get_log_listener()
        assert listener is not None
        file_handlers = [h for h in listener.handlers if isinstance(h, TimedRotatingFileHandler)]
        assert len(file_handlers) == 1
        assert file_handlers[0].backupCount == 30

        # Tắt access log trùng của Uvicorn, root ở WARNING và chỉ mở INFO cho namespace app
        assert logging.getLogger("uvicorn.access").disabled is True
        assert logging.getLogger().level == logging.WARNING
        assert logging.getLogger("app").level == logging.INFO

        token = request_id_ctx.set("req_log_test_01")
        try:
            test_logger = logging.getLogger("app.test.logging")
            test_logger.info(
                "Kết nối WS /api/v1/ws/chat?token=secret_jwt_123 của real.user@hcmus.edu.vn"
            )
        finally:
            request_id_ctx.reset(token)

        # Dừng QueueListener để đảm bảo xả sạch toàn bộ bản ghi trong hàng đợi xuống đĩa
        shutdown_logging()
        assert get_log_listener() is None

        log_file = tmp_path / "app.log"
        assert log_file.exists()
        content = log_file.read_text(encoding="utf-8")
        assert "req_log_test_01" in content
        assert "secret_jwt_123" not in content
        assert "real.user@hcmus.edu.vn" not in content
        assert f"?token={REDACTED_VALUE}" in content
        assert REDACTED_EMAIL in content
    finally:
        # Khôi phục logging không ghi file cho các test sau
        setup_logging(log_level="INFO", log_to_file=False)


def test_middleware_and_lifespan_preserve_request_ids_without_duplicates(
    tmp_path: Path,
) -> None:
    setup_logging(log_level="INFO", log_dir=tmp_path, log_to_file=True, retention_days=30)
    try:
        with TestClient(app) as client:
            # Health check 200 không được ghi spam vào file log
            res_ok = client.get("/api/v1/health", headers={REQUEST_ID_HEADER: "req_health_ok"})
            assert res_ok.status_code == 200

            # Gửi đồng thời nhiều request với X-Request-ID khác nhau để kiểm tra tính an toàn đa luồng
            request_ids = [f"req_concurrent_{i}" for i in range(8)]

            def call_not_found(req_id: str) -> int:
                res = client.get(
                    f"/api/v1/not-found-{req_id}",
                    headers={REQUEST_ID_HEADER: req_id},
                )
                return res.status_code

            with ThreadPoolExecutor(max_workers=4) as executor:
                statuses = list(executor.map(call_not_found, request_ids))

            assert statuses == [404] * len(request_ids)

        # Khi thoát context manager, lifespan đã gọi shutdown_logging() và xả sạch hàng đợi
        assert get_log_listener() is None

        content = (tmp_path / "app.log").read_text(encoding="utf-8")
        assert "/api/v1/health" not in content
        assert "req_health_ok" not in content

        for req_id in request_ids:
            matching_lines = [
                line
                for line in content.splitlines()
                if f"| WARNING  | {req_id} | app.http | GET /api/v1/not-found-{req_id} -> 404"
                in line
            ]
            assert len(matching_lines) == 1
    finally:
        setup_logging(log_level="INFO", log_to_file=False)

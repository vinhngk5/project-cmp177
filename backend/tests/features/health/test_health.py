from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import BaseModel, Field

from app.core.middleware import REQUEST_ID_HEADER, RequestIDMiddleware
from app.main import app
from app.shared.exceptions import AppException, register_exception_handlers


def test_health_check_generates_request_id() -> None:
    client = TestClient(app)

    response = client.get("/api/v1/health")

    assert response.status_code == 200
    request_id = response.headers.get(REQUEST_ID_HEADER)
    assert request_id is not None
    assert request_id.startswith("req_")
    assert response.json() == {
        "data": {
            "status": "ok",
            "service": "marketplace-api",
            "api_version": "v1",
        },
        "meta": {"request_id": request_id},
    }


def test_health_check_echoes_client_request_id() -> None:
    client = TestClient(app)

    response = client.get("/api/v1/health", headers={REQUEST_ID_HEADER: "req_custom_123"})

    assert response.status_code == 200
    assert response.headers.get(REQUEST_ID_HEADER) == "req_custom_123"
    assert response.json()["meta"]["request_id"] == "req_custom_123"


def test_not_found_returns_standard_error_envelope() -> None:
    client = TestClient(app)

    response = client.get("/api/v1/does-not-exist", headers={REQUEST_ID_HEADER: "req_404"})

    assert response.status_code == 404
    assert response.headers.get(REQUEST_ID_HEADER) == "req_404"
    body = response.json()
    assert body["error"]["code"] == "NOT_FOUND"
    assert body["meta"]["request_id"] == "req_404"


def test_exception_handlers_format_app_validation_and_unhandled_errors() -> None:
    test_app = FastAPI()
    test_app.add_middleware(RequestIDMiddleware)
    register_exception_handlers(test_app)

    class ItemPayload(BaseModel):
        price_vnd: int = Field(ge=0)

    @test_app.post("/validate")
    async def validate_endpoint(payload: ItemPayload) -> dict[str, int]:
        return {"price_vnd": payload.price_vnd}

    @test_app.get("/app-error")
    async def app_error_endpoint() -> None:
        raise AppException(
            status_code=403,
            code="ACCOUNT_BANNED",
            message="Tài khoản đã bị khóa.",
            details=[{"field": "account", "issue": "banned"}],
        )

    @test_app.get("/boom")
    async def boom_endpoint() -> None:
        raise RuntimeError("sensitive_db_password_leak")

    client = TestClient(test_app, raise_server_exceptions=False)

    # Lỗi validation 422
    res_422 = client.post(
        "/validate",
        json={"price_vnd": -10},
        headers={REQUEST_ID_HEADER: "req_422"},
    )
    assert res_422.status_code == 422
    assert res_422.headers.get(REQUEST_ID_HEADER) == "req_422"
    body_422 = res_422.json()
    assert body_422["error"]["code"] == "VALIDATION_ERROR"
    assert body_422["error"]["details"][0]["field"] == "price_vnd"
    assert body_422["meta"]["request_id"] == "req_422"

    # Lỗi nghiệp vụ AppException 403
    res_403 = client.get("/app-error", headers={REQUEST_ID_HEADER: "req_403"})
    assert res_403.status_code == 403
    assert res_403.headers.get(REQUEST_ID_HEADER) == "req_403"
    assert res_403.json() == {
        "error": {
            "code": "ACCOUNT_BANNED",
            "message": "Tài khoản đã bị khóa.",
            "details": [{"field": "account", "issue": "banned"}],
        },
        "meta": {"request_id": "req_403"},
    }

    # Lỗi hệ thống 500 (không được lộ thông tin nội bộ)
    res_500 = client.get("/boom", headers={REQUEST_ID_HEADER: "req_500"})
    assert res_500.status_code == 500
    assert res_500.headers.get(REQUEST_ID_HEADER) == "req_500"
    body_500 = res_500.json()
    assert body_500["error"]["code"] == "INTERNAL_SERVER_ERROR"
    assert "sensitive_db_password_leak" not in res_500.text
    assert body_500["meta"]["request_id"] == "req_500"

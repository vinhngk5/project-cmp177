from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.request
from typing import Any


def _request(url: str, timeout: float = 10.0) -> tuple[int, dict[str, str], str]:
    req = urllib.request.Request(url, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            headers = {k.lower(): v for k, v in resp.headers.items()}
            return resp.status, headers, resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as exc:
        headers = {k.lower(): v for k, v in exc.headers.items()}
        body = exc.read().decode("utf-8", errors="replace")
        return exc.code, headers, body


def _parse_json(raw: str, label: str) -> dict[str, Any]:
    parsed = json.loads(raw)
    if not isinstance(parsed, dict):
        msg = f"{label}: phản hồi không phải đối tượng JSON hợp lệ."
        raise AssertionError(msg)
    return parsed


def run_smoke_test(base_url: str, *, expect_production: bool = False) -> None:
    root = base_url.rstrip("/")

    # 1. Kiểm tra endpoint health
    status_code, headers, body = _request(f"{root}/api/v1/health")
    assert status_code == 200, f"/api/v1/health trả mã {status_code}"
    assert "x-request-id" in headers, "Thiếu header X-Request-ID"
    health_json = _parse_json(body, "/api/v1/health")
    assert health_json.get("data", {}).get("status") == "ok", "Trạng thái health không phải ok"
    print("[OK] GET /api/v1/health")

    # 2. Kiểm tra danh mục đã được seed
    status_code, _, body = _request(f"{root}/api/v1/categories")
    assert status_code == 200, f"/api/v1/categories trả mã {status_code}"
    categories = _parse_json(body, "/api/v1/categories").get("data", [])
    assert isinstance(categories, list) and len(categories) >= 8, (
        f"Thiếu danh mục khởi tạo (hiện có {len(categories) if isinstance(categories, list) else 0})"
    )
    print(f"[OK] GET /api/v1/categories ({len(categories)} danh mục)")

    # 3. Kiểm tra danh sách sản phẩm công khai
    status_code, _, body = _request(f"{root}/api/v1/products?page=1&page_size=5")
    assert status_code == 200, f"/api/v1/products trả mã {status_code}"
    products_json = _parse_json(body, "/api/v1/products")
    meta = products_json.get("meta", {})
    assert "page" in meta and "total_items" in meta, "Thiếu thông tin phân trang"
    print("[OK] GET /api/v1/products")

    # 4. Kiểm tra ẩn tài liệu Swagger/OpenAPI khi chạy production
    if expect_production:
        for path in ("/docs", "/redoc", "/openapi.json"):
            status_code, _, _ = _request(f"{root}{path}")
            assert status_code == 404, f"Ở production {path} phải trả 404 nhưng nhận {status_code}"
        print("[OK] Đã ẩn /docs, /redoc và /openapi.json ở chế độ production")

    print("Hoàn tất smoke test thành công!")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Kiểm tra nhanh trạng thái hoạt động của Backend sau khi triển khai."
    )
    parser.add_argument(
        "--base-url",
        default="http://127.0.0.1:8000",
        help="Địa chỉ gốc của Backend API (mặc định: http://127.0.0.1:8000)",
    )
    parser.add_argument(
        "--expect-production",
        action="store_true",
        help="Xác minh thêm việc ẩn Swagger/ReDoc/OpenAPI ở môi trường production.",
    )
    args = parser.parse_args()
    try:
        run_smoke_test(args.base_url, expect_production=bool(args.expect_production))
    except Exception as exc:
        print(f"[FAIL] Smoke test thất bại: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

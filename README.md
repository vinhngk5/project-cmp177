# Campus Exchange

Nền tảng sàn giao dịch đồ cũ C2C dành cho sinh viên đại học (*Chợ Đồ Cũ Sinh Viên*), gồm ứng dụng đa nền tảng **Flutter** (Android & Web) kết hợp máy chủ **FastAPI**, **PostgreSQL 17** và **Redis 7** hoàn toàn tự chủ.

## Tính năng chính

- **Xác thực & Phiên bảo mật:** Đăng ký/đăng nhập bằng Email & mật khẩu (`Argon2id`), Google OAuth2, xác minh email & đặt lại mật khẩu qua Gmail SMTP, Dual-Token (`JWT` 15 phút + `Refresh Token` xoay vòng 30 ngày) kèm khóa `Single-Flight Refresh` phía client và `Sliding Window Rate Limiter` trên Redis.
- **Khám phá & Đăng tin C2C:** Duyệt sản phẩm theo 8 danh mục sinh viên, tìm kiếm từ khóa, lọc khoảng giá (`0–100.000.000 VND`) và tình trạng, hỗ trợ tin **Cho tặng (`0 VND`)**, quy trình đăng/sửa tin 3 bước với upload tối đa 5 ảnh đa nền tảng (kiểm định magic bytes bằng `Pillow`), quản lý tin (`Đang bán`, `Đã ẩn`, `Đã bán`, `Soft Delete`) và danh sách `Wishlist`.
- **Nhắn tin thời gian thực & Xác nhận giao dịch hai bên:** Phòng chat gắn ngữ cảnh sản phẩm chạy trên `WebSocket` đồng bộ đa worker qua `Redis Pub/Sub`, có `Outbox` chống mất tin, `Exponential Backoff Reconnect`, `Cursor Pagination` và `Read Receipts`. Cơ chế **Purchase Confirmation** hai bên dùng khóa hàng `SELECT ... FOR UPDATE` + `Partial Unique Index` để mở khóa đúng 1 lượt đánh giá uy tín `1–5 sao`.
- **An toàn cộng đồng & Privacy by Design:** Mọi API công khai, metadata chia sẻ và `JSONB Snapshot` báo cáo đều áp dụng `Allowlist DTO` không lộ thông tin cá nhân (email, số điện thoại, địa chỉ nhà); nhật ký máy chủ tự động che PII; hàng đợi kiểm duyệt Admin (`FIFO`) ghi dấu vết bất biến vào `admin_audit_logs`.

## Ngăn xếp công nghệ

| Tầng | Công nghệ chính |
|---|---|
| **Mobile & Web Client** | Flutter, Dart 3.14+, Material 3, Provider, GoRouter, Dio, WebSocket |
| **Backend API** | Python 3.14+, FastAPI, Uvicorn (Multi-Worker), Pydantic v2, SQLAlchemy Async, Alembic |
| **Database & Cache** | PostgreSQL 17 (15 bảng chuẩn hóa, JSONB, Partial Unique Index), Redis 7 (ZSET Rate Limit, Pub/Sub) |
| **DevOps & QA** | Docker Compose (Dev & Prod), Nginx Reverse Proxy, `uv`, `ruff`, `mypy --strict`, `pytest`, `flutter test` |

## Cấu trúc dự án

```text
campus-exchange/
├── backend/                  # FastAPI Backend (11 vertical slices, 50 API endpoints)
│   ├── app/                  # Core, 15 ORM models, shared dependencies & feature slices
│   ├── alembic/              # 3 database migrations
│   ├── scripts/              # seed.py, smoke_test.py, cleanup_orphan_files.py
│   ├── tests/                # 18 tệp kiểm thử tự động (53 tests, 93% coverage)
│   ├── compose.yaml          # Docker Compose môi trường Development
│   └── compose.prod.yaml     # Docker Compose môi trường Production
├── frontend/                 # Ứng dụng Flutter (22 screens, 2 bottom sheets, 10 UI kit)
│   ├── lib/                  # Core (network, router, theme, widgets) & 10 feature modules
│   ├── test/                 # 12 tệp kiểm thử đơn vị & widget (155 tests)
│   ├── Dockerfile            # Đóng gói Flutter Web chạy sau Nginx
│   └── nginx.conf            # Cấu hình Reverse Proxy SPA + /api/v1 + WebSocket
└── docs/                     # Đặc tả kỹ thuật, hợp đồng API và hướng dẫn triển khai
```

## Khởi chạy nhanh

### 1. Chạy Backend bằng Docker Compose (Khuyến nghị)

```bash
docker compose -f backend/compose.yaml up -d --build
```

- API chạy tại `http://localhost:8000` (Swagger UI tại `http://localhost:8000/docs`).
- Container `migrate` tự động chạy `alembic upgrade head` và seed 8 danh mục kèm dữ liệu mẫu cho môi trường phát triển.

Xem thêm hướng dẫn chạy local bằng `uv` tại [backend/README.md](backend/README.md).

### 2. Chạy ứng dụng Flutter

```bash
cd frontend
flutter pub get

# Chạy trên Android Emulator (API mặc định http://10.0.2.2:8000)
flutter run

# Hoặc chạy trên Web / chỉ định API URL tùy chỉnh
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000
```

Xem thêm hướng dẫn build APK và Flutter Web tại [frontend/README.md](frontend/README.md).

## Kiểm thử & Phân tích tĩnh

```bash
# Backend (53 tests, ~93% statement coverage, strict typing)
cd backend
uv run ruff check .
uv run mypy
uv run pytest

# Frontend (155 unit & widget tests)
cd frontend
flutter analyze
flutter test
```

## Triển khai Production

```bash
docker compose -f backend/compose.prod.yaml --env-file backend/.env up -d --build
cd backend && uv run python -m scripts.smoke_test --base-url http://127.0.0.1:8000 --expect-production
```

Chi tiết cấu hình biến môi trường, tạo tài khoản Admin, Reverse Proxy HTTPS/WSS và phát hành Android Release APK xem tại [docs/RELEASE_GUIDE.md](docs/RELEASE_GUIDE.md).

## Nhóm thực hiện

**Nhóm 9 — Khoa học Dữ liệu (HUTECH):**
- Nguyễn Đức Vinh (`2386400052`)
- Nguyễn Khắc Bảo Minh (`2280601946`)
- Nguyễn Thị Sương Anh (`2386400768`)
- Nguyễn Thị Kiều Anh (`2386400003`)

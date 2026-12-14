# 📊 Bảng Theo Dõi Tiến Độ — TV1 (Backend & Tích Hợp)

> **Quy ước trạng thái:**
> - `[x]` Hoàn thành
> - `[~]` Đang thực hiện / xong một phần
> - `[ ]` Chưa làm
>
> **Tài liệu đối chiếu:** `docs/TASKS.md` · `docs/SRS.md` · `docs/API.md`

---

## 1. Tổng quan theo lộ trình 16 Branch

| Thứ tự | Branch | Trạng thái | Mục tiêu | API / Mục liên quan | Ghi chú phụ thuộc |
|---:|---|:---:|---|---|---|
| 1 | `feat/backend-setup` | `[x]` | Có Backend chạy được | `SRS 3.2`, `GET /api/v1/health` | Đã xong FastAPI + DB + CORS + gom router `app/api/v1` + `/api/v1/health` + `pytest` |
| 2 | `feat/database-schema` | `[x]` | Hoàn thành ERD và migration | `SRS 10`, `SRS 15.1` | Đã xong 14 ORM models, Alembic async, `0001_initial_schema.py`, `scripts/seed.py` và chạy xác minh thành công trên PostgreSQL 17 Docker |
| 3 | `feat/api-contract` | `[x]` | Chốt API cho toàn nhóm | `API.md`, `SRS 8`, `SRS 14.4–14.6` | Đã chốt `SRS.md`/`API.md`, mở rộng `Settings`, xong Envelope + `X-Request-ID` + Exception Handlers (`app/shared/`) |
| 4 | `feat/backend-auth` | `[x]` | Hoàn thành xác thực | `API-AUTH-01..07` | Đã xong `core/security.py`, `shared/dependencies.py`, `shared/email.py`, slice `features/auth/` và 19 `pytest` |
| 5 | `feat/backend-security` | `[x]` | Hoàn thành phân quyền | `SRS 11`, `OQ-13` | Đã xong auth dependencies, `permissions.py`, Redis Rate Limit (`rate_limit.py`), Argon2 async, Docker multi-worker và 24 `pytest` |
| 6 | `feat/profile-api` | `[x]` | Hoàn thành User/Profile API | `API-PROFILE-01..03` | Đã xong `shared/urls.py`, slice `features/profile/` (Privacy DTO allowlist, review/confirmation stats), 29 `pytest` & E2E Docker |
| 7 | `feat/product-read-api` | `[x]` | Hoàn thành API đọc sản phẩm | `API-BROWSE-01..04` | Đã xong `shared/pagination.py`, `features/products/` (read), seed mẫu & `pytest` |
| 8 | `feat/product-write-api` | `[x]` | Phối hợp TV3 upload và quản lý tin | `API-FILE-01..03`, `API-PRODUCT-01..07` | Đã xong `shared/storage.py`, `features/files/` (Pillow), 7 API Product Write & `pytest` |
| 9 | `feat/wishlist-api` | `[x]` | Phối hợp TV2 | `API-WISH-01..03` | Đã xong `features/wishlist/` (idempotent `PUT`/`DELETE`, chặn tự lưu `409`) & `pytest` |
| 10 | `feat/chat-api` | `[x]` | Phối hợp TV4 | `API-CHAT-01..05` | Đã xong migration `0002`, 4 REST Chat + WebSocket Redis Pub/Sub & `pytest` |
| 11 | `feat/purchase-confirmation-api` | `[x]` | Xác nhận giao dịch & đánh giá | `API-TXN-01..03`, `API-REVIEW-01..02` | Đã xong `features/transactions/` (transaction + `with_for_update` `409`, reviews) & `pytest` |
| 12 | `feat/share-api` | `[x]` | Phối hợp TV3 | `API-SHARE-01` | Đã xong `features/share/` (`canonical_url` từ `PUBLIC_APP_BASE_URL`, không PII) & `pytest` |
| 13 | `feat/report-api` | `[x]` | Phối hợp TV4 | `API-REPORT-01..03` | Đã xong `features/reports/` (snapshot công khai, chống trùng `PENDING`, rate limit 10/24h) & `pytest` |
| 14 | `feat/admin-api` | `[x]` | Hoàn thiện Backend Admin | `API-ADMIN-01..05` | Đã xong `features/admin/` (`require_admin`, `AdminAuditLog`, concurrency `409`, restore) & `pytest` |
| 15 | `feat/backend-integration` | `[x]` | Kiểm thử tổng thể | `SRS 15.7`, `Privacy` | Đã xong Production hardening, email domain guard, E2E + Privacy Audit (`46 pytest`, 93% coverage) |
| 16 | `feat/android-release` | `[~]` | Chuẩn bị phát hành | `TASKS.md [Build]` | Đã xong Docker Dev/Prod, `.env` Production, `smoke_test.py` & `RELEASE_GUIDE.md`; chờ merge Flutter từ TV2 để build APK & GitHub Releases |

---

## 2. Checklist chi tiết từng Branch

### 1. `feat/backend-setup`
- [x] Khởi tạo project với `uv`, FastAPI, SQLAlchemy (asyncio), `asyncpg`, `pydantic` (`backend/pyproject.toml`)
- [x] Cấu hình linting/typing/test (`ruff`, `mypy --strict`, `pytest`) và `Dockerfile`
- [x] Tạo `Settings` & `.env.example` cho DB Write/Read URL và Connection Pool (`app/core/config.py`)
- [x] Tạo `DatabaseManager` tách Read/Write session (`app/core/database.py`)
- [x] Khởi tạo FastAPI lifespan (`app/main.py`)
- [x] Tách router tổng `app/api/v1/router.py` (prefix `/api/v1`) và bổ sung slice `app/features/health/router.py` (`GET /api/v1/health`, không lộ credential/connection string)

### 2. `feat/database-schema`
- [x] Tạo các Mixin dùng chung trong `app/core/database.py` (`UUIDPrimaryKeyMixin`, `CreatedAtMixin`, `TimestampMixin`)
- [x] Tạo 12 model thực thể theo mục 10 SRS trong `app/models/` (`User`, `Category`, `Product`, `ProductImage`, `Conversation`, `Message`, `Wishlist`, `PurchaseConfirmation`, `Review`, `Report`, `AdminAuditLog`, `StoredFile`)
- [x] Bổ sung model `RefreshSession` và `PasswordResetToken` theo quyết định `OQ-04` (tổng 14 bảng, kế thừa `Base` trước mixin)
- [x] Kiểm tra `ruff`, `mypy` và `configure_mappers()` nhận diện đủ 14 bảng
- [x] Cài đặt & cấu hình Alembic (async) gắn với `Base.metadata` (`backend/alembic/env.py`)
- [x] Tạo migration khởi tạo 14 bảng (`alembic/versions/0001_initial_schema.py`) và kiểm tra SQL PostgreSQL
- [x] Tạo script seed 8 danh mục ban đầu (`SRS 15.1`) và tài khoản `ADMIN` mẫu cho dev/test (`backend/scripts/seed.py`)
- [x] Chạy `alembic upgrade head` và `python -m scripts.seed` trên PostgreSQL local

### 3. `feat/api-contract`
- [x] Hoàn thiện tài liệu `docs/API.md` v1.0 mô tả đầy đủ endpoint, payload và error catalog
- [x] Chốt các Open Questions (`OQ-01, 07, 08, 09, 10, 11, 15`), `API-PRODUCT-06` (`200`), WebSocket handshake (`OQ-06`) trong `SRS.md` và `API.md`
- [x] Bổ sung cấu hình `Settings` cho JWT, local storage path (`OQ-05`), Gmail SMTP (`OQ-14`), rate limit (`OQ-13`), CORS
- [x] Cài đặt Response Envelope chuẩn (`data`/`error`/`meta`), middleware `X-Request-ID`, Global Exception Handlers (`app/shared/`) và `pytest` kiểm thử

### 4. `feat/backend-auth`
- [x] Cài đặt password hashing (Argon2/bcrypt) và JWT Access Token (TTL 15 phút) + Opaque Refresh Token (TTL 30 ngày, lưu hash)
- [x] `POST /api/v1/auth/register` (`API-AUTH-01`, validate `display_name`, email lowercase, password)
- [x] `POST /api/v1/auth/login` (`API-AUTH-02`, chặn `BANNED` -> `403 ACCOUNT_BANNED`, lưu refresh session)
- [x] `POST /api/v1/auth/refresh` (`API-AUTH-03`, xoay vòng refresh token)
- [x] `POST /api/v1/auth/logout` (`API-AUTH-04`, thu hồi session hiện tại -> `204`)
- [x] `GET /api/v1/auth/me` (`API-AUTH-05`)
- [x] `POST /api/v1/auth/password/forgot` & `POST /api/v1/auth/password/reset` (`API-AUTH-06..07` qua Gmail SMTP, reset thu hồi toàn bộ session)
- [x] Viết `pytest` cho toàn bộ Auth flow

### 5. `feat/backend-security`
- [x] Viết dependencies phân quyền server-side (`get_current_user`, `get_current_active_user`, `get_optional_user`, `require_admin`)
- [x] Xây dựng helper kiểm tra owner resource và participant hội thoại
- [x] Áp dụng rate limit cho Login (5 lần sai/15 phút theo IP+email) và chuẩn bị rate limit cho Report (`OQ-13`)
- [x] Viết `pytest` cho ma trận phân quyền (`401` thiếu/hết hạn token, `403` không đủ quyền/`BANNED`)

### 6. `feat/profile-api`
- [x] `GET /api/v1/users/me` (`API-PROFILE-01`)
- [x] `PATCH /api/v1/users/me` (`API-PROFILE-02`, validate `display_name`, `school`, `bio`, `default_area`, `avatar_file_id`)
- [x] `GET /api/v1/users/{user_id}` (`API-PROFILE-03`, public DTO allowlist + thống kê review, tuyệt đối không lộ `email`, `password_hash`, `ban_reason`)
- [x] Viết `pytest` kiểm tra Privacy DTO và cập nhật hồ sơ

### 7. `feat/product-read-api`
- [x] `GET /api/v1/categories` (`API-BROWSE-01`, trả danh mục `is_active=True` theo `sort_order`)
- [x] `GET /api/v1/products` (`API-BROWSE-02`, tìm kiếm `q`, lọc `category_id`/`condition`/`min_price`/`max_price`, sort, phân trang `page`/`page_size` tối đa 50)
- [x] `GET /api/v1/products/{product_id}` (`API-BROWSE-03`, ẩn tin `HIDDEN`/`BLOCKED`/`DELETED` với người không phải owner/admin)
- [x] `GET /api/v1/users/{user_id}/products` (`API-BROWSE-04`)
- [x] Seed dữ liệu sản phẩm mẫu để TV2 test tích hợp Home & Detail
- [x] Viết `pytest` cho tìm kiếm, lọc, phân trang và visibility theo trạng thái

### 8. `feat/product-write-api` *(Phối hợp TV3)*
- [x] Xây dựng Storage Adapter lưu ảnh đĩa cục bộ (`OQ-05`)
- [x] `POST /api/v1/files/images` (`API-FILE-01`, validate JPG/PNG/WebP, ≤ 5 MB ảnh tin / ≤ 2 MB & 1024×1024 avatar)
- [x] `DELETE /api/v1/files/{file_id}` (`API-FILE-02`, kiểm tra owner & chưa gắn Product)
- [x] `GET /api/v1/files/{file_id}/content` (`API-FILE-03`, stream qua FastAPI kèm `Content-Type`/`Cache-Control`)
- [x] Phối hợp TV3 triển khai & review quyền owner cho `API-PRODUCT-01..07` (tạo, sửa, ẩn, hiện, mark-sold, soft delete, tin của tôi)
- [x] Viết `pytest` cho upload validation (`413`/`422`) và quyền owner (`403`)

### 9. `feat/wishlist-api` *(Phối hợp TV2)*
- [x] `GET /api/v1/me/wishlist` (`API-WISH-01`, phân trang)
- [x] `PUT /api/v1/me/wishlist/{product_id}` (`API-WISH-02`, idempotent, trả `409 WISHLIST_SELF_PRODUCT` nếu là tin của mình)
- [x] `DELETE /api/v1/me/wishlist/{product_id}` (`API-WISH-03`)
- [x] Viết `pytest` cho Wishlist

### 10. `feat/chat-api` *(Phối hợp TV4)*
- [x] `GET /api/v1/conversations` (`API-CHAT-01`)
- [x] `POST /api/v1/conversations` (`API-CHAT-02`, find-or-create theo `(product_id, buyer_id)`, chặn owner tự chat, chỉ tạo khi `AVAILABLE`)
- [x] `GET /api/v1/conversations/{id}/messages` (`API-CHAT-03`, cursor pagination, kiểm tra participant)
- [x] `POST /api/v1/conversations/{id}/read` (`API-CHAT-04`)
- [x] `WS /api/v1/ws/chat` (`API-CHAT-05`, xác thực JWT khi handshake, ping/pong 30s, close `4401`/`4403`, `message.send`/`ack`/`new`, chống trùng bằng `client_message_id`, chặn gửi khi participant `BANNED`)
- [x] Viết `pytest` cho REST Chat, participant auth và WebSocket

### 11. `feat/purchase-confirmation-api` *(Phối hợp TV3 & TV4)*
- [x] `POST /api/v1/products/{product_id}/purchase-confirmations` (`API-TXN-01`, Buyer yêu cầu xác nhận)
- [x] `POST /api/v1/purchase-confirmations/{id}/decision` (`API-TXN-02`, Seller `CONFIRM`/`REJECT` trong transaction DB, cập nhật Product -> `SOLD` khi `COMPLETED`)
- [x] `GET /api/v1/me/pending-reviews` (`API-TXN-03`)
- [x] `POST /api/v1/purchase-confirmations/{id}/review` (`API-REVIEW-01`, 1–5 sao, chống trùng theo `confirmation_id`)
- [x] `GET /api/v1/users/{user_id}/reviews` (`API-REVIEW-02`)
- [x] Viết `pytest` cho concurrency (`409`) và điều kiện tạo review

### 12. `feat/share-api` *(Phối hợp TV3)*
- [x] `GET /api/v1/products/{product_id}/share-metadata` (`API-SHARE-01`, xử lý `AVAILABLE`/`SOLD`/ẩn/xóa, chỉ trả canonical URL không PII)
- [x] Viết `pytest` cho Share metadata

### 13. `feat/report-api` *(Phối hợp TV4)*
- [x] `POST /api/v1/reports/products` (`API-REPORT-01`, chặn tự report tin của mình, lưu `snapshot_json` công khai, chống trùng `PENDING` -> `409`, rate limit 10/24h -> `429`)
- [x] `GET /api/v1/me/reports` & `GET /api/v1/me/reports/{report_id}` (`API-REPORT-02..03`, chỉ xem report của chính mình)
- [x] Viết `pytest` cho Report & rate limit

### 14. `feat/admin-api` *(Phối hợp TV4)*
- [x] `GET /api/v1/admin/reports` & `GET /api/v1/admin/reports/{report_id}` (`API-ADMIN-01..02`, chỉ `ADMIN`)
- [x] `POST /api/v1/admin/reports/{report_id}/resolve` (`API-ADMIN-03`, xử lý `REJECT_REPORT`/`REMOVE_PRODUCT`/`REMOVE_PRODUCT_AND_BAN_OWNER` + ghi `AdminAuditLogs` trong 1 transaction, chống 2 Admin xử lý trùng -> `409`)
- [x] `POST /api/v1/admin/users/{user_id}/ban` (`API-ADMIN-04`, chặn tự ban `409`, ghi audit log)
- [x] `POST /api/v1/admin/products/{product_id}/restore` (`API-ADMIN-05`, ghi audit log)
- [x] Viết `pytest` cho Admin authorization, concurrency và audit log

### 15. `feat/backend-integration`
- [x] Gia cố cấu hình Production (`Settings` validation, tự ẩn Swagger/OpenAPI khi `APP_ENV=production`, siết CORS, tùy chọn `ALLOWED_EMAIL_DOMAINS`)
- [x] Rà soát Privacy checklist tự động (`tests/integration/test_e2e_and_privacy.py`: không lộ địa chỉ nhà/SĐT/email/chat ở toàn bộ API public, share metadata, report snapshot & logs)
- [x] Chạy đầy đủ `uv run ruff check .`, `uv run ruff format --check .`, `uv run mypy`, `uv run pytest` đạt xanh toàn bộ (`46 passed`)

### 16. `feat/android-release`
- [x] Chuẩn bị môi trường Backend Production ổn định (`Dockerfile.dev` tách riêng với `Dockerfile` prod, `compose.prod.yaml`, cấu hình `backend/.env` Production, `scripts/smoke_test.py`, `docs/RELEASE_GUIDE.md`)
- [ ] Phối hợp TV2 chạy `flutter build apk --release` và smoke test các luồng chính trên thiết bị thật *(chờ merge mã nguồn Flutter)*
- [ ] Đóng gói & đăng bản phát hành lên GitHub Releases *(chờ bản build APK từ TV2)*

---

## 3. Ghi chú bảo mật trước khi triển khai Production
- [x] **Tùy chọn giới hạn domain email khi đăng ký:** Đã hỗ trợ `ALLOWED_EMAIL_DOMAINS` trong `.env`.
- [x] **Xác minh email thật qua SMTP & Google OAuth2:** Đã triển khai `API-AUTH-08..10` (`email_verification_tokens`, `REQUIRE_EMAIL_VERIFICATION`, `POST /auth/oauth/google`).
- [x] **Gia cố bảo mật mở rộng:** Đã bổ sung Redis rate limit cho toàn bộ Auth/Upload, WebSocket `Authorization: Bearer` header, Security Headers (`nosniff`, `DENY`, `no-referrer`), và script `scripts/cleanup_orphan_files.py`.

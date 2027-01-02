# Hướng Dẫn Triển Khai Production & Phát Hành Bản Build

## 1. Phân tách môi trường Docker (Dev vs Production)

| Thành phần | Môi trường Dev | Môi trường Production |
|---|---|---|
| Dockerfile | `backend/Dockerfile.dev` (cài đủ dev tools, `--reload`) | `backend/Dockerfile` (`--no-dev`, non-root `appuser`, tối ưu kích thước) |
| Compose file | `backend/compose.yaml` (mount source hot-reload, mở port DB/Redis local) | `backend/compose.prod.yaml` (chỉ mở `127.0.0.1:8000`, ẩn hoàn toàn port DB/Redis) |
| Swagger UI | Bật (`/docs`, `/redoc`, `/openapi.json`) | Tự động ẩn (`404`) khi `APP_ENV=production` |
| Logging | `stdout` (1 worker) | `stdout` + Docker `json-file` rotation (`20m` x 5 files), multi-worker (`WEB_CONCURRENCY>=2`) |

### Chạy môi trường Dev
```bash
docker compose -f backend/compose.yaml up -d --build
```

---

## 2. Triển khai Backend Production

### Bước 1: Kiểm tra và hoàn thiện `backend/.env`
File `backend/.env` đã được `.gitignore` loại trừ khỏi Git. Trước khi đưa lên máy chủ thật, cập nhật các trường sau:
- `CORS_ORIGINS`: danh sách domain thật được phép gọi API, ví dụ `["https://cho-sinh-vien.vn"]` (tuyệt đối không dùng `["*"]`).
- `PUBLIC_APP_BASE_URL`: tên miền HTTPS công khai dùng để tạo link chia sẻ sản phẩm, ví dụ `https://cho-sinh-vien.vn`.
- `ALLOWED_EMAIL_DOMAINS`: để `[]` nếu cho phép mọi email, hoặc điền danh sách domain trường như `["edu.vn"]` để giới hạn đăng ký.
- `REQUIRE_EMAIL_VERIFICATION`: đặt `true` trên Production khi đã cấu hình SMTP để bắt buộc người dùng xác minh email trước khi đăng nhập.
- `GOOGLE_OAUTH_CLIENT_IDS`: điền danh sách OAuth2 Client ID (Web/Android/iOS) từ Google Cloud Console để kích hoạt `POST /api/v1/auth/oauth/google` cho Flutter `google_sign_in`.
- `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM_EMAIL`: điền tài khoản Gmail và App Password để kích hoạt chức năng xác minh email và quên mật khẩu.
- `POSTGRES_PASSWORD`, `DB_WRITE_URL`, `DB_READ_URL`, `JWT_SECRET_KEY`: giữ các chuỗi bí mật đã sinh ngẫu nhiên an toàn (tối thiểu 32–64 ký tự) và không chia sẻ công khai.

### Bước 2: Khởi chạy Docker Production
```bash
docker compose -f backend/compose.prod.yaml --env-file backend/.env up -d --build
```
Lệnh này tự động:
1. Khởi động PostgreSQL 17 và Redis 7 trong mạng nội bộ Docker (không phơi bày cổng ra Internet).
2. Chạy container `migrate` thực thi `alembic upgrade head` và seed 8 danh mục ban đầu (tự động bỏ qua seed admin/sản phẩm mẫu vì `APP_ENV=production`).
3. Khởi động `api` với `uvicorn` nhiều worker kèm `--proxy-headers`.

### Bước 3: Chạy Smoke Test xác minh
```bash
cd backend && uv run python -m scripts.smoke_test --base-url http://127.0.0.1:8000 --expect-production
```

### Bước 4: Tạo tài khoản Admin đầu tiên trên Production
Không dùng biến môi trường seed dev ở Production. Thay vào đó:
1. Đăng ký một tài khoản thông thường bằng email quản trị qua `POST /api/v1/auth/register`.
2. Nâng quyền trực tiếp qua PostgreSQL trong container:
```bash
docker exec -it campus-exchange-prod-postgres psql -U campus_exchange_prod -d campus_exchange_prod \
  -c "UPDATE users SET role = 'ADMIN', email_verified = true WHERE lower(email) = 'admin@your-domain.com';"
```

### Bước 5: Cấu hình Reverse Proxy HTTPS & Dọn file mồ côi định kỳ
Caddy tự động cấp và gia hạn chứng chỉ TLS Let's Encrypt, đồng thời tự hỗ trợ chuyển tiếp WebSocket cho `/api/v1/ws/chat` (khuyến nghị Flutter gửi `Authorization: Bearer <token>` qua header thay vì query string `?token=`):
```caddy
api.your-domain.com {
    reverse_proxy 127.0.0.1:8000
}
```
Nếu dùng Nginx, cần bật `proxy_http_version 1.1`, `Upgrade`, `Connection "upgrade"` cho đường dẫn `/api/v1/ws/chat`, truyền `X-Forwarded-For`, `X-Forwarded-Proto`, và không ghi query string vào access log của `/api/v1/ws/chat`.

Cài đặt cron chạy hằng ngày (ví dụ 03:00 sáng) để dọn các ảnh tạm quá 24 giờ chưa gắn vào sản phẩm hoặc ảnh đại diện:
```cron
0 3 * * * docker exec campus-exchange-prod-api python -m scripts.cleanup_orphan_files --max-age-hours 24
```

---

## 3. Quy trình phối hợp Build APK & GitHub Releases (TV1 + TV2)

Khi mã nguồn Flutter của TV2–TV4 đã merge hoàn tất vào nhánh phát hành:

### Bước 1: Build APK Release
```bash
flutter clean
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=https://api.your-domain.com
```
File đầu ra nằm tại `build/app/outputs/flutter-apk/app-release.apk`.

### Bước 2: Checklist Smoke Test trên thiết bị Android thật
- [ ] Đăng ký tài khoản mới, đăng nhập, thoát app mở lại vẫn giữ phiên (refresh token).
- [ ] Trang chủ tải 8 danh mục & danh sách tin, tìm kiếm + lọc giá/tình trạng mượt, không lỗi `RenderFlex overflow`.
- [ ] Chi tiết sản phẩm hiển thị đúng ảnh, giá, khu vực công khai (không lộ email/SĐT/địa chỉ nhà).
- [ ] Đăng tin mới kèm chụp/chọn ảnh upload thành công, sửa/ẩn/hiện tin của chính mình.
- [ ] Thêm/bỏ Wishlist đồng bộ theo tài khoản.
- [ ] Nhắn tin real-time qua WebSocket giữa 2 thiết bị thật, cập nhật trạng thái đã đọc.
- [ ] Xác nhận mua giữa Buyer & Seller (tin chuyển `SOLD`) và gửi đánh giá 1–5 sao.
- [ ] Gửi báo cáo vi phạm từ tài khoản thường và xử lý báo cáo từ tài khoản Admin.

### Bước 3: Đóng gói & đăng lên GitHub Releases
```bash
git tag -a v1.0.0 -m "Release MVP v1.0.0"
git push origin v1.0.0
```
Tạo Release mới trên GitHub cho tag `v1.0.0`, đính kèm file `app-release.apk` cùng ghi chú phiên bản và mã SHA-256 kiểm tra toàn vẹn.

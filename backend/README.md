# Campus Exchange — Backend API

API backend cho nền tảng sàn giao dịch đồ cũ sinh viên **Campus Exchange** (C2C), xây dựng bằng **FastAPI**, **SQLAlchemy (asyncio)**, **asyncpg**, **PostgreSQL 17** và **Redis 7**, quản lý gói bằng **uv** (Python 3.14+).

## Yêu cầu

- Python `>= 3.14`
- [uv](https://docs.astral.sh/uv/)
- PostgreSQL 17 & Redis 7 (hoặc Docker Compose)

## Cài đặt & chạy local

```bash
cd backend

# Cài đặt dependencies
uv sync

# Tạo file cấu hình môi trường từ mẫu
cp .env.example .env
# Chỉnh lại DB_WRITE_URL / DB_READ_URL / REDIS_URL / JWT_SECRET_KEY trong .env

# Chạy migration và seed 8 danh mục
uv run alembic upgrade head
uv run python -m scripts.seed --with-sample-products

# Chạy server phát triển
uv run fastapi dev app/main.py
```

API mặc định chạy tại `http://localhost:8000` (Swagger UI tại `/docs`, tự động ẩn ở `production`).

## Công cụ kiểm tra & test

```bash
# Lint & format
uv run ruff check .
uv run ruff format --check .

# Kiểm tra kiểu tĩnh (strict)
uv run mypy

# Chạy toàn bộ test suite (aiosqlite + fakeredis)
uv run pytest
```

## Chạy bằng Docker

```bash
# Môi trường Development (kèm PostgreSQL, Redis, Migration & Sample Seed)
docker compose -f backend/compose.yaml up -d --build

# Môi trường Production (cô lập mạng nội bộ, non-root, multi-worker)
docker compose -f backend/compose.prod.yaml --env-file backend/.env up -d --build

# Hoặc build image đơn lẻ
cd backend
docker build -t campus-exchange-backend .
docker run --env-file .env -p 8000:8000 campus-exchange-backend
```

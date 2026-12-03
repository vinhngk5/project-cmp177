# Backend - CMP177

API backend cho ứng dụng chợ đồ cũ sinh viên (C2C), xây dựng bằng **FastAPI**, **SQLAlchemy (asyncio)**, **asyncpg** và **PostgreSQL**, quản lý gói bằng **uv** (Python 3.14+).

## Yêu cầu

- Python `>= 3.14`
- [uv](https://docs.astral.sh/uv/)
- PostgreSQL (hoặc Docker)

## Cài đặt & chạy local

```bash
cd backend

# Cài đặt dependencies
uv sync

# Tạo file cấu hình môi trường từ mẫu
cp .env.example .env
# Chỉnh lại DB_WRITE_URL / DB_READ_URL trong .env nếu cần

# Chạy server phát triển
uv run fastapi dev app/main.py
```

API mặc định chạy tại `http://localhost:8000` (Swagger UI tại `/docs`).

## Công cụ kiểm tra & test

```bash
# Lint & format
uv run ruff check .
uv run ruff format --check .

# Kiểm tra kiểu tĩnh
uv run mypy

# Chạy test
uv run pytest
```

## Chạy bằng Docker

```bash
cd backend
docker build -t cmp177-backend .
docker run --env-file .env -p 8000:8000 cmp177-backend
```

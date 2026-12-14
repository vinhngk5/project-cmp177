from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import api_v1_router
from app.core.config import settings
from app.core.database import db_manager
from app.core.logging import get_log_listener, setup_logging, shutdown_logging
from app.core.middleware import REQUEST_ID_HEADER, RequestIDMiddleware
from app.core.redis import redis_manager
from app.shared.exceptions import register_exception_handlers

# Khởi tạo logging tập trung trước khi nhận request
setup_logging()


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncGenerator[None]:
    # Đảm bảo QueueListener đang chạy khi khởi động lại app trong cùng tiến trình
    if get_log_listener() is None:
        setup_logging()
    # Khởi tạo Database Manager và Redis Manager
    db_manager.init_db()
    redis_manager.init_redis()
    yield
    # Đóng Redis, Database và xả sạch hàng đợi log khi shutdown app
    await redis_manager.close()
    await db_manager.close()
    shutdown_logging()


_is_production = settings.app_env == "production"

app = FastAPI(
    title="Chợ Đồ Cũ Sinh Viên API",
    version="1.0.0",
    lifespan=lifespan,
    docs_url=None if _is_production else "/docs",
    redoc_url=None if _is_production else "/redoc",
    openapi_url=None if _is_production else "/openapi.json",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "X-Request-ID"],
    expose_headers=[REQUEST_ID_HEADER, "Retry-After"],
)
app.add_middleware(RequestIDMiddleware)

register_exception_handlers(app)

app.include_router(api_v1_router)

from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import api_v1_router
from app.core.config import settings
from app.core.database import db_manager
from app.core.middleware import REQUEST_ID_HEADER, RequestIDMiddleware
from app.shared.exceptions import register_exception_handlers


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncGenerator[None]:
    # Khởi tạo Database Manager
    db_manager.init_db()
    yield
    # Đóng Database Manager khi shutdown app
    await db_manager.close()


app = FastAPI(
    title="Chợ Đồ Cũ Sinh Viên API",
    version="1.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=[REQUEST_ID_HEADER],
)
app.add_middleware(RequestIDMiddleware)

register_exception_handlers(app)

app.include_router(api_v1_router)

from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.core.database import db_manager


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncGenerator[None]:
    # Khởi tạo Database Manager
    db_manager.init_db()
    yield
    # Đóng Database Manager khi shutdown app
    await db_manager.close()


app = FastAPI(lifespan=lifespan)


@app.get("/")
async def read_root() -> dict[str, str]:
    return {"message": "Hello World"}

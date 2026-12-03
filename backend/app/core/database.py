from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.orm import DeclarativeBase

from app.core.config import settings


class Base(DeclarativeBase):
    pass


class DatabaseManager:
    """
    Database Manager quản lý vòng đời kết nối và định tuyến Read/Write
    cho hệ thống E-commerce tải cao.
    """

    def __init__(self) -> None:
        self._write_engine: AsyncEngine | None = None
        self._read_engine: AsyncEngine | None = None
        self._write_session_factory: async_sessionmaker[AsyncSession] | None = None
        self._read_session_factory: async_sessionmaker[AsyncSession] | None = None

    def init_db(self) -> None:
        """Khởi tạo Engine và Connection Pool khi khởi động app"""
        pool_kwargs = {
            "pool_size": settings.db_pool_size,
            "max_overflow": settings.db_max_overflow,
            "pool_timeout": settings.db_pool_timeout,
            "pool_recycle": settings.db_pool_recycle,
            "pool_pre_ping": True,
            "echo": settings.db_echo,
        }

        self._write_engine = create_async_engine(settings.db_write_url, **pool_kwargs)
        self._read_engine = create_async_engine(
            settings.db_read_url,
            execution_options={"isolation_level": "AUTOCOMMIT"},  # Tối ưu hiệu năng đọc
            **pool_kwargs,
        )

        self._write_session_factory = async_sessionmaker(
            self._write_engine, expire_on_commit=False, autoflush=False
        )
        self._read_session_factory = async_sessionmaker(
            self._read_engine,
            expire_on_commit=False,
            autoflush=False,
        )

    async def close(self) -> None:
        """Đóng toàn bộ Connection Pool khi shutdown app"""
        if self._write_engine:
            await self._write_engine.dispose()
        if self._read_engine:
            await self._read_engine.dispose()

    @asynccontextmanager
    async def write_session(self) -> AsyncGenerator[AsyncSession]:
        """Cấp Session cho giao dịch Ghi (Tự động Commit / Rollback)"""
        if self._write_session_factory is None:
            raise RuntimeError("DatabaseSessionFactory chưa được khởi tạo!")

        session = self._write_session_factory()
        try:
            yield session
            await session.commit()
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()

    @asynccontextmanager
    async def read_session(self) -> AsyncGenerator[AsyncSession]:
        """Cấp Session chỉ Đọc (Không cần commit, tối ưu hiệu năng)"""
        if self._read_session_factory is None:
            raise RuntimeError("DatabaseSessionFactory chưa được khởi tạo!")

        session = self._read_session_factory()
        try:
            yield session
        finally:
            await session.close()


# Khởi tạo Singleton instance duy nhất cho toàn bộ ứng dụng
db_manager = DatabaseManager()


# --- Dependencies tiêm vào FastAPI Routes ---
async def get_write_session() -> AsyncGenerator[AsyncSession]:
    async with db_manager.write_session() as session:
        yield session


async def get_read_session() -> AsyncGenerator[AsyncSession]:
    async with db_manager.read_session() as session:
        yield session

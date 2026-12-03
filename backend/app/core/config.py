from functools import lru_cache

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    db_write_url: str
    db_read_url: str

    db_pool_size: int = Field(default=20, ge=1, description="Số kết nối giữ sẵn trong pool")
    db_max_overflow: int = Field(default=10, ge=0, description="Số kết nối mở thêm tối đa")
    db_pool_timeout: int = Field(default=30, ge=1, description="Thời gian chờ lấy kết nối (giây)")
    db_pool_recycle: int = Field(
        default=1800, ge=60, description="Thời gian tái tạo kết nối (giây)"
    )
    db_echo: bool = False

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()  # pyright: ignore[reportCallIssue]


settings = get_settings()

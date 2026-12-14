from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    # App & CORS
    app_env: Literal["development", "staging", "production"] = "development"
    cors_origins: list[str] = Field(
        default_factory=lambda: ["http://localhost:3000"],
        description="Danh sách origin được phép gọi API",
    )
    trust_proxy_headers: bool = Field(
        default=False,
        description="Bật đọc X-Forwarded-For khi ứng dụng chạy sau reverse proxy tin cậy",
    )
    public_app_base_url: str = Field(
        default="http://localhost:3000",
        description="URL công khai của ứng dụng dùng để sinh liên kết chia sẻ sản phẩm",
    )

    # Database
    db_write_url: str
    db_read_url: str

    db_pool_size: int = Field(default=20, ge=1, description="Số kết nối giữ sẵn trong pool")
    db_max_overflow: int = Field(default=10, ge=0, description="Số kết nối mở thêm tối đa")
    db_pool_timeout: int = Field(default=30, ge=1, description="Thời gian chờ lấy kết nối (giây)")
    db_pool_recycle: int = Field(
        default=1800, ge=60, description="Thời gian tái tạo kết nối (giây)"
    )
    db_echo: bool = False

    # JWT & Auth
    jwt_secret_key: str = Field(
        min_length=32, description="Khóa bí mật ký JWT (tối thiểu 32 ký tự)"
    )
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = Field(
        default=15, ge=1, description="Thời hạn Access Token (phút)"
    )
    refresh_token_expire_days: int = Field(
        default=30, ge=1, description="Thời hạn Refresh Token (ngày)"
    )
    password_reset_token_expire_minutes: int = Field(
        default=30, ge=1, description="Thời hạn token đặt lại mật khẩu (phút)"
    )

    # Local Storage
    storage_local_dir: Path = Field(
        default=Path("./storage"), description="Thư mục lưu file cục bộ"
    )

    # Gmail SMTP
    smtp_host: str = "smtp.gmail.com"
    smtp_port: int = Field(default=587, ge=1, le=65535)
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from_email: str = ""

    # Rate Limit & Redis
    redis_url: str = Field(
        default="redis://localhost:6379/0",
        description="Địa chỉ kết nối Redis dùng cho rate limit và trạng thái phân tán",
    )
    login_rate_limit_max_attempts: int = Field(
        default=5, ge=1, description="Số lần đăng nhập sai tối đa trong cửa sổ thời gian"
    )
    login_rate_limit_window_seconds: int = Field(
        default=900, ge=1, description="Cửa sổ thời gian rate limit đăng nhập (giây)"
    )
    report_rate_limit_per_day: int = Field(
        default=10, ge=1, description="Số báo cáo tối đa mỗi user trong ngày"
    )

    # Logging
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"] = "INFO"
    log_dir: Path = Field(
        default=Path("./logs"),
        description="Thư mục lưu file log xoay vòng theo ngày",
    )
    log_retention_days: int = Field(
        default=30, ge=1, description="Số ngày lưu giữ file log xoay vòng"
    )
    log_to_file: bool = Field(
        default=True, description="Bật ghi log ra file xoay vòng song song với stdout"
    )

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()  # pyright: ignore[reportCallIssue]


settings = get_settings()

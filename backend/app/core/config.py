from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal
from urllib.parse import urlparse

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_INSECURE_SECRET_MARKERS = ("change-me", "dev-demo", "example", "placeholder")
_LOCAL_HOSTS = {"localhost", "127.0.0.1", "0.0.0.0"}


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
    require_email_verification: bool = Field(
        default=False,
        description="Bắt buộc xác minh email trước khi đăng nhập bằng mật khẩu",
    )
    email_verification_token_expire_minutes: int = Field(
        default=30, ge=1, description="Thời hạn token xác minh email (phút)"
    )
    google_oauth_client_ids: list[str] = Field(
        default_factory=list,
        description="Danh sách Google OAuth2 Client ID hợp lệ cho đăng nhập Google",
    )
    allowed_email_domains: list[str] = Field(
        default_factory=list,
        description="Danh sách tên miền email được phép đăng ký (để trống để cho phép mọi email)",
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
    register_rate_limit_max_attempts: int = Field(
        default=10, ge=1, description="Số lần đăng ký tối đa theo IP trong cửa sổ thời gian"
    )
    register_rate_limit_window_seconds: int = Field(
        default=3600, ge=1, description="Cửa sổ thời gian rate limit đăng ký (giây)"
    )
    password_reset_rate_limit_max_attempts: int = Field(
        default=5,
        ge=1,
        description="Số lần yêu cầu đặt lại mật khẩu hoặc gửi lại xác minh tối đa",
    )
    password_reset_rate_limit_window_seconds: int = Field(
        default=900,
        ge=1,
        description="Cửa sổ thời gian rate limit đặt lại mật khẩu (giây)",
    )
    oauth_login_rate_limit_max_attempts: int = Field(
        default=20,
        ge=1,
        description="Số lần đăng nhập OAuth2 tối đa theo IP trong cửa sổ thời gian",
    )
    oauth_login_rate_limit_window_seconds: int = Field(
        default=900, ge=1, description="Cửa sổ thời gian rate limit OAuth2 (giây)"
    )
    file_upload_rate_limit_max_attempts: int = Field(
        default=30, ge=1, description="Số lần tải ảnh tối đa mỗi người dùng trong cửa sổ thời gian"
    )
    file_upload_rate_limit_window_seconds: int = Field(
        default=3600, ge=1, description="Cửa sổ thời gian rate limit tải ảnh (giây)"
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

    @model_validator(mode="after")
    def validate_environment_settings(self) -> Settings:
        # Chuẩn hóa danh sách tên miền email và Google Client ID
        self.allowed_email_domains = [
            domain.strip().lower().lstrip("@")
            for domain in self.allowed_email_domains
            if domain.strip().lstrip("@")
        ]
        self.google_oauth_client_ids = [
            client_id.strip() for client_id in self.google_oauth_client_ids if client_id.strip()
        ]

        if self.app_env != "production":
            return self

        if any(origin.strip() == "*" for origin in self.cors_origins):
            msg = "Không được phép dùng CORS_ORIGINS='*' khi chạy môi trường production."
            raise ValueError(msg)

        if self.db_echo:
            msg = "Phải tắt DB_ECHO=false khi chạy môi trường production."
            raise ValueError(msg)

        secret_lower = self.jwt_secret_key.lower()
        if any(marker in secret_lower for marker in _INSECURE_SECRET_MARKERS):
            msg = "JWT_SECRET_KEY không được dùng chuỗi mẫu khi chạy môi trường production."
            raise ValueError(msg)

        parsed_public_url = urlparse(self.public_app_base_url)
        if (
            parsed_public_url.scheme != "https"
            or (parsed_public_url.hostname or "").lower() in _LOCAL_HOSTS
        ):
            msg = "PUBLIC_APP_BASE_URL phải sử dụng HTTPS với tên miền công khai ở môi trường production."
            raise ValueError(msg)

        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()  # pyright: ignore[reportCallIssue]


settings = get_settings()

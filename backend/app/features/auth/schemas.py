from __future__ import annotations

import uuid
from datetime import UTC, datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator

from app.models.user import UserRole, UserStatus


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _validate_password_strength(password: str) -> str:
    if len(password) < 8:
        raise ValueError("Mật khẩu phải có ít nhất 8 ký tự.")
    if len(password) > 128:
        raise ValueError("Mật khẩu không được vượt quá 128 ký tự.")
    has_letter = any(char.isalpha() for char in password)
    has_digit = any(char.isdigit() for char in password)
    if not (has_letter and has_digit):
        raise ValueError("Mật khẩu phải bao gồm cả chữ cái và chữ số.")
    return password


class RegisterRequest(BaseModel):
    display_name: str = Field(min_length=1, max_length=100)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    password_confirmation: str = Field(min_length=8, max_length=128)

    @field_validator("display_name")
    @classmethod
    def validate_display_name(cls, value: str) -> str:
        trimmed = value.strip()
        if not 2 <= len(trimmed) <= 50:
            raise ValueError("Tên hiển thị phải từ 2 đến 50 ký tự.")
        return trimmed

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()

    @field_validator("password")
    @classmethod
    def validate_password(cls, value: str) -> str:
        return _validate_password_strength(value)

    @model_validator(mode="after")
    def validate_password_confirmation(self) -> RegisterRequest:
        if self.password != self.password_confirmation:
            raise ValueError("Mật khẩu xác nhận không khớp.")
        return self


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=1, max_length=512)


class LogoutRequest(BaseModel):
    refresh_token: str = Field(min_length=1, max_length=512)


class ForgotPasswordRequest(BaseModel):
    email: EmailStr

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class ResetPasswordRequest(BaseModel):
    reset_token: str = Field(min_length=1, max_length=512)
    new_password: str = Field(min_length=8, max_length=128)
    password_confirmation: str = Field(min_length=8, max_length=128)

    @field_validator("new_password")
    @classmethod
    def validate_new_password(cls, value: str) -> str:
        return _validate_password_strength(value)

    @model_validator(mode="after")
    def validate_password_confirmation(self) -> ResetPasswordRequest:
        if self.new_password != self.password_confirmation:
            raise ValueError("Mật khẩu xác nhận không khớp.")
        return self


class AuthUserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    display_name: str
    email: str
    status: UserStatus
    role: UserRole
    email_verified: bool
    created_at: datetime

    @field_validator("created_at")
    @classmethod
    def normalize_created_at(cls, value: datetime) -> datetime:
        return _ensure_utc(value)


class LoginUserSummary(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    display_name: str
    role: UserRole
    status: UserStatus
    email_verified: bool


class RegisterResponseData(BaseModel):
    user: AuthUserResponse
    verification_required: bool = False


class LoginResponseData(BaseModel):
    access_token: str
    token_type: str = "Bearer"
    expires_in: int
    refresh_token: str
    refresh_expires_at: datetime
    user: LoginUserSummary

    @field_validator("refresh_expires_at")
    @classmethod
    def normalize_refresh_expires_at(cls, value: datetime) -> datetime:
        return _ensure_utc(value)


class RefreshResponseData(BaseModel):
    access_token: str
    token_type: str = "Bearer"
    expires_in: int
    refresh_token: str


class ForgotPasswordResponseData(BaseModel):
    message: str


class ResetPasswordResponseData(BaseModel):
    password_reset: bool = True


class VerifyEmailRequest(BaseModel):
    verification_token: str = Field(min_length=16, max_length=256)

    @field_validator("verification_token")
    @classmethod
    def strip_verification_token(cls, value: str) -> str:
        trimmed = value.strip()
        if not trimmed:
            raise ValueError("Token xác minh email không được để trống.")
        return trimmed


class VerifyEmailResponseData(BaseModel):
    email_verified: bool = True


class ResendVerificationEmailRequest(BaseModel):
    email: EmailStr

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class ResendVerificationEmailResponseData(BaseModel):
    message: str


class GoogleOAuthLoginRequest(BaseModel):
    id_token: str = Field(min_length=20, max_length=4096)

    @field_validator("id_token")
    @classmethod
    def strip_id_token(cls, value: str) -> str:
        trimmed = value.strip()
        if not trimmed:
            raise ValueError("Google ID token không được để trống.")
        return trimmed

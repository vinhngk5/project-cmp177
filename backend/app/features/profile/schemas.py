from __future__ import annotations

import uuid
from datetime import UTC, datetime

from pydantic import BaseModel, Field, field_validator, model_validator

from app.models.product import ProductCondition, ProductStatus

SCHOOL_DISCLAIMER_TEXT = "Thông tin do người dùng tự khai báo"


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


class UpdateMyProfileRequest(BaseModel):
    display_name: str | None = None
    school: str | None = None
    bio: str | None = None
    default_area: str | None = None
    avatar_file_id: uuid.UUID | None = None

    @field_validator("school")
    @classmethod
    def validate_school(cls, value: str | None) -> str | None:
        if value is None:
            return None
        trimmed = value.strip()
        if not trimmed:
            return None
        if len(trimmed) > 80:
            raise ValueError("Tên trường không được vượt quá 80 ký tự.")
        return trimmed

    @field_validator("bio")
    @classmethod
    def validate_bio(cls, value: str | None) -> str | None:
        if value is None:
            return None
        trimmed = value.strip()
        if not trimmed:
            return None
        if len(trimmed) > 200:
            raise ValueError("Giới thiệu bản thân không được vượt quá 200 ký tự.")
        return trimmed

    @field_validator("default_area")
    @classmethod
    def validate_default_area(cls, value: str | None) -> str | None:
        if value is None:
            return None
        trimmed = value.strip()
        if not trimmed:
            return None
        if not 2 <= len(trimmed) <= 60:
            raise ValueError("Khu vực mặc định phải từ 2 đến 60 ký tự.")
        return trimmed

    @model_validator(mode="after")
    def validate_display_name_when_provided(self) -> UpdateMyProfileRequest:
        if "display_name" in self.model_fields_set:
            if self.display_name is None:
                raise ValueError("Tên hiển thị không được để trống.")
            trimmed = self.display_name.strip()
            if not 2 <= len(trimmed) <= 50:
                raise ValueError("Tên hiển thị phải từ 2 đến 50 ký tự.")
            self.display_name = trimmed
        return self


class MyProfileResponse(BaseModel):
    id: uuid.UUID
    display_name: str
    school: str | None
    school_disclaimer: str = SCHOOL_DISCLAIMER_TEXT
    bio: str | None
    default_area: str | None
    avatar_url: str | None
    created_at: datetime

    @field_validator("created_at")
    @classmethod
    def normalize_created_at(cls, value: datetime) -> datetime:
        return _ensure_utc(value)


class PublicProfileProductSummary(BaseModel):
    id: uuid.UUID
    title: str
    price_vnd: int
    condition: ProductCondition
    cover_image_url: str | None
    area: str
    status: ProductStatus
    created_at: datetime

    @field_validator("created_at")
    @classmethod
    def normalize_created_at(cls, value: datetime) -> datetime:
        return _ensure_utc(value)


class PublicProfileResponse(BaseModel):
    id: uuid.UUID
    display_name: str
    avatar_url: str | None
    school: str | None
    school_disclaimer: str = SCHOOL_DISCLAIMER_TEXT
    bio: str | None
    created_at: datetime
    review_average: float = Field(ge=0.0, le=5.0)
    review_count: int = Field(ge=0)
    completed_confirmations_count: int = Field(ge=0)
    products: list[PublicProfileProductSummary] = Field(default_factory=list)

    @field_validator("created_at")
    @classmethod
    def normalize_created_at(cls, value: datetime) -> datetime:
        return _ensure_utc(value)

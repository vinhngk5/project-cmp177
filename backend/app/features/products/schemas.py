from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.models.product import ProductCondition, ProductStatus


class ProductSortOption(StrEnum):
    CREATED_DESC = "created_desc"
    PRICE_ASC = "price_asc"
    PRICE_DESC = "price_desc"


class CategoryItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    icon_key: str
    sort_order: int


class CategorySummary(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str


class ProductSellerSummary(BaseModel):
    id: uuid.UUID
    display_name: str
    avatar_url: str | None


class ProductSellerDetail(ProductSellerSummary):
    school: str | None
    review_average: float
    review_count: int


class ProductImageItem(BaseModel):
    id: uuid.UUID
    url: str
    position: int


class ProductListItem(BaseModel):
    id: uuid.UUID
    title: str
    price_vnd: int
    condition: ProductCondition
    category: CategorySummary
    cover_image_url: str | None
    area: str
    seller: ProductSellerSummary
    status: ProductStatus
    created_at: datetime


class ProductDetailResponse(BaseModel):
    id: uuid.UUID
    seller_id: uuid.UUID
    title: str
    description: str
    price_vnd: int
    negotiable: bool
    condition: ProductCondition
    category: CategorySummary
    area: str
    images: list[ProductImageItem]
    status: ProductStatus
    seller: ProductSellerDetail
    created_at: datetime
    updated_at: datetime


class SellerPublicProductItem(BaseModel):
    id: uuid.UUID
    title: str
    price_vnd: int
    status: ProductStatus
    cover_image_url: str | None


class ProductCreateRequest(BaseModel):
    title: str = Field(min_length=5, max_length=100)
    description: str = Field(min_length=10, max_length=2000)
    price_vnd: int = Field(ge=0, le=100_000_000)
    category_id: uuid.UUID
    condition: ProductCondition
    area: str = Field(min_length=2, max_length=60)
    negotiable: bool = False
    image_ids: list[uuid.UUID] = Field(min_length=1, max_length=5)

    @field_validator("title", "description", "area", mode="before")
    @classmethod
    def _strip_text(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("image_ids")
    @classmethod
    def _unique_image_ids(cls, value: list[uuid.UUID]) -> list[uuid.UUID]:
        if len(set(value)) != len(value):
            raise ValueError("Danh sách ảnh không được chứa mã tệp trùng lặp.")
        return value


class ProductUpdateRequest(BaseModel):
    title: str | None = Field(default=None, min_length=5, max_length=100)
    description: str | None = Field(default=None, min_length=10, max_length=2000)
    price_vnd: int | None = Field(default=None, ge=0, le=100_000_000)
    category_id: uuid.UUID | None = None
    condition: ProductCondition | None = None
    area: str | None = Field(default=None, min_length=2, max_length=60)
    negotiable: bool | None = None
    image_ids: list[uuid.UUID] | None = Field(default=None, min_length=1, max_length=5)

    @field_validator("title", "description", "area", mode="before")
    @classmethod
    def _strip_optional_text(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("image_ids")
    @classmethod
    def _unique_optional_image_ids(cls, value: list[uuid.UUID] | None) -> list[uuid.UUID] | None:
        if value is not None and len(set(value)) != len(value):
            raise ValueError("Danh sách ảnh không được chứa mã tệp trùng lặp.")
        return value


class ProductActionRequest(BaseModel):
    reason: str | None = Field(default=None, max_length=500)


class ProductCreatedResponse(BaseModel):
    id: uuid.UUID
    seller_id: uuid.UUID
    title: str
    price_vnd: int
    category_id: uuid.UUID
    condition: ProductCondition
    area: str
    negotiable: bool
    status: ProductStatus
    images: list[ProductImageItem]
    created_at: datetime


class ProductUpdatedResponse(BaseModel):
    id: uuid.UUID
    title: str
    price_vnd: int
    status: ProductStatus
    updated_at: datetime


class ProductStatusResponse(BaseModel):
    id: uuid.UUID
    status: ProductStatus
    updated_at: datetime


class ProductDeletedResponse(BaseModel):
    id: uuid.UUID
    status: ProductStatus


class MyProductItem(BaseModel):
    id: uuid.UUID
    title: str
    price_vnd: int
    status: ProductStatus
    updated_at: datetime

from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel, ConfigDict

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

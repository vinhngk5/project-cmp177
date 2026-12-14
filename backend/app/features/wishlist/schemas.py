from __future__ import annotations

import uuid
from datetime import datetime

from pydantic import BaseModel

from app.models.product import ProductStatus


class WishlistItemResponse(BaseModel):
    product_id: uuid.UUID
    title: str
    price_vnd: int
    product_status: ProductStatus
    cover_image_url: str | None
    saved_at: datetime


class WishlistAddResponse(BaseModel):
    product_id: uuid.UUID
    is_favorite: bool = True
    created_at: datetime


class WishlistRemoveResponse(BaseModel):
    product_id: uuid.UUID
    is_favorite: bool = False

from __future__ import annotations

import uuid

from fastapi import status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.core.config import settings
from app.features.share.schemas import ShareAvailability, ShareMetadataResponse
from app.models.product import Product, ProductStatus
from app.models.user import UserStatus
from app.shared.exceptions import AppException


def _format_price_vnd(price_vnd: int) -> str:
    if price_vnd == 0:
        return "Cho tặng"
    formatted = f"{price_vnd:,}".replace(",", ".")
    return f"{formatted} đ"


async def get_product_share_metadata(
    session: AsyncSession,
    product_id: uuid.UUID,
) -> ShareMetadataResponse:
    """Trả metadata công khai (không PII) phục vụ chia sẻ liên kết sản phẩm."""
    product = (
        await session.execute(
            select(Product).options(selectinload(Product.seller)).where(Product.id == product_id)
        )
    ).scalar_one_or_none()
    if (
        product is None
        or product.status not in {ProductStatus.AVAILABLE, ProductStatus.SOLD}
        or product.seller.status == UserStatus.BANNED
    ):
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_UNAVAILABLE",
            message="Tin đăng không còn khả dụng để chia sẻ.",
        )

    availability = (
        ShareAvailability.AVAILABLE
        if product.status == ProductStatus.AVAILABLE
        else ShareAvailability.SOLD
    )
    base_url = settings.public_app_base_url.rstrip("/")
    return ShareMetadataResponse(
        title=product.title,
        price_text=_format_price_vnd(product.price_vnd),
        canonical_url=f"{base_url}/p/{product.id}",
        availability=availability,
    )

from __future__ import annotations

import uuid
from datetime import UTC, datetime

from fastapi import Request, status
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.wishlist.schemas import (
    WishlistAddResponse,
    WishlistItemResponse,
    WishlistRemoveResponse,
)
from app.models.product import Product, ProductStatus
from app.models.user import User
from app.models.wishlist import Wishlist
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.permissions import ensure_not_self
from app.shared.urls import build_file_content_url


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _cover_url(request: Request, product: Product) -> str | None:
    if not product.images:
        return None
    for image in product.images:
        if image.is_cover:
            return build_file_content_url(request, image.file_id)
    return build_file_content_url(request, product.images[0].file_id)


async def list_wishlist(
    session: AsyncSession,
    request: Request,
    current_user: User,
    pagination: PaginationQuery,
) -> tuple[list[WishlistItemResponse], dict[str, int]]:
    """Liệt kê danh sách tin yêu thích của người dùng hiện tại có phân trang."""
    total_items = int(
        (
            await session.execute(
                select(func.count(Wishlist.product_id)).where(Wishlist.user_id == current_user.id)
            )
        ).scalar_one()
    )

    entries = (
        (
            await session.execute(
                select(Wishlist)
                .options(selectinload(Wishlist.product).selectinload(Product.images))
                .where(Wishlist.user_id == current_user.id)
                .order_by(Wishlist.created_at.desc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        WishlistItemResponse(
            product_id=entry.product_id,
            title=entry.product.title,
            price_vnd=entry.product.price_vnd,
            product_status=entry.product.status,
            cover_image_url=_cover_url(request, entry.product),
            saved_at=_ensure_utc(entry.created_at),
        )
        for entry in entries
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def add_to_wishlist(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> WishlistAddResponse:
    """Thêm tin vào danh sách yêu thích (idempotent, chặn tự lưu tin của chính mình)."""
    product = (
        await session.execute(select(Product).where(Product.id == product_id))
    ).scalar_one_or_none()
    if product is None or product.status in {ProductStatus.DELETED, ProductStatus.BLOCKED}:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    ensure_not_self(
        current_user,
        product.seller_id,
        status_code=status.HTTP_409_CONFLICT,
        code="WISHLIST_SELF_PRODUCT",
        message="Bạn không thể lưu tin đăng của chính mình vào danh sách yêu thích.",
    )

    existing = (
        await session.execute(
            select(Wishlist).where(
                Wishlist.user_id == current_user.id,
                Wishlist.product_id == product_id,
            )
        )
    ).scalar_one_or_none()
    if existing is not None:
        return WishlistAddResponse(
            product_id=product_id,
            is_favorite=True,
            created_at=_ensure_utc(existing.created_at),
        )

    entry = Wishlist(user_id=current_user.id, product_id=product_id)
    session.add(entry)
    await session.flush()
    await session.commit()
    return WishlistAddResponse(
        product_id=product_id,
        is_favorite=True,
        created_at=_ensure_utc(entry.created_at),
    )


async def remove_from_wishlist(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> WishlistRemoveResponse:
    """Bỏ lưu tin yêu thích theo cơ chế idempotent."""
    await session.execute(
        delete(Wishlist).where(
            Wishlist.user_id == current_user.id,
            Wishlist.product_id == product_id,
        )
    )
    await session.commit()
    return WishlistRemoveResponse(product_id=product_id, is_favorite=False)

from __future__ import annotations

import uuid
from datetime import UTC, datetime
from typing import Any

from fastapi import Request, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.products.schemas import (
    CategoryItem,
    CategorySummary,
    ProductDetailResponse,
    ProductImageItem,
    ProductListItem,
    ProductSellerDetail,
    ProductSellerSummary,
    ProductSortOption,
    SellerPublicProductItem,
)
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.review import Review
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.urls import build_file_content_url


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _extract_cover_url(request: Request, product: Product) -> str | None:
    if not product.images:
        return None
    for image in product.images:
        if image.is_cover:
            return build_file_content_url(request, image.file_id)
    return build_file_content_url(request, product.images[0].file_id)


async def list_active_categories(session: AsyncSession) -> list[CategoryItem]:
    """Trả danh sách danh mục đang hoạt động theo thứ tự hiển thị."""
    result = await session.execute(
        select(Category)
        .where(Category.is_active.is_(True))
        .order_by(Category.sort_order.asc(), Category.name.asc())
    )
    categories = result.scalars().all()
    return [CategoryItem.model_validate(item) for item in categories]


async def list_public_products(
    session: AsyncSession,
    request: Request,
    pagination: PaginationQuery,
    *,
    q: str | None = None,
    category_id: uuid.UUID | None = None,
    condition: ProductCondition | None = None,
    min_price: int | None = None,
    max_price: int | None = None,
    sort: ProductSortOption = ProductSortOption.CREATED_DESC,
) -> tuple[list[ProductListItem], dict[str, int]]:
    """Tìm kiếm, lọc, sắp xếp và phân trang danh sách sản phẩm đang hiển thị công khai."""
    if min_price is not None and max_price is not None and min_price > max_price:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="PRODUCT_QUERY_INVALID",
            message="Giá tối thiểu không được lớn hơn giá tối đa.",
        )

    filters: list[Any] = [
        Product.status == ProductStatus.AVAILABLE,
        User.status == UserStatus.ACTIVE,
    ]

    if q is not None:
        keyword = q.strip()
        if keyword:
            filters.append(Product.title.ilike(f"%{keyword}%"))

    if category_id is not None:
        filters.append(Product.category_id == category_id)

    if condition is not None:
        filters.append(Product.condition == condition)

    if min_price is not None:
        filters.append(Product.price_vnd >= min_price)

    if max_price is not None:
        filters.append(Product.price_vnd <= max_price)

    count_stmt = (
        select(func.count(Product.id))
        .select_from(Product)
        .join(User, Product.seller_id == User.id)
        .where(*filters)
    )
    total_items = int((await session.execute(count_stmt)).scalar_one())

    stmt = (
        select(Product)
        .join(User, Product.seller_id == User.id)
        .options(
            selectinload(Product.category),
            selectinload(Product.seller),
            selectinload(Product.images),
        )
        .where(*filters)
    )

    if sort == ProductSortOption.PRICE_ASC:
        stmt = stmt.order_by(Product.price_vnd.asc(), Product.created_at.desc())
    elif sort == ProductSortOption.PRICE_DESC:
        stmt = stmt.order_by(Product.price_vnd.desc(), Product.created_at.desc())
    else:
        stmt = stmt.order_by(Product.created_at.desc(), Product.id.desc())

    stmt = stmt.offset(pagination.offset).limit(pagination.page_size)
    products = (await session.execute(stmt)).scalars().all()

    items = [
        ProductListItem(
            id=product.id,
            title=product.title,
            price_vnd=product.price_vnd,
            condition=product.condition,
            category=CategorySummary.model_validate(product.category),
            cover_image_url=_extract_cover_url(request, product),
            area=product.area,
            seller=ProductSellerSummary(
                id=product.seller.id,
                display_name=product.seller.display_name,
                avatar_url=build_file_content_url(request, product.seller.avatar_file_id),
            ),
            status=product.status,
            created_at=_ensure_utc(product.created_at),
        )
        for product in products
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def get_product_detail(
    session: AsyncSession,
    request: Request,
    product_id: uuid.UUID,
    viewer: User | None,
) -> ProductDetailResponse:
    """Đọc chi tiết sản phẩm kèm kiểm tra quyền hiển thị theo trạng thái tin."""
    result = await session.execute(
        select(Product)
        .options(
            selectinload(Product.category),
            selectinload(Product.seller),
            selectinload(Product.images),
        )
        .where(Product.id == product_id)
    )
    product = result.scalar_one_or_none()
    if product is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    is_admin = viewer is not None and viewer.role == UserRole.ADMIN
    is_owner = viewer is not None and viewer.id == product.seller_id

    if product.status == ProductStatus.DELETED and not is_admin:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    if product.status in {ProductStatus.HIDDEN, ProductStatus.BLOCKED} and not (
        is_owner or is_admin
    ):
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    if product.seller.status == UserStatus.BANNED and not (is_owner or is_admin):
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    review_row = (
        await session.execute(
            select(func.avg(Review.rating), func.count(Review.id)).where(
                Review.seller_id == product.seller_id
            )
        )
    ).one()
    raw_avg, raw_count = review_row
    review_average = round(float(raw_avg), 1) if raw_avg is not None else 0.0
    review_count = int(raw_count or 0)

    images: list[ProductImageItem] = []
    for image in product.images:
        image_url = build_file_content_url(request, image.file_id)
        if image_url is not None:
            images.append(
                ProductImageItem(
                    id=image.id,
                    url=image_url,
                    position=image.sort_order,
                )
            )

    return ProductDetailResponse(
        id=product.id,
        seller_id=product.seller_id,
        title=product.title,
        description=product.description,
        price_vnd=product.price_vnd,
        negotiable=product.negotiable,
        condition=product.condition,
        category=CategorySummary.model_validate(product.category),
        area=product.area,
        images=images,
        status=product.status,
        seller=ProductSellerDetail(
            id=product.seller.id,
            display_name=product.seller.display_name,
            avatar_url=build_file_content_url(request, product.seller.avatar_file_id),
            school=product.seller.school,
            review_average=review_average,
            review_count=review_count,
        ),
        created_at=_ensure_utc(product.created_at),
        updated_at=_ensure_utc(product.updated_at),
    )


async def list_seller_public_products(
    session: AsyncSession,
    request: Request,
    user_id: uuid.UUID,
    pagination: PaginationQuery,
) -> tuple[list[SellerPublicProductItem], dict[str, int]]:
    """Liệt kê danh sách tin đăng công khai của một người bán."""
    seller = (
        await session.execute(
            select(User).where(User.id == user_id, User.status == UserStatus.ACTIVE)
        )
    ).scalar_one_or_none()
    if seller is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="USER_NOT_FOUND",
            message="Không tìm thấy người dùng.",
        )

    public_statuses = (ProductStatus.AVAILABLE, ProductStatus.SOLD)
    total_items = int(
        (
            await session.execute(
                select(func.count(Product.id)).where(
                    Product.seller_id == user_id,
                    Product.status.in_(public_statuses),
                )
            )
        ).scalar_one()
    )

    products = (
        (
            await session.execute(
                select(Product)
                .options(selectinload(Product.images))
                .where(
                    Product.seller_id == user_id,
                    Product.status.in_(public_statuses),
                )
                .order_by(Product.created_at.desc(), Product.id.desc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        SellerPublicProductItem(
            id=product.id,
            title=product.title,
            price_vnd=product.price_vnd,
            status=product.status,
            cover_image_url=_extract_cover_url(request, product),
        )
        for product in products
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta

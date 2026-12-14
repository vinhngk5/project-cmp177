from __future__ import annotations

import uuid
from datetime import UTC, datetime

from fastapi import Request, status
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.products.schemas import (
    MyProductItem,
    ProductCreatedResponse,
    ProductCreateRequest,
    ProductDeletedResponse,
    ProductImageItem,
    ProductStatusResponse,
    ProductUpdatedResponse,
    ProductUpdateRequest,
)
from app.models.category import Category
from app.models.product import Product, ProductStatus
from app.models.product_image import ProductImage
from app.models.stored_file import StoredFile
from app.models.user import User
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.permissions import ensure_owner
from app.shared.urls import build_file_content_url


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


async def _validate_active_category(session: AsyncSession, category_id: uuid.UUID) -> Category:
    category = (
        await session.execute(
            select(Category).where(Category.id == category_id, Category.is_active.is_(True))
        )
    ).scalar_one_or_none()
    if category is None:
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="VALIDATION_ERROR",
            message="Danh mục không tồn tại hoặc không còn hoạt động.",
        )
    return category


async def _validate_owned_files(
    session: AsyncSession,
    owner: User,
    image_ids: list[uuid.UUID],
) -> list[StoredFile]:
    files = (
        (await session.execute(select(StoredFile).where(StoredFile.id.in_(image_ids))))
        .scalars()
        .all()
    )
    file_map = {item.id: item for item in files}
    ordered: list[StoredFile] = []
    for file_id in image_ids:
        stored_file = file_map.get(file_id)
        if stored_file is None:
            raise AppException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="FILE_INVALID",
                message="Một hoặc nhiều tệp ảnh không tồn tại.",
            )
        ensure_owner(
            owner,
            stored_file.owner_id,
            code="PRODUCT_FORBIDDEN",
            message="Bạn chỉ được gắn ảnh do chính mình tải lên.",
        )
        ordered.append(stored_file)
    return ordered


async def _load_owned_product(
    session: AsyncSession,
    product_id: uuid.UUID,
    owner: User,
    *,
    for_update: bool = False,
) -> Product:
    stmt = select(Product).options(selectinload(Product.images)).where(Product.id == product_id)
    if for_update:
        stmt = stmt.with_for_update()
    product = (await session.execute(stmt)).scalar_one_or_none()
    if product is None or product.status == ProductStatus.DELETED:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Không tìm thấy tin đăng.",
        )
    ensure_owner(
        owner,
        product.seller_id,
        code="PRODUCT_FORBIDDEN",
        message="Bạn không có quyền chỉnh sửa tin đăng này.",
    )
    return product


async def create_product(
    session: AsyncSession,
    request: Request,
    current_user: User,
    payload: ProductCreateRequest,
) -> ProductCreatedResponse:
    """Tạo mới tin đăng bán/cho tặng và gắn danh sách ảnh đã tải lên."""
    await _validate_active_category(session, payload.category_id)
    owned_files = await _validate_owned_files(session, current_user, payload.image_ids)

    product = Product(
        seller_id=current_user.id,
        category_id=payload.category_id,
        title=payload.title,
        description=payload.description,
        price_vnd=payload.price_vnd,
        condition=payload.condition,
        area=payload.area,
        negotiable=payload.negotiable,
        status=ProductStatus.AVAILABLE,
    )
    session.add(product)
    await session.flush()

    created_images: list[ProductImage] = []
    for index, stored_file in enumerate(owned_files):
        image_url = build_file_content_url(request, stored_file.id) or ""
        img = ProductImage(
            product_id=product.id,
            file_id=stored_file.id,
            image_url=image_url,
            sort_order=index,
            is_cover=(index == 0),
        )
        session.add(img)
        created_images.append(img)

    await session.flush()
    await session.commit()

    return ProductCreatedResponse(
        id=product.id,
        seller_id=product.seller_id,
        title=product.title,
        price_vnd=product.price_vnd,
        category_id=product.category_id,
        condition=product.condition,
        area=product.area,
        negotiable=product.negotiable,
        status=product.status,
        images=[
            ProductImageItem(id=img.id, url=img.image_url, position=img.sort_order)
            for img in created_images
        ],
        created_at=_ensure_utc(product.created_at),
    )


async def update_product(
    session: AsyncSession,
    request: Request,
    current_user: User,
    product_id: uuid.UUID,
    payload: ProductUpdateRequest,
) -> ProductUpdatedResponse:
    """Cập nhật từng phần nội dung và danh sách ảnh của tin đăng."""
    product = await _load_owned_product(session, product_id, current_user, for_update=True)
    if product.status in {ProductStatus.SOLD, ProductStatus.BLOCKED, ProductStatus.DELETED}:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="PRODUCT_STATE_CONFLICT",
            message="Trạng thái tin đăng hiện tại không cho phép chỉnh sửa.",
        )

    fields_set = payload.model_fields_set
    if "category_id" in fields_set and payload.category_id is not None:
        await _validate_active_category(session, payload.category_id)
        product.category_id = payload.category_id
    if "title" in fields_set and payload.title is not None:
        product.title = payload.title
    if "description" in fields_set and payload.description is not None:
        product.description = payload.description
    if "price_vnd" in fields_set and payload.price_vnd is not None:
        product.price_vnd = payload.price_vnd
    if "condition" in fields_set and payload.condition is not None:
        product.condition = payload.condition
    if "area" in fields_set and payload.area is not None:
        product.area = payload.area
    if "negotiable" in fields_set and payload.negotiable is not None:
        product.negotiable = payload.negotiable

    if "image_ids" in fields_set and payload.image_ids is not None:
        owned_files = await _validate_owned_files(session, current_user, payload.image_ids)
        await session.execute(delete(ProductImage).where(ProductImage.product_id == product.id))
        await session.flush()
        for index, stored_file in enumerate(owned_files):
            image_url = build_file_content_url(request, stored_file.id) or ""
            session.add(
                ProductImage(
                    product_id=product.id,
                    file_id=stored_file.id,
                    image_url=image_url,
                    sort_order=index,
                    is_cover=(index == 0),
                )
            )

    product.updated_at = datetime.now(UTC)
    await session.flush()
    await session.commit()

    return ProductUpdatedResponse(
        id=product.id,
        title=product.title,
        price_vnd=product.price_vnd,
        status=product.status,
        updated_at=_ensure_utc(product.updated_at),
    )


async def hide_product(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> ProductStatusResponse:
    """Chuyển tin đăng từ AVAILABLE sang HIDDEN."""
    product = await _load_owned_product(session, product_id, current_user, for_update=True)
    if product.status != ProductStatus.AVAILABLE:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="PRODUCT_STATE_CONFLICT",
            message="Chỉ có thể ẩn tin đang ở trạng thái khả dụng.",
        )
    product.status = ProductStatus.HIDDEN
    product.updated_at = datetime.now(UTC)
    await session.commit()
    return ProductStatusResponse(
        id=product.id,
        status=product.status,
        updated_at=_ensure_utc(product.updated_at),
    )


async def publish_product(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> ProductStatusResponse:
    """Hiển thị lại tin đăng đang HIDDEN sang AVAILABLE."""
    product = await _load_owned_product(session, product_id, current_user, for_update=True)
    if product.status != ProductStatus.HIDDEN:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="PRODUCT_STATE_CONFLICT",
            message="Chỉ có thể đăng lại tin đang bị ẩn.",
        )
    product.status = ProductStatus.AVAILABLE
    product.updated_at = datetime.now(UTC)
    await session.commit()
    return ProductStatusResponse(
        id=product.id,
        status=product.status,
        updated_at=_ensure_utc(product.updated_at),
    )


async def mark_product_sold(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> ProductStatusResponse:
    """Đánh dấu tin đăng đã bán (chỉ từ AVAILABLE hoặc HIDDEN)."""
    product = await _load_owned_product(session, product_id, current_user, for_update=True)
    if product.status == ProductStatus.SOLD:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_STATE_CONFLICT",
            message="Tin đăng đã được đánh dấu là đã bán trước đó.",
        )
    if product.status not in {ProductStatus.AVAILABLE, ProductStatus.HIDDEN}:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="PRODUCT_STATE_CONFLICT",
            message="Trạng thái tin đăng không cho phép đánh dấu đã bán.",
        )
    now = datetime.now(UTC)
    product.status = ProductStatus.SOLD
    product.sold_at = now
    product.updated_at = now
    await session.commit()
    return ProductStatusResponse(
        id=product.id,
        status=product.status,
        updated_at=_ensure_utc(product.updated_at),
    )


async def soft_delete_product(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> ProductDeletedResponse:
    """Xóa mềm tin đăng của chủ sở hữu bằng cách chuyển sang trạng thái DELETED."""
    product = await _load_owned_product(session, product_id, current_user, for_update=True)
    product.status = ProductStatus.DELETED
    product.updated_at = datetime.now(UTC)
    await session.commit()
    return ProductDeletedResponse(id=product.id, status=product.status)


async def list_my_products(
    session: AsyncSession,
    current_user: User,
    pagination: PaginationQuery,
    *,
    product_status: ProductStatus | None = None,
) -> tuple[list[MyProductItem], dict[str, int]]:
    """Liệt kê danh sách tin đăng của người dùng hiện tại (loại trừ tin đã xóa mềm)."""
    filters = [
        Product.seller_id == current_user.id,
        Product.status != ProductStatus.DELETED,
    ]
    if product_status is not None and product_status != ProductStatus.DELETED:
        filters.append(Product.status == product_status)

    total_items = int(
        (await session.execute(select(func.count(Product.id)).where(*filters))).scalar_one()
    )
    products = (
        (
            await session.execute(
                select(Product)
                .where(*filters)
                .order_by(Product.updated_at.desc(), Product.id.desc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        MyProductItem(
            id=product.id,
            title=product.title,
            price_vnd=product.price_vnd,
            status=product.status,
            updated_at=_ensure_utc(product.updated_at),
        )
        for product in products
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta

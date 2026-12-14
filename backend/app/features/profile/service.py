from __future__ import annotations

import uuid

from fastapi import Request, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.profile.schemas import (
    SCHOOL_DISCLAIMER_TEXT,
    MyProfileResponse,
    PublicProfileProductSummary,
    PublicProfileResponse,
    UpdateMyProfileRequest,
)
from app.models.product import Product, ProductStatus
from app.models.purchase_confirmation import PurchaseConfirmation, PurchaseConfirmationStatus
from app.models.review import Review
from app.models.stored_file import StoredFile
from app.models.user import User, UserRole, UserStatus
from app.shared.exceptions import AppException
from app.shared.permissions import ensure_owner
from app.shared.urls import build_file_content_url

_PUBLIC_PROFILE_PRODUCTS_LIMIT = 20


def _build_my_profile_response(request: Request, user: User) -> MyProfileResponse:
    return MyProfileResponse(
        id=user.id,
        display_name=user.display_name,
        school=user.school,
        school_disclaimer=SCHOOL_DISCLAIMER_TEXT,
        bio=user.bio,
        default_area=user.default_area,
        avatar_url=build_file_content_url(request, user.avatar_file_id),
        created_at=user.created_at,
    )


def get_my_profile(request: Request, current_user: User) -> MyProfileResponse:
    return _build_my_profile_response(request, current_user)


async def update_my_profile(
    request: Request,
    session: AsyncSession,
    current_user: User,
    payload: UpdateMyProfileRequest,
) -> MyProfileResponse:
    user = await session.get(User, current_user.id)
    if user is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="USER_NOT_FOUND",
            message="Không tìm thấy tài khoản người dùng.",
        )

    fields_set = payload.model_fields_set

    if "display_name" in fields_set and payload.display_name is not None:
        user.display_name = payload.display_name
    if "school" in fields_set:
        user.school = payload.school
    if "bio" in fields_set:
        user.bio = payload.bio
    if "default_area" in fields_set:
        user.default_area = payload.default_area

    if "avatar_file_id" in fields_set:
        if payload.avatar_file_id is None:
            user.avatar_file_id = None
        else:
            stored_file = await session.get(StoredFile, payload.avatar_file_id)
            if stored_file is None:
                raise AppException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    code="PROFILE_INVALID_DATA",
                    message="Tệp ảnh đại diện không tồn tại.",
                )
            ensure_owner(
                user,
                stored_file.owner_id,
                message="Bạn không có quyền sử dụng tệp ảnh đại diện này.",
            )
            user.avatar_file_id = stored_file.id

    await session.commit()
    await session.refresh(user)
    return _build_my_profile_response(request, user)


async def get_public_profile(
    request: Request,
    session: AsyncSession,
    user_id: uuid.UUID,
    viewer: User | None,
) -> PublicProfileResponse:
    user = await session.get(User, user_id)
    is_admin_viewer = viewer is not None and viewer.role == UserRole.ADMIN
    if user is None or (user.status == UserStatus.BANNED and not is_admin_viewer):
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="USER_NOT_FOUND",
            message="Không tìm thấy hồ sơ người dùng.",
        )

    review_stmt = select(func.count(Review.id), func.avg(Review.rating)).where(
        Review.seller_id == user.id
    )
    review_count_raw, review_avg_raw = (await session.execute(review_stmt)).one()
    review_count = int(review_count_raw or 0)
    review_average = round(float(review_avg_raw), 1) if review_avg_raw is not None else 0.0

    completed_stmt = select(func.count(PurchaseConfirmation.id)).where(
        PurchaseConfirmation.seller_id == user.id,
        PurchaseConfirmation.status == PurchaseConfirmationStatus.COMPLETED,
    )
    completed_confirmations_count = int((await session.execute(completed_stmt)).scalar_one() or 0)

    products_stmt = (
        select(Product)
        .options(selectinload(Product.images))
        .where(
            Product.seller_id == user.id,
            Product.status == ProductStatus.AVAILABLE,
        )
        .order_by(Product.created_at.desc())
        .limit(_PUBLIC_PROFILE_PRODUCTS_LIMIT)
    )
    public_products = (await session.execute(products_stmt)).scalars().all()

    product_summaries = [
        PublicProfileProductSummary(
            id=product.id,
            title=product.title,
            price_vnd=product.price_vnd,
            condition=product.condition,
            cover_image_url=build_file_content_url(
                request,
                product.images[0].file_id if product.images else None,
            ),
            area=product.area,
            status=product.status,
            created_at=product.created_at,
        )
        for product in public_products
    ]

    return PublicProfileResponse(
        id=user.id,
        display_name=user.display_name,
        avatar_url=build_file_content_url(request, user.avatar_file_id),
        school=user.school,
        school_disclaimer=SCHOOL_DISCLAIMER_TEXT,
        bio=user.bio,
        created_at=user.created_at,
        review_average=review_average,
        review_count=review_count,
        completed_confirmations_count=completed_confirmations_count,
        products=product_summaries,
    )

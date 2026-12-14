from __future__ import annotations

import uuid
from datetime import UTC, datetime

from fastapi import status
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.transactions.schemas import (
    CreatePurchaseConfirmationRequest,
    CreateReviewRequest,
    PendingReviewItem,
    PendingReviewSellerSummary,
    PublicReviewItem,
    PurchaseConfirmationCreatedResponse,
    PurchaseDecisionAction,
    PurchaseDecisionRequest,
    PurchaseDecisionResponse,
    ReviewCreatedResponse,
    SellerReviewsResponse,
)
from app.models.conversation import Conversation
from app.models.product import Product, ProductStatus
from app.models.purchase_confirmation import PurchaseConfirmation, PurchaseConfirmationStatus
from app.models.review import Review
from app.models.user import User, UserStatus
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


async def create_purchase_confirmation(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
    payload: CreatePurchaseConfirmationRequest,
) -> PurchaseConfirmationCreatedResponse:
    """Người mua gửi yêu cầu xác nhận đã giao dịch thành công."""
    product = (
        await session.execute(select(Product).where(Product.id == product_id))
    ).scalar_one_or_none()
    if product is None or product.status in {
        ProductStatus.HIDDEN,
        ProductStatus.BLOCKED,
        ProductStatus.DELETED,
    }:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    if product.seller_id == current_user.id:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="FORBIDDEN",
            message="Người bán không thể tự tạo yêu cầu xác nhận mua hàng.",
        )

    if product.status == ProductStatus.SOLD:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_ALREADY_COMPLETED",
            message="Sản phẩm này đã hoàn tất giao dịch trước đó.",
        )

    conv = (
        await session.execute(
            select(Conversation).where(Conversation.id == payload.conversation_id)
        )
    ).scalar_one_or_none()
    if (
        conv is None
        or conv.product_id != product.id
        or conv.buyer_id != current_user.id
        or conv.seller_id != product.seller_id
    ):
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="TRANSACTION_STATE_INVALID",
            message="Hội thoại không khớp với sản phẩm và người mua hiện tại.",
        )

    completed_exists = (
        await session.execute(
            select(PurchaseConfirmation.id)
            .where(
                PurchaseConfirmation.product_id == product.id,
                PurchaseConfirmation.status == PurchaseConfirmationStatus.COMPLETED,
            )
            .limit(1)
        )
    ).scalar_one_or_none()
    if completed_exists is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_ALREADY_COMPLETED",
            message="Sản phẩm này đã có giao dịch được xác nhận hoàn tất.",
        )

    pending_exists = (
        await session.execute(
            select(PurchaseConfirmation.id)
            .where(
                PurchaseConfirmation.product_id == product.id,
                PurchaseConfirmation.buyer_id == current_user.id,
                PurchaseConfirmation.status == PurchaseConfirmationStatus.PENDING,
            )
            .limit(1)
        )
    ).scalar_one_or_none()
    if pending_exists is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="TRANSACTION_STATE_INVALID",
            message="Bạn đã gửi yêu cầu xác nhận giao dịch đang chờ người bán duyệt.",
        )

    confirmation = PurchaseConfirmation(
        product_id=product.id,
        conversation_id=conv.id,
        buyer_id=current_user.id,
        seller_id=product.seller_id,
        status=PurchaseConfirmationStatus.PENDING,
    )
    session.add(confirmation)
    await session.flush()
    await session.commit()

    return PurchaseConfirmationCreatedResponse(
        id=confirmation.id,
        product_id=confirmation.product_id,
        conversation_id=confirmation.conversation_id,
        buyer_id=confirmation.buyer_id,
        seller_id=confirmation.seller_id,
        status=confirmation.status,
        created_at=_ensure_utc(confirmation.created_at),
    )


async def decide_purchase_confirmation(
    session: AsyncSession,
    current_user: User,
    confirmation_id: uuid.UUID,
    payload: PurchaseDecisionRequest,
) -> PurchaseDecisionResponse:
    """Người bán xác nhận hoặc từ chối yêu cầu giao dịch trong một transaction an toàn đồng thời."""
    confirmation = (
        await session.execute(
            select(PurchaseConfirmation)
            .where(PurchaseConfirmation.id == confirmation_id)
            .with_for_update()
        )
    ).scalar_one_or_none()
    if confirmation is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="CONFIRMATION_NOT_FOUND",
            message="Không tìm thấy yêu cầu xác nhận giao dịch.",
        )

    if confirmation.seller_id != current_user.id:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="FORBIDDEN",
            message="Chỉ người bán của sản phẩm mới có quyền quyết định giao dịch này.",
        )

    if confirmation.status != PurchaseConfirmationStatus.PENDING:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="TRANSACTION_STATE_INVALID",
            message="Yêu cầu xác nhận giao dịch này đã được xử lý trước đó.",
        )

    product = (
        await session.execute(
            select(Product).where(Product.id == confirmation.product_id).with_for_update()
        )
    ).scalar_one_or_none()
    if product is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Không tìm thấy tin đăng.",
        )

    now = datetime.now(UTC)
    if payload.decision == PurchaseDecisionAction.REJECT:
        confirmation.status = PurchaseConfirmationStatus.REJECTED
        confirmation.decided_at = now
        await session.commit()
        return PurchaseDecisionResponse(
            id=confirmation.id,
            status=confirmation.status,
            product_id=product.id,
            product_status=product.status,
            decided_at=now,
        )

    if product.status == ProductStatus.SOLD:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_ALREADY_COMPLETED",
            message="Sản phẩm đã được đánh dấu đã bán trước đó.",
        )
    if product.status != ProductStatus.AVAILABLE:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="TRANSACTION_STATE_INVALID",
            message="Trạng thái sản phẩm hiện tại không cho phép xác nhận hoàn tất.",
        )

    confirmation.status = PurchaseConfirmationStatus.COMPLETED
    confirmation.decided_at = now
    product.status = ProductStatus.SOLD
    product.sold_at = now
    product.updated_at = now

    # Tự động từ chối các yêu cầu đang chờ khác của cùng sản phẩm
    await session.execute(
        update(PurchaseConfirmation)
        .where(
            PurchaseConfirmation.product_id == product.id,
            PurchaseConfirmation.id != confirmation.id,
            PurchaseConfirmation.status == PurchaseConfirmationStatus.PENDING,
        )
        .values(status=PurchaseConfirmationStatus.REJECTED, decided_at=now)
    )

    try:
        await session.commit()
    except IntegrityError as exc:
        await session.rollback()
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_ALREADY_COMPLETED",
            message="Sản phẩm đã có giao dịch hoàn tất bởi một yêu cầu khác.",
        ) from exc

    return PurchaseDecisionResponse(
        id=confirmation.id,
        status=confirmation.status,
        product_id=product.id,
        product_status=product.status,
        decided_at=now,
    )


async def list_pending_reviews(
    session: AsyncSession,
    current_user: User,
    pagination: PaginationQuery,
) -> tuple[list[PendingReviewItem], dict[str, int]]:
    """Liệt kê các giao dịch đã hoàn tất của người mua hiện tại nhưng chưa viết đánh giá."""
    base_filter = (
        PurchaseConfirmation.buyer_id == current_user.id,
        PurchaseConfirmation.status == PurchaseConfirmationStatus.COMPLETED,
        Review.id.is_(None),
    )

    total_items = int(
        (
            await session.execute(
                select(func.count(PurchaseConfirmation.id))
                .select_from(PurchaseConfirmation)
                .outerjoin(Review, Review.transaction_confirmation_id == PurchaseConfirmation.id)
                .where(*base_filter)
            )
        ).scalar_one()
    )

    rows = (
        (
            await session.execute(
                select(PurchaseConfirmation)
                .outerjoin(Review, Review.transaction_confirmation_id == PurchaseConfirmation.id)
                .options(
                    selectinload(PurchaseConfirmation.product),
                    selectinload(PurchaseConfirmation.seller),
                )
                .where(*base_filter)
                .order_by(
                    PurchaseConfirmation.decided_at.desc(), PurchaseConfirmation.created_at.desc()
                )
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        PendingReviewItem(
            confirmation_id=conf.id,
            product_id=conf.product_id,
            product_title=conf.product.title,
            seller=PendingReviewSellerSummary(
                id=conf.seller.id,
                display_name=conf.seller.display_name,
            ),
            completed_at=_ensure_utc(conf.decided_at or conf.created_at),
            can_review=True,
        )
        for conf in rows
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def create_review(
    session: AsyncSession,
    current_user: User,
    confirmation_id: uuid.UUID,
    payload: CreateReviewRequest,
) -> ReviewCreatedResponse:
    """Người mua tạo đánh giá 1-5 sao cho một giao dịch đã hoàn tất (chống trùng)."""
    confirmation = (
        await session.execute(
            select(PurchaseConfirmation).where(PurchaseConfirmation.id == confirmation_id)
        )
    ).scalar_one_or_none()
    if confirmation is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="CONFIRMATION_NOT_FOUND",
            message="Không tìm thấy yêu cầu xác nhận giao dịch.",
        )

    if confirmation.buyer_id != current_user.id:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="FORBIDDEN",
            message="Chỉ người mua trong giao dịch này mới có quyền viết đánh giá.",
        )

    if confirmation.status != PurchaseConfirmationStatus.COMPLETED:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="TRANSACTION_STATE_INVALID",
            message="Chỉ có thể đánh giá sau khi giao dịch được người bán xác nhận hoàn tất.",
        )

    existing = (
        await session.execute(
            select(Review.id).where(Review.transaction_confirmation_id == confirmation.id)
        )
    ).scalar_one_or_none()
    if existing is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="REVIEW_ALREADY_EXISTS",
            message="Bạn đã đánh giá giao dịch này trước đó.",
        )

    review = Review(
        transaction_confirmation_id=confirmation.id,
        seller_id=confirmation.seller_id,
        buyer_id=confirmation.buyer_id,
        product_id=confirmation.product_id,
        rating=payload.rating,
        comment=payload.comment,
    )
    session.add(review)
    try:
        await session.flush()
        await session.commit()
    except IntegrityError as exc:
        await session.rollback()
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="REVIEW_ALREADY_EXISTS",
            message="Bạn đã đánh giá giao dịch này trước đó.",
        ) from exc

    return ReviewCreatedResponse(
        id=review.id,
        confirmation_id=review.transaction_confirmation_id,
        seller_id=review.seller_id,
        buyer_id=review.buyer_id,
        rating=review.rating,
        comment=review.comment,
        created_at=_ensure_utc(review.created_at),
    )


async def list_seller_reviews(
    session: AsyncSession,
    user_id: uuid.UUID,
    pagination: PaginationQuery,
) -> tuple[SellerReviewsResponse, dict[str, int]]:
    """Liệt kê đánh giá công khai và điểm trung bình của người bán."""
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

    avg_val, count_val = (
        await session.execute(
            select(func.avg(Review.rating), func.count(Review.id)).where(
                Review.seller_id == user_id
            )
        )
    ).one()
    average_rating = round(float(avg_val), 1) if avg_val is not None else 0.0
    review_count = int(count_val or 0)

    reviews = (
        (
            await session.execute(
                select(Review)
                .options(selectinload(Review.buyer), selectinload(Review.product))
                .where(Review.seller_id == user_id)
                .order_by(Review.created_at.desc(), Review.id.desc())
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items = [
        PublicReviewItem(
            id=rev.id,
            buyer_display_name=rev.buyer.display_name,
            rating=rev.rating,
            comment=rev.comment,
            product_title=rev.product.title,
            created_at=_ensure_utc(rev.created_at),
        )
        for rev in reviews
    ]
    meta = build_pagination_meta(pagination.page, pagination.page_size, review_count)
    return (
        SellerReviewsResponse(
            average_rating=average_rating,
            review_count=review_count,
            items=items,
        ),
        meta,
    )

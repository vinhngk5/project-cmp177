from __future__ import annotations

import uuid
from typing import TYPE_CHECKING

from sqlalchemy import CheckConstraint, ForeignKey, Index, Integer, Text, Uuid, desc
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, CreatedAtMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.product import Product
    from app.models.purchase_confirmation import PurchaseConfirmation
    from app.models.user import User


class Review(Base, UUIDPrimaryKeyMixin, CreatedAtMixin):
    """Thực thể đánh giá người bán sau xác nhận giao dịch."""

    __tablename__ = "reviews"
    __table_args__ = (
        CheckConstraint("rating >= 1 AND rating <= 5", name="ck_reviews_rating_range"),
        Index("ix_reviews_seller_created_at", "seller_id", desc("created_at")),
    )

    transaction_confirmation_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("purchase_confirmations.id", ondelete="RESTRICT"),
        unique=True,
        nullable=False,
    )
    seller_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    buyer_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("products.id", ondelete="RESTRICT"),
        nullable=False,
    )
    rating: Mapped[int] = mapped_column(Integer, nullable=False)
    comment: Mapped[str | None] = mapped_column(Text, nullable=True)

    transaction_confirmation: Mapped[PurchaseConfirmation] = relationship(back_populates="review")
    seller: Mapped[User] = relationship(
        back_populates="received_reviews",
        foreign_keys=[seller_id],
    )
    buyer: Mapped[User] = relationship(
        back_populates="written_reviews",
        foreign_keys=[buyer_id],
    )
    product: Mapped[Product] = relationship(back_populates="reviews")

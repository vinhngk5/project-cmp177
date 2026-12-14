from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum
from typing import TYPE_CHECKING

from sqlalchemy import CheckConstraint, DateTime, Enum, ForeignKey, Index, Uuid, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, CreatedAtMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.conversation import Conversation
    from app.models.product import Product
    from app.models.review import Review
    from app.models.user import User


class PurchaseConfirmationStatus(StrEnum):
    PENDING = "PENDING"
    COMPLETED = "COMPLETED"
    REJECTED = "REJECTED"


class PurchaseConfirmation(Base, UUIDPrimaryKeyMixin, CreatedAtMixin):
    """Thực thể xác nhận giao dịch hai bên giữa người mua và người bán."""

    __tablename__ = "purchase_confirmations"
    __table_args__ = (
        CheckConstraint(
            "buyer_id <> seller_id",
            name="ck_purchase_confirmations_buyer_not_seller",
        ),
        Index(
            "uq_purchase_confirmations_product_completed",
            "product_id",
            unique=True,
            postgresql_where=text("status = 'COMPLETED'"),
            sqlite_where=text("status = 'COMPLETED'"),
        ),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("products.id", ondelete="RESTRICT"),
        nullable=False,
    )
    conversation_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("conversations.id", ondelete="RESTRICT"),
        nullable=False,
    )
    buyer_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    seller_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    status: Mapped[PurchaseConfirmationStatus] = mapped_column(
        Enum(PurchaseConfirmationStatus, native_enum=False, length=20),
        default=PurchaseConfirmationStatus.PENDING,
        server_default=PurchaseConfirmationStatus.PENDING.value,
        nullable=False,
    )
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    product: Mapped[Product] = relationship(back_populates="purchase_confirmations")
    conversation: Mapped[Conversation] = relationship(back_populates="purchase_confirmations")
    buyer: Mapped[User] = relationship(foreign_keys=[buyer_id])
    seller: Mapped[User] = relationship(foreign_keys=[seller_id])
    review: Mapped[Review | None] = relationship(back_populates="transaction_confirmation")

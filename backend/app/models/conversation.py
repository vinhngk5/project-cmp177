from __future__ import annotations

import uuid
from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    UniqueConstraint,
    Uuid,
    desc,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, TimestampMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.message import Message
    from app.models.product import Product
    from app.models.purchase_confirmation import PurchaseConfirmation
    from app.models.user import User


class Conversation(Base, UUIDPrimaryKeyMixin, TimestampMixin):
    """Thực thể hội thoại giữa người mua và người bán gắn với một sản phẩm."""

    __tablename__ = "conversations"
    __table_args__ = (
        UniqueConstraint("product_id", "buyer_id", name="uq_conversations_product_buyer"),
        CheckConstraint("buyer_id <> seller_id", name="ck_conversations_buyer_not_seller"),
        Index("ix_conversations_buyer_last_message_at", "buyer_id", desc("last_message_at")),
        Index("ix_conversations_seller_last_message_at", "seller_id", desc("last_message_at")),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("products.id", ondelete="RESTRICT"),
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
    last_message_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    buyer_last_read_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    seller_last_read_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    product: Mapped[Product] = relationship(back_populates="conversations")
    buyer: Mapped[User] = relationship(
        back_populates="buyer_conversations",
        foreign_keys=[buyer_id],
    )
    seller: Mapped[User] = relationship(
        back_populates="seller_conversations",
        foreign_keys=[seller_id],
    )
    messages: Mapped[list[Message]] = relationship(
        back_populates="conversation",
        cascade="all, delete-orphan",
    )
    purchase_confirmations: Mapped[list[PurchaseConfirmation]] = relationship(
        back_populates="conversation"
    )

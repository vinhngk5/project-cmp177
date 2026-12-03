from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum
from typing import TYPE_CHECKING

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    Uuid,
    desc,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, TimestampMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.category import Category
    from app.models.conversation import Conversation
    from app.models.product_image import ProductImage
    from app.models.purchase_confirmation import PurchaseConfirmation
    from app.models.review import Review
    from app.models.user import User
    from app.models.wishlist import Wishlist


class ProductCondition(StrEnum):
    NEW = "NEW"
    LIKE_NEW = "LIKE_NEW"
    GOOD = "GOOD"
    FAIR = "FAIR"
    POOR = "POOR"


class ProductStatus(StrEnum):
    AVAILABLE = "AVAILABLE"
    HIDDEN = "HIDDEN"
    SOLD = "SOLD"
    BLOCKED = "BLOCKED"
    DELETED = "DELETED"


class Product(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    """Thực thể tin đăng bán / cho tặng đồ cũ."""

    __tablename__ = "products"
    __table_args__ = (
        CheckConstraint(
            "price_vnd >= 0 AND price_vnd <= 100000000", name="ck_products_price_range"
        ),
        Index("ix_products_status_created_at", "status", desc("created_at")),
        Index(
            "ix_products_status_category_created_at",
            "status",
            "category_id",
            desc("created_at"),
        ),
        Index("ix_products_status_price_vnd", "status", "price_vnd"),
        Index(
            "ix_products_seller_status_created_at",
            "seller_id",
            "status",
            desc("created_at"),
        ),
    )

    seller_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    category_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("categories.id", ondelete="RESTRICT"),
        nullable=False,
    )
    title: Mapped[str] = mapped_column(String(100), nullable=False)
    price_vnd: Mapped[int] = mapped_column(Integer, nullable=False)
    condition: Mapped[ProductCondition] = mapped_column(
        Enum(ProductCondition, native_enum=False, length=20),
        nullable=False,
    )
    description: Mapped[str] = mapped_column(Text, nullable=False)
    area: Mapped[str] = mapped_column(String(60), nullable=False)
    negotiable: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        server_default=text("false"),
        nullable=False,
    )
    status: Mapped[ProductStatus] = mapped_column(
        Enum(ProductStatus, native_enum=False, length=20),
        default=ProductStatus.AVAILABLE,
        server_default=ProductStatus.AVAILABLE.value,
        nullable=False,
    )
    sold_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    blocked_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    seller: Mapped[User] = relationship(back_populates="products")
    category: Mapped[Category] = relationship(back_populates="products")
    images: Mapped[list[ProductImage]] = relationship(
        back_populates="product",
        cascade="all, delete-orphan",
        order_by="ProductImage.sort_order",
    )
    wishlists: Mapped[list[Wishlist]] = relationship(back_populates="product")
    conversations: Mapped[list[Conversation]] = relationship(back_populates="product")
    purchase_confirmations: Mapped[list[PurchaseConfirmation]] = relationship(
        back_populates="product"
    )
    reviews: Mapped[list[Review]] = relationship(back_populates="product")

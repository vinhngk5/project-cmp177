from __future__ import annotations

import uuid
from typing import TYPE_CHECKING

from sqlalchemy import ForeignKey, Index, Uuid, desc
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, CreatedAtMixin

if TYPE_CHECKING:
    from app.models.product import Product
    from app.models.user import User


class Wishlist(Base, CreatedAtMixin):
    """Thực thể lưu tin yêu thích của người dùng (khóa chính kết hợp)."""

    __tablename__ = "wishlists"
    __table_args__ = (Index("ix_wishlists_user_created_at", "user_id", desc("created_at")),)

    user_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        primary_key=True,
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("products.id", ondelete="CASCADE"),
        primary_key=True,
    )

    user: Mapped[User] = relationship(back_populates="wishlists")
    product: Mapped[Product] = relationship(back_populates="wishlists")

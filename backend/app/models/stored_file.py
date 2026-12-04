from __future__ import annotations

import uuid
from typing import TYPE_CHECKING

from sqlalchemy import CheckConstraint, ForeignKey, Integer, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, CreatedAtMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.product_image import ProductImage
    from app.models.user import User


class StoredFile(Base, UUIDPrimaryKeyMixin, CreatedAtMixin):
    """Thực thể metadata của tệp lưu trữ trên storage tự quản lý."""

    __tablename__ = "stored_files"
    __table_args__ = (
        CheckConstraint("size_bytes > 0", name="ck_stored_files_size_bytes_positive"),
    )

    owner_id: Mapped[uuid.UUID] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey("users.id", ondelete="RESTRICT"),
        nullable=False,
    )
    storage_key: Mapped[str] = mapped_column(String(255), unique=True, nullable=False)
    mime_type: Mapped[str] = mapped_column(String(100), nullable=False)
    size_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    checksum: Mapped[str] = mapped_column(String(128), nullable=False)

    owner: Mapped[User] = relationship(
        back_populates="stored_files",
        foreign_keys=[owner_id],
    )
    product_images: Mapped[list[ProductImage]] = relationship(back_populates="file")

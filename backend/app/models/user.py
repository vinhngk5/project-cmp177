from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, DateTime, Enum, ForeignKey, Index, String, Text, Uuid, func, text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base, TimestampMixin, UUIDPrimaryKeyMixin

if TYPE_CHECKING:
    from app.models.admin_audit_log import AdminAuditLog
    from app.models.conversation import Conversation
    from app.models.email_verification_token import EmailVerificationToken
    from app.models.message import Message
    from app.models.password_reset_token import PasswordResetToken
    from app.models.product import Product
    from app.models.refresh_session import RefreshSession
    from app.models.report import Report
    from app.models.review import Review
    from app.models.stored_file import StoredFile
    from app.models.wishlist import Wishlist


class UserRole(StrEnum):
    USER = "USER"
    ADMIN = "ADMIN"


class UserStatus(StrEnum):
    ACTIVE = "ACTIVE"
    BANNED = "BANNED"


class User(Base, UUIDPrimaryKeyMixin, TimestampMixin):
    """Thực thể người dùng hệ thống (Sinh viên / Người bán / Người mua / Admin)."""

    __tablename__ = "users"
    __table_args__ = (
        Index("uq_users_email_lower", func.lower(text("email")), unique=True),
        Index("ix_users_status_created_at", "status", "created_at"),
    )

    display_name: Mapped[str] = mapped_column(String(50), nullable=False)
    email: Mapped[str] = mapped_column(String(255), nullable=False)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    email_verified: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        server_default=text("false"),
        nullable=False,
    )
    role: Mapped[UserRole] = mapped_column(
        Enum(UserRole, native_enum=False, length=20),
        default=UserRole.USER,
        server_default=UserRole.USER.value,
        nullable=False,
    )
    status: Mapped[UserStatus] = mapped_column(
        Enum(UserStatus, native_enum=False, length=20),
        default=UserStatus.ACTIVE,
        server_default=UserStatus.ACTIVE.value,
        nullable=False,
    )
    school: Mapped[str | None] = mapped_column(String(80), nullable=True)
    bio: Mapped[str | None] = mapped_column(String(200), nullable=True)
    default_area: Mapped[str | None] = mapped_column(String(60), nullable=True)
    avatar_file_id: Mapped[uuid.UUID | None] = mapped_column(
        Uuid(as_uuid=True),
        ForeignKey(
            "stored_files.id",
            ondelete="SET NULL",
            use_alter=True,
            name="fk_users_avatar_file_id",
        ),
        nullable=True,
    )
    banned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    ban_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    avatar_file: Mapped[StoredFile | None] = relationship(
        foreign_keys=[avatar_file_id],
    )
    stored_files: Mapped[list[StoredFile]] = relationship(
        back_populates="owner",
        foreign_keys="StoredFile.owner_id",
    )
    products: Mapped[list[Product]] = relationship(back_populates="seller")
    wishlists: Mapped[list[Wishlist]] = relationship(back_populates="user")
    buyer_conversations: Mapped[list[Conversation]] = relationship(
        back_populates="buyer",
        foreign_keys="Conversation.buyer_id",
    )
    seller_conversations: Mapped[list[Conversation]] = relationship(
        back_populates="seller",
        foreign_keys="Conversation.seller_id",
    )
    sent_messages: Mapped[list[Message]] = relationship(back_populates="sender")
    written_reviews: Mapped[list[Review]] = relationship(
        back_populates="buyer",
        foreign_keys="Review.buyer_id",
    )
    received_reviews: Mapped[list[Review]] = relationship(
        back_populates="seller",
        foreign_keys="Review.seller_id",
    )
    submitted_reports: Mapped[list[Report]] = relationship(
        back_populates="reporter",
        foreign_keys="Report.reporter_id",
    )
    admin_audit_logs: Mapped[list[AdminAuditLog]] = relationship(back_populates="admin")
    refresh_sessions: Mapped[list[RefreshSession]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )
    password_reset_tokens: Mapped[list[PasswordResetToken]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )
    email_verification_tokens: Mapped[list[EmailVerificationToken]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
    )

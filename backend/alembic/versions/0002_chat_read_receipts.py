"""Bổ sung mốc thời gian đã đọc của người mua và người bán trong hội thoại

Revision ID: 0002_chat_read_receipts
Revises: 0001_initial_schema
Create Date: 2026-12-14 10:15:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "0002_chat_read_receipts"
down_revision: str | Sequence[str] | None = "0001_initial_schema"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Thêm cột buyer_last_read_at và seller_last_read_at vào bảng conversations."""
    op.add_column(
        "conversations",
        sa.Column("buyer_last_read_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "conversations",
        sa.Column("seller_last_read_at", sa.DateTime(timezone=True), nullable=True),
    )


def downgrade() -> None:
    """Gỡ bỏ cột buyer_last_read_at và seller_last_read_at khỏi bảng conversations."""
    op.drop_column("conversations", "seller_last_read_at")
    op.drop_column("conversations", "buyer_last_read_at")

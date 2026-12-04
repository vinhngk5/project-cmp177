"""Script seed dữ liệu khởi tạo (idempotent) cho MVP:
- 8 danh mục cố định theo SRS mục 15.1 (OQ-11).
- Tài khoản ADMIN mẫu cho môi trường dev/staging (bị chặn ở production).

Cách chạy:
    cd backend
    uv run python -m scripts.seed
"""

from __future__ import annotations

import asyncio
import os
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import db_manager
from app.models.category import Category
from app.models.user import User, UserRole, UserStatus


@dataclass(frozen=True)
class CategorySeed:
    name: str
    icon_key: str
    sort_order: int


INITIAL_CATEGORIES: tuple[CategorySeed, ...] = (
    CategorySeed(name="Sách & giáo trình", icon_key="book", sort_order=1),
    CategorySeed(name="Đồ điện tử & phụ kiện", icon_key="devices", sort_order=2),
    CategorySeed(name="Đồ dùng học tập", icon_key="school", sort_order=3),
    CategorySeed(name="Đồ dùng phòng trọ / ký túc xá", icon_key="home", sort_order=4),
    CategorySeed(name="Quần áo, giày dép & phụ kiện", icon_key="checkroom", sort_order=5),
    CategorySeed(name="Xe đạp, xe điện & phụ tùng", icon_key="pedal_bike", sort_order=6),
    CategorySeed(name="Thể thao & giải trí", icon_key="sports_soccer", sort_order=7),
    CategorySeed(name="Khác", icon_key="category", sort_order=8),
)


async def seed_categories(session: AsyncSession) -> tuple[int, int]:
    """Seed 8 danh mục ban đầu một cách idempotent (không ghi đè bản ghi đã tồn tại)."""
    created = 0
    existing = 0

    for item in INITIAL_CATEGORIES:
        result = await session.execute(select(Category.id).where(Category.name == item.name))
        if result.scalar_one_or_none() is not None:
            existing += 1
            continue

        session.add(
            Category(
                name=item.name,
                icon_key=item.icon_key,
                sort_order=item.sort_order,
                is_active=True,
            )
        )
        created += 1

    return created, existing


async def seed_dev_admin(session: AsyncSession) -> bool:
    """Seed tài khoản ADMIN mẫu ở môi trường không phải production qua biến môi trường.

    Chặn tuyệt đối ở môi trường production và không hardcode mật khẩu trong mã nguồn.
    """
    if settings.app_env == "production":
        return False

    admin_email = os.getenv("SEED_ADMIN_EMAIL", "").strip().lower()
    admin_password_hash = os.getenv("SEED_ADMIN_PASSWORD_HASH", "").strip()
    admin_display_name = os.getenv("SEED_ADMIN_DISPLAY_NAME", "Admin MVP").strip() or "Admin MVP"

    if not admin_email or not admin_password_hash:
        return False

    result = await session.execute(select(User.id).where(func.lower(User.email) == admin_email))
    if result.scalar_one_or_none() is not None:
        return False

    session.add(
        User(
            display_name=admin_display_name,
            email=admin_email,
            password_hash=admin_password_hash,
            email_verified=True,
            role=UserRole.ADMIN,
            status=UserStatus.ACTIVE,
        )
    )
    return True


async def run_seed() -> None:
    db_manager.init_db()
    try:
        async with db_manager.write_session() as session:
            created, existing = await seed_categories(session)
            admin_created = await seed_dev_admin(session)

        print(f"Seed categories hoàn tất: tạo mới={created}, đã tồn tại={existing}.")
        if admin_created:
            print("Đã tạo tài khoản ADMIN dev.")
        elif settings.app_env == "production":
            print("Bỏ qua seed ADMIN dev ở môi trường production.")
        else:
            print(
                "Bỏ qua seed ADMIN dev (chưa thiết lập SEED_ADMIN_EMAIL/SEED_ADMIN_PASSWORD_HASH "
                "hoặc tài khoản đã tồn tại)."
            )
    finally:
        await db_manager.close()


if __name__ == "__main__":
    asyncio.run(run_seed())

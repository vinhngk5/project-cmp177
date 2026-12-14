from __future__ import annotations

import argparse
import asyncio
import os
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.database import db_manager
from app.core.security import hash_password
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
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


async def seed_sample_products(session: AsyncSession) -> int:
    """Seed vài sản phẩm mẫu cho môi trường dev/demo (idempotent, chặn ở production)."""
    if settings.app_env == "production":
        return 0

    seller_email = "demo.seller@student.local"
    seller = (
        await session.execute(select(User).where(func.lower(User.email) == seller_email))
    ).scalar_one_or_none()
    if seller is None:
        seller = User(
            display_name="Sinh viên Demo",
            email=seller_email,
            password_hash=hash_password("DemoPass123"),
            email_verified=True,
            role=UserRole.USER,
            status=UserStatus.ACTIVE,
            school="Đại học Bách Khoa",
            default_area="Khu vực Thủ Đức",
        )
        session.add(seller)
        await session.flush()

    categories_result = await session.execute(select(Category))
    category_by_name = {cat.name: cat for cat in categories_result.scalars().all()}

    samples = [
        (
            "Sách & giáo trình",
            "Giáo trình Giải tích 1 (bản mới)",
            45_000,
            ProductCondition.GOOD,
            "Sách còn sạch đẹp, có ghi chú nhẹ bằng bút chì vài chương đầu.",
            "Khu vực Thủ Đức",
            True,
        ),
        (
            "Đồ điện tử & phụ kiện",
            "Chuột không dây Logitech M331 còn bảo hành",
            180_000,
            ProductCondition.LIKE_NEW,
            "Dùng ít, bấm êm không ồn, tặng kèm pin AA mới.",
            "Quận 10",
            True,
        ),
        (
            "Đồ dùng học tập",
            "Máy tính Casio fx-580VN X chính hãng",
            420_000,
            ProductCondition.GOOD,
            "Hoạt động hoàn hảo, đầy đủ nắp trượt, phù hợp thi đại học.",
            "Khu vực Thủ Đức",
            False,
        ),
        (
            "Đồ dùng phòng trọ / ký túc xá",
            "Đèn bàn học chống cận tặng kèm bóng LED",
            0,
            ProductCondition.FAIR,
            "Cho tặng lại bạn sinh viên năm nhất, đèn vẫn sáng ổn định.",
            "Làng Đại Học",
            False,
        ),
    ]

    created = 0
    for cat_name, title, price_vnd, condition, description, area, negotiable in samples:
        category = category_by_name.get(cat_name)
        if category is None:
            continue
        exists = (
            await session.execute(
                select(Product.id).where(Product.seller_id == seller.id, Product.title == title)
            )
        ).scalar_one_or_none()
        if exists is not None:
            continue
        session.add(
            Product(
                seller_id=seller.id,
                category_id=category.id,
                title=title,
                price_vnd=price_vnd,
                condition=condition,
                description=description,
                area=area,
                negotiable=negotiable,
                status=ProductStatus.AVAILABLE,
            )
        )
        created += 1

    return created


async def run_seed(*, with_sample_products: bool = False) -> None:
    db_manager.init_db()
    try:
        async with db_manager.write_session() as session:
            created, existing = await seed_categories(session)
            admin_created = await seed_dev_admin(session)
            sample_created = await seed_sample_products(session) if with_sample_products else 0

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
        if with_sample_products:
            print(f"Seed sản phẩm mẫu hoàn tất: tạo mới={sample_created}.")
    finally:
        await db_manager.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Seed dữ liệu khởi tạo cho cơ sở dữ liệu.")
    parser.add_argument(
        "--with-sample-products",
        action="store_true",
        help="Tạo thêm sản phẩm mẫu phục vụ kiểm thử giao diện (chỉ chạy ở môi trường dev).",
    )
    args = parser.parse_args()
    asyncio.run(run_seed(with_sample_products=bool(args.with_sample_products)))

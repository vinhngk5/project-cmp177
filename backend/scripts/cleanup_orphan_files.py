from __future__ import annotations

import argparse
import asyncio
from datetime import UTC, datetime, timedelta

from sqlalchemy import exists, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import db_manager
from app.models.product_image import ProductImage
from app.models.stored_file import StoredFile
from app.models.user import User
from app.shared.storage import StorageAdapter, get_storage_adapter


async def cleanup_orphan_files(
    session: AsyncSession,
    storage: StorageAdapter,
    *,
    max_age_hours: int = 24,
    dry_run: bool = False,
) -> int:
    """Xóa các tệp tạm quá hạn chưa được gắn vào sản phẩm hoặc ảnh đại diện người dùng."""
    cutoff = datetime.now(UTC) - timedelta(hours=max_age_hours)
    attached_to_product = exists(select(1).where(ProductImage.file_id == StoredFile.id))
    attached_to_avatar = exists(select(1).where(User.avatar_file_id == StoredFile.id))

    stmt = (
        select(StoredFile)
        .where(
            StoredFile.created_at < cutoff,
            ~attached_to_product,
            ~attached_to_avatar,
        )
        .order_by(StoredFile.created_at.asc())
    )
    orphans = list((await session.execute(stmt)).scalars().all())

    if dry_run or not orphans:
        return len(orphans)

    for stored in orphans:
        await storage.delete(stored.storage_key)
        await session.delete(stored)
    await session.commit()
    return len(orphans)


async def run_cleanup(*, max_age_hours: int, dry_run: bool) -> None:
    db_manager.init_db()
    storage = get_storage_adapter()
    try:
        async with db_manager.write_session() as session:
            count = await cleanup_orphan_files(
                session=session,
                storage=storage,
                max_age_hours=max_age_hours,
                dry_run=dry_run,
            )
        if dry_run:
            print(f"[DRY-RUN] Tìm thấy {count} tệp mồ côi quá {max_age_hours} giờ.")
        else:
            print(f"Đã dọn sạch {count} tệp mồ côi quá {max_age_hours} giờ.")
    finally:
        await db_manager.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Dọn dẹp các tệp ảnh mồ côi chưa gắn vào sản phẩm hoặc hồ sơ người dùng."
    )
    parser.add_argument(
        "--max-age-hours",
        type=int,
        default=24,
        help="Tuổi tối thiểu của tệp tạm (tính bằng giờ) trước khi bị xóa (mặc định: 24).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Chỉ thống kê số lượng tệp mồ côi mà không xóa thật.",
    )
    args = parser.parse_args()
    asyncio.run(
        run_cleanup(
            max_age_hours=max(1, int(args.max_age_hours)),
            dry_run=bool(args.dry_run),
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

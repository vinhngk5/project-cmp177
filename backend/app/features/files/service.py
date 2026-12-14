from __future__ import annotations

import asyncio
import io
import uuid
from datetime import UTC, datetime
from pathlib import Path

from fastapi import UploadFile, status
from PIL import Image, UnidentifiedImageError
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.features.files.schemas import FileDeleteResponse, ImagePurpose, UploadedImageResponse
from app.models.product_image import ProductImage
from app.models.stored_file import StoredFile
from app.models.user import User
from app.shared.exceptions import AppException
from app.shared.permissions import ensure_owner
from app.shared.storage import StorageAdapter

MAX_PRODUCT_IMAGE_BYTES = 5 * 1024 * 1024
MAX_AVATAR_IMAGE_BYTES = 2 * 1024 * 1024
MAX_AVATAR_DIMENSION = 1024

_FORMAT_TO_MIME_AND_EXT: dict[str, tuple[str, str]] = {
    "JPEG": ("image/jpeg", "jpg"),
    "PNG": ("image/png", "png"),
    "WEBP": ("image/webp", "webp"),
}


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _inspect_image_sync(raw_bytes: bytes) -> tuple[str, str, int, int]:
    """Đọc định dạng ảnh thực sự từ magic bytes và kích thước ảnh bằng Pillow."""
    try:
        with Image.open(io.BytesIO(raw_bytes)) as img:
            img.verify()
        with Image.open(io.BytesIO(raw_bytes)) as img:
            fmt = (img.format or "").upper()
            width, height = img.size
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="FILE_INVALID",
            message="Tệp tải lên không phải ảnh JPG, PNG hoặc WebP hợp lệ.",
        ) from exc

    mapping = _FORMAT_TO_MIME_AND_EXT.get(fmt)
    if mapping is None:
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="FILE_INVALID",
            message="Chỉ hỗ trợ định dạng ảnh JPG, PNG hoặc WebP.",
        )
    mime_type, ext = mapping
    return mime_type, ext, width, height


async def upload_image(
    session: AsyncSession,
    storage: StorageAdapter,
    current_user: User,
    upload: UploadFile,
    purpose: ImagePurpose = ImagePurpose.PRODUCT,
) -> UploadedImageResponse:
    """Xác thực kích thước, định dạng thực của ảnh và lưu vào storage cục bộ."""
    max_bytes = (
        MAX_AVATAR_IMAGE_BYTES if purpose == ImagePurpose.AVATAR else MAX_PRODUCT_IMAGE_BYTES
    )
    # Đọc tối đa max_bytes + 1 byte để phát hiện vượt dung lượng sớm
    raw_bytes = await upload.read(max_bytes + 1)
    if len(raw_bytes) == 0:
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="FILE_INVALID",
            message="Tệp tải lên bị rỗng.",
        )
    if len(raw_bytes) > max_bytes:
        limit_mb = max_bytes // (1024 * 1024)
        raise AppException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            code="FILE_TOO_LARGE",
            message=f"Dung lượng ảnh vượt quá giới hạn tối đa {limit_mb} MB.",
        )

    mime_type, ext, width, height = await asyncio.to_thread(_inspect_image_sync, raw_bytes)

    if purpose == ImagePurpose.AVATAR and (
        width > MAX_AVATAR_DIMENSION or height > MAX_AVATAR_DIMENSION
    ):
        raise AppException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            code="FILE_INVALID",
            message=f"Ảnh đại diện không được vượt quá {MAX_AVATAR_DIMENSION}x{MAX_AVATAR_DIMENSION} pixel.",
        )

    stored_info = await storage.save_bytes(raw_bytes, ext)
    stored_file = StoredFile(
        owner_id=current_user.id,
        storage_key=stored_info.storage_key,
        mime_type=mime_type,
        size_bytes=stored_info.size_bytes,
        checksum=stored_info.checksum,
    )
    session.add(stored_file)
    await session.flush()
    await session.commit()

    safe_name = Path(upload.filename or f"image.{ext}").name
    return UploadedImageResponse(
        id=stored_file.id,
        file_name=safe_name,
        mime_type=stored_file.mime_type,
        size_bytes=stored_file.size_bytes,
        width=width,
        height=height,
        status="TEMPORARY",
        created_at=_ensure_utc(stored_file.created_at),
    )


async def delete_temporary_file(
    session: AsyncSession,
    storage: StorageAdapter,
    current_user: User,
    file_id: uuid.UUID,
) -> FileDeleteResponse:
    """Xóa tệp tạm thuộc quyền sở hữu của người dùng khi chưa gắn vào tin đăng hoặc hồ sơ."""
    stored_file = (
        await session.execute(select(StoredFile).where(StoredFile.id == file_id))
    ).scalar_one_or_none()
    if stored_file is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="FILE_NOT_FOUND",
            message="Không tìm thấy tệp.",
        )

    ensure_owner(
        current_user,
        stored_file.owner_id,
        code="FILE_FORBIDDEN",
        message="Bạn không có quyền xóa tệp này.",
    )

    attached_product = (
        await session.execute(
            select(ProductImage.id).where(ProductImage.file_id == file_id).limit(1)
        )
    ).scalar_one_or_none()
    attached_avatar = (
        await session.execute(select(User.id).where(User.avatar_file_id == file_id).limit(1))
    ).scalar_one_or_none()
    if attached_product is not None or attached_avatar is not None:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="FILE_ALREADY_ATTACHED",
            message="Tệp đang được gắn với tin đăng hoặc ảnh đại diện nên không thể xóa.",
        )

    storage_key = stored_file.storage_key
    await session.delete(stored_file)
    await session.commit()
    await storage.delete(storage_key)

    return FileDeleteResponse(file_id=file_id, deleted=True)


async def load_file_content(
    session: AsyncSession,
    storage: StorageAdapter,
    file_id: uuid.UUID,
) -> tuple[bytes, str, str]:
    """Đọc nội dung nhị phân của tệp kèm MIME type và ETag để stream qua FastAPI."""
    stored_file = (
        await session.execute(select(StoredFile).where(StoredFile.id == file_id))
    ).scalar_one_or_none()
    if stored_file is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="FILE_NOT_FOUND",
            message="Không tìm thấy tệp.",
        )

    content = await storage.read_bytes(stored_file.storage_key)
    if content is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="FILE_NOT_FOUND",
            message="Nội dung tệp không còn tồn tại trên bộ lưu trữ.",
        )

    etag = f'"{stored_file.checksum}"'
    return content, stored_file.mime_type, etag

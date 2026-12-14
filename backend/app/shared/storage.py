from __future__ import annotations

import asyncio
import hashlib
import uuid
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Protocol

from app.core.config import settings


@dataclass(frozen=True)
class StoredObjectInfo:
    storage_key: str
    size_bytes: int
    checksum: str


class StorageAdapter(Protocol):
    async def save_bytes(self, content: bytes, extension: str) -> StoredObjectInfo: ...

    async def read_bytes(self, storage_key: str) -> bytes | None: ...

    async def delete(self, storage_key: str) -> None: ...


class LocalStorageAdapter:
    """Bộ điều hợp lưu trữ tệp trên đĩa cục bộ với bảo vệ path traversal."""

    def __init__(self, base_dir: Path | None = None) -> None:
        self._base_dir = (base_dir or settings.storage_local_dir).resolve()

    def _resolve_safe_path(self, storage_key: str) -> Path:
        candidate = (self._base_dir / storage_key).resolve()
        if not candidate.is_relative_to(self._base_dir):
            raise ValueError("Khóa lưu trữ không hợp lệ.")
        return candidate

    def _write_sync(self, content: bytes, extension: str) -> StoredObjectInfo:
        now = datetime.now(UTC)
        clean_ext = extension.lstrip(".").lower()
        storage_key = f"{now:%Y/%m}/{uuid.uuid4().hex}.{clean_ext}"
        target = self._resolve_safe_path(storage_key)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
        checksum = hashlib.sha256(content).hexdigest()
        return StoredObjectInfo(
            storage_key=storage_key,
            size_bytes=len(content),
            checksum=checksum,
        )

    def _read_sync(self, storage_key: str) -> bytes | None:
        target = self._resolve_safe_path(storage_key)
        if not target.is_file():
            return None
        return target.read_bytes()

    def _delete_sync(self, storage_key: str) -> None:
        target = self._resolve_safe_path(storage_key)
        if target.is_file():
            target.unlink()

    async def save_bytes(self, content: bytes, extension: str) -> StoredObjectInfo:
        return await asyncio.to_thread(self._write_sync, content, extension)

    async def read_bytes(self, storage_key: str) -> bytes | None:
        return await asyncio.to_thread(self._read_sync, storage_key)

    async def delete(self, storage_key: str) -> None:
        await asyncio.to_thread(self._delete_sync, storage_key)


def get_storage_adapter() -> StorageAdapter:
    return LocalStorageAdapter(settings.storage_local_dir)

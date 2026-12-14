from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel


class ImagePurpose(StrEnum):
    PRODUCT = "product"
    AVATAR = "avatar"


class UploadedImageResponse(BaseModel):
    id: uuid.UUID
    file_name: str
    mime_type: str
    size_bytes: int
    width: int
    height: int
    status: str = "TEMPORARY"
    created_at: datetime


class FileDeleteResponse(BaseModel):
    file_id: uuid.UUID
    deleted: bool = True

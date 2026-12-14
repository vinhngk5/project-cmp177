from __future__ import annotations

import uuid

from fastapi import Request


def build_file_content_url(request: Request, file_id: uuid.UUID | None) -> str | None:
    """Tạo URL đầy đủ để tải nội dung tệp thông qua FastAPI."""
    if file_id is None:
        return None
    base_url = str(request.base_url).rstrip("/")
    return f"{base_url}/api/v1/files/{file_id}/content"

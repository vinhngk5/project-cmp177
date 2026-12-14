from __future__ import annotations

import uuid
from typing import Annotated

import redis.asyncio as redis_async
from fastapi import APIRouter, Depends, File, Form, Query, Request, Response, UploadFile, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.core.redis import get_redis_client
from app.features.files.schemas import FileDeleteResponse, ImagePurpose, UploadedImageResponse
from app.features.files.service import delete_temporary_file, load_file_content, upload_image
from app.models.user import User
from app.shared.dependencies import get_current_active_user
from app.shared.rate_limit import enforce_file_upload_rate_limit
from app.shared.responses import SuccessResponse, build_success_response
from app.shared.storage import StorageAdapter, get_storage_adapter

router = APIRouter(prefix="/files", tags=["files"])


@router.post(
    "/images",
    response_model=SuccessResponse[UploadedImageResponse],
    status_code=status.HTTP_201_CREATED,
)
async def post_upload_image(
    request: Request,
    file: Annotated[UploadFile, File(...)],
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
    redis: Annotated[redis_async.Redis, Depends(get_redis_client)],
    storage: Annotated[StorageAdapter, Depends(get_storage_adapter)],
    purpose_form: Annotated[ImagePurpose | None, Form(alias="purpose")] = None,
    purpose_query: Annotated[ImagePurpose | None, Query(alias="purpose")] = None,
) -> SuccessResponse[UploadedImageResponse]:
    await enforce_file_upload_rate_limit(redis, current_user.id)
    resolved_purpose = purpose_form or purpose_query or ImagePurpose.PRODUCT
    data = await upload_image(
        session=session,
        storage=storage,
        current_user=current_user,
        upload=file,
        purpose=resolved_purpose,
    )
    return build_success_response(data=data, request=request)


@router.delete(
    "/{file_id}",
    response_model=SuccessResponse[FileDeleteResponse],
)
async def delete_file(
    file_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
    storage: Annotated[StorageAdapter, Depends(get_storage_adapter)],
) -> SuccessResponse[FileDeleteResponse]:
    data = await delete_temporary_file(
        session=session,
        storage=storage,
        current_user=current_user,
        file_id=file_id,
    )
    return build_success_response(data=data, request=request)


@router.get("/{file_id}/content")
async def get_file_content(
    file_id: uuid.UUID,
    session: Annotated[AsyncSession, Depends(get_read_session)],
    storage: Annotated[StorageAdapter, Depends(get_storage_adapter)],
) -> Response:
    content, mime_type, etag = await load_file_content(
        session=session,
        storage=storage,
        file_id=file_id,
    )
    return Response(
        content=content,
        media_type=mime_type,
        headers={
            "Cache-Control": "public, max-age=86400",
            "ETag": etag,
            "X-Content-Type-Options": "nosniff",
        },
    )

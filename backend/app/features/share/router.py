from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session
from app.features.share.schemas import ShareMetadataResponse
from app.features.share.service import get_product_share_metadata
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["share"])


@router.get(
    "/products/{product_id}/share-metadata",
    response_model=SuccessResponse[ShareMetadataResponse],
)
async def get_share_metadata(
    product_id: uuid.UUID,
    request: Request,
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[ShareMetadataResponse]:
    data = await get_product_share_metadata(session=session, product_id=product_id)
    return build_success_response(data=data, request=request)

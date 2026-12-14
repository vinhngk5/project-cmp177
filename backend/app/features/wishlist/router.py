from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.features.wishlist.schemas import (
    WishlistAddResponse,
    WishlistItemResponse,
    WishlistRemoveResponse,
)
from app.features.wishlist.service import add_to_wishlist, list_wishlist, remove_from_wishlist
from app.models.user import User
from app.shared.dependencies import get_current_active_user
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(prefix="/me/wishlist", tags=["wishlist"])


@router.get("", response_model=SuccessResponse[list[WishlistItemResponse]])
async def get_my_wishlist(
    request: Request,
    pagination: PaginationDep,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[WishlistItemResponse]]:
    items, meta = await list_wishlist(
        session=session,
        request=request,
        current_user=current_user,
        pagination=pagination,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.put("/{product_id}", response_model=SuccessResponse[WishlistAddResponse])
async def put_wishlist_item(
    product_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[WishlistAddResponse]:
    data = await add_to_wishlist(
        session=session,
        current_user=current_user,
        product_id=product_id,
    )
    return build_success_response(data=data, request=request)


@router.delete("/{product_id}", response_model=SuccessResponse[WishlistRemoveResponse])
async def delete_wishlist_item(
    product_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[WishlistRemoveResponse]:
    data = await remove_from_wishlist(
        session=session,
        current_user=current_user,
        product_id=product_id,
    )
    return build_success_response(data=data, request=request)

from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session
from app.features.products.read_service import (
    get_product_detail,
    list_active_categories,
    list_public_products,
    list_seller_public_products,
)
from app.features.products.schemas import (
    CategoryItem,
    ProductDetailResponse,
    ProductListItem,
    ProductSortOption,
    SellerPublicProductItem,
)
from app.models.product import ProductCondition
from app.models.user import User
from app.shared.dependencies import get_optional_user
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["products"])


@router.get("/categories", response_model=SuccessResponse[list[CategoryItem]])
async def get_categories(
    request: Request,
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[CategoryItem]]:
    categories = await list_active_categories(session)
    return build_success_response(data=categories, request=request)


@router.get("/products", response_model=SuccessResponse[list[ProductListItem]])
async def get_products(
    request: Request,
    pagination: PaginationDep,
    session: Annotated[AsyncSession, Depends(get_read_session)],
    q: Annotated[str | None, Query(min_length=1, max_length=100)] = None,
    category_id: Annotated[uuid.UUID | None, Query()] = None,
    condition: Annotated[ProductCondition | None, Query()] = None,
    min_price: Annotated[int | None, Query(ge=0, le=100_000_000)] = None,
    max_price: Annotated[int | None, Query(ge=0, le=100_000_000)] = None,
    sort: Annotated[ProductSortOption, Query()] = ProductSortOption.CREATED_DESC,
) -> SuccessResponse[list[ProductListItem]]:
    items, meta = await list_public_products(
        session=session,
        request=request,
        pagination=pagination,
        q=q,
        category_id=category_id,
        condition=condition,
        min_price=min_price,
        max_price=max_price,
        sort=sort,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.get("/products/{product_id}", response_model=SuccessResponse[ProductDetailResponse])
async def get_product_by_id(
    product_id: uuid.UUID,
    request: Request,
    session: Annotated[AsyncSession, Depends(get_read_session)],
    viewer: Annotated[User | None, Depends(get_optional_user)],
) -> SuccessResponse[ProductDetailResponse]:
    detail = await get_product_detail(
        session=session,
        request=request,
        product_id=product_id,
        viewer=viewer,
    )
    return build_success_response(data=detail, request=request)


@router.get(
    "/users/{user_id}/products",
    response_model=SuccessResponse[list[SellerPublicProductItem]],
)
async def get_user_public_products(
    user_id: uuid.UUID,
    request: Request,
    pagination: PaginationDep,
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[SellerPublicProductItem]]:
    items, meta = await list_seller_public_products(
        session=session,
        request=request,
        user_id=user_id,
        pagination=pagination,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)

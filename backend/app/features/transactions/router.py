from __future__ import annotations

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.features.transactions.schemas import (
    CreatePurchaseConfirmationRequest,
    CreateReviewRequest,
    PendingReviewItem,
    PurchaseConfirmationCreatedResponse,
    PurchaseDecisionRequest,
    PurchaseDecisionResponse,
    ReviewCreatedResponse,
    SellerReviewsResponse,
)
from app.features.transactions.service import (
    create_purchase_confirmation,
    create_review,
    decide_purchase_confirmation,
    list_pending_reviews,
    list_seller_reviews,
)
from app.models.user import User
from app.shared.dependencies import get_current_active_user
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["transactions"])


@router.post(
    "/products/{product_id}/purchase-confirmations",
    response_model=SuccessResponse[PurchaseConfirmationCreatedResponse],
    status_code=status.HTTP_201_CREATED,
)
async def post_purchase_confirmation(
    product_id: uuid.UUID,
    payload: CreatePurchaseConfirmationRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[PurchaseConfirmationCreatedResponse]:
    data = await create_purchase_confirmation(
        session=session,
        current_user=current_user,
        product_id=product_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.post(
    "/purchase-confirmations/{confirmation_id}/decision",
    response_model=SuccessResponse[PurchaseDecisionResponse],
)
async def post_purchase_confirmation_decision(
    confirmation_id: uuid.UUID,
    payload: PurchaseDecisionRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[PurchaseDecisionResponse]:
    data = await decide_purchase_confirmation(
        session=session,
        current_user=current_user,
        confirmation_id=confirmation_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.get("/me/pending-reviews", response_model=SuccessResponse[list[PendingReviewItem]])
async def get_my_pending_reviews(
    request: Request,
    pagination: PaginationDep,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[PendingReviewItem]]:
    items, meta = await list_pending_reviews(
        session=session,
        current_user=current_user,
        pagination=pagination,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.post(
    "/purchase-confirmations/{confirmation_id}/review",
    response_model=SuccessResponse[ReviewCreatedResponse],
    status_code=status.HTTP_201_CREATED,
)
async def post_review(
    confirmation_id: uuid.UUID,
    payload: CreateReviewRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[ReviewCreatedResponse]:
    data = await create_review(
        session=session,
        current_user=current_user,
        confirmation_id=confirmation_id,
        payload=payload,
    )
    return build_success_response(data=data, request=request)


@router.get("/users/{user_id}/reviews", response_model=SuccessResponse[SellerReviewsResponse])
async def get_user_reviews(
    user_id: uuid.UUID,
    request: Request,
    pagination: PaginationDep,
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[SellerReviewsResponse]:
    data, meta = await list_seller_reviews(
        session=session,
        user_id=user_id,
        pagination=pagination,
    )
    return build_success_response(data=data, request=request, extra_meta=meta)

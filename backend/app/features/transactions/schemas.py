from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel, Field, field_validator

from app.models.product import ProductStatus
from app.models.purchase_confirmation import PurchaseConfirmationStatus


class PurchaseDecisionAction(StrEnum):
    CONFIRM = "CONFIRM"
    REJECT = "REJECT"


class CreatePurchaseConfirmationRequest(BaseModel):
    conversation_id: uuid.UUID
    buyer_note: str | None = Field(default=None, max_length=500)


class PurchaseConfirmationCreatedResponse(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    conversation_id: uuid.UUID
    buyer_id: uuid.UUID
    seller_id: uuid.UUID
    status: PurchaseConfirmationStatus
    created_at: datetime


class PurchaseDecisionRequest(BaseModel):
    decision: PurchaseDecisionAction
    note: str | None = Field(default=None, max_length=500)


class PurchaseDecisionResponse(BaseModel):
    id: uuid.UUID
    status: PurchaseConfirmationStatus
    product_id: uuid.UUID
    product_status: ProductStatus
    decided_at: datetime


class PendingReviewSellerSummary(BaseModel):
    id: uuid.UUID
    display_name: str


class PendingReviewItem(BaseModel):
    confirmation_id: uuid.UUID
    product_id: uuid.UUID
    product_title: str
    seller: PendingReviewSellerSummary
    completed_at: datetime
    can_review: bool = True


class CreateReviewRequest(BaseModel):
    rating: int = Field(ge=1, le=5)
    comment: str | None = Field(default=None, max_length=500)

    @field_validator("comment", mode="before")
    @classmethod
    def _strip_comment(cls, value: object) -> object:
        if isinstance(value, str):
            stripped = value.strip()
            return stripped or None
        return value


class ReviewCreatedResponse(BaseModel):
    id: uuid.UUID
    confirmation_id: uuid.UUID
    seller_id: uuid.UUID
    buyer_id: uuid.UUID
    rating: int
    comment: str | None
    created_at: datetime


class PublicReviewItem(BaseModel):
    id: uuid.UUID
    buyer_display_name: str
    rating: int
    comment: str | None
    product_title: str
    created_at: datetime


class SellerReviewsResponse(BaseModel):
    average_rating: float
    review_count: int
    items: list[PublicReviewItem]

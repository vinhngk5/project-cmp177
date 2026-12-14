from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel, Field, field_validator, model_validator

from app.models.report import ReportStatus


class ReportReason(StrEnum):
    PROHIBITED = "PROHIBITED"
    SCAM = "SCAM"
    FAKE = "FAKE"
    MISLEADING = "MISLEADING"
    INAPPROPRIATE = "INAPPROPRIATE"
    WRONG_CATEGORY = "WRONG_CATEGORY"
    SPAM = "SPAM"
    OTHER = "OTHER"


class CreateProductReportRequest(BaseModel):
    product_id: uuid.UUID
    reason: ReportReason
    description: str | None = Field(default=None, max_length=500)

    @field_validator("description", mode="before")
    @classmethod
    def _strip_description(cls, value: object) -> object:
        if isinstance(value, str):
            stripped = value.strip()
            return stripped or None
        return value

    @model_validator(mode="after")
    def _validate_other_reason(self) -> CreateProductReportRequest:
        if self.reason == ReportReason.OTHER and (
            self.description is None or len(self.description) < 10
        ):
            raise ValueError("Khi chọn lý do OTHER, vui lòng nhập mô tả tối thiểu 10 ký tự.")
        return self


class ReportCreatedResponse(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    reason: str
    status: ReportStatus
    created_at: datetime


class MyReportListItem(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    product_title_snapshot: str
    reason: str
    status: ReportStatus
    created_at: datetime
    resolved_at: datetime | None


class MyReportDetailResponse(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    reason: str
    description: str | None
    status: ReportStatus
    created_at: datetime
    resolution_note: str | None

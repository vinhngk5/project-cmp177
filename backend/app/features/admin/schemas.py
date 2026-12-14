from __future__ import annotations

import uuid
from datetime import datetime
from enum import StrEnum
from typing import Any

from pydantic import BaseModel, Field, field_validator

from app.models.product import ProductStatus
from app.models.report import ReportStatus, ReportTargetType
from app.models.user import UserStatus


class AdminResolveAction(StrEnum):
    REJECT_REPORT = "REJECT_REPORT"
    REMOVE_PRODUCT = "REMOVE_PRODUCT"
    REMOVE_PRODUCT_AND_BAN_OWNER = "REMOVE_PRODUCT_AND_BAN_OWNER"


class AdminReportListItem(BaseModel):
    id: uuid.UUID
    target_type: ReportTargetType
    target_id: uuid.UUID
    reason: str
    status: ReportStatus
    created_at: datetime


class AdminReporterSummary(BaseModel):
    display_name: str
    joined_at: datetime


class AdminTargetSummary(BaseModel):
    type: ReportTargetType
    id: uuid.UUID
    status: str


class AdminReportDetailResponse(BaseModel):
    id: uuid.UUID
    reporter: AdminReporterSummary
    target: AdminTargetSummary
    snapshot: dict[str, Any]
    reason: str
    description: str | None
    status: ReportStatus


class AdminResolveReportRequest(BaseModel):
    action: AdminResolveAction
    note: str = Field(min_length=5, max_length=1000)

    @field_validator("note", mode="before")
    @classmethod
    def _strip_note(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value


class AdminResolveReportResponse(BaseModel):
    report_id: uuid.UUID
    report_status: ReportStatus
    action: AdminResolveAction
    product_status: ProductStatus
    owner_status: UserStatus
    resolved_at: datetime


class AdminBanUserRequest(BaseModel):
    reason: str = Field(min_length=5, max_length=1000)

    @field_validator("reason", mode="before")
    @classmethod
    def _strip_reason(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value


class AdminBanUserResponse(BaseModel):
    user_id: uuid.UUID
    status: UserStatus
    ban_reason: str
    banned_at: datetime


class AdminRestoreProductRequest(BaseModel):
    note: str | None = Field(default=None, max_length=1000)


class AdminRestoreProductResponse(BaseModel):
    product_id: uuid.UUID
    status: ProductStatus
    restored_at: datetime

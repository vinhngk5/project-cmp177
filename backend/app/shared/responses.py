from __future__ import annotations

from typing import Any

from fastapi import Request
from pydantic import BaseModel, Field


class ErrorDetail(BaseModel):
    field: str
    issue: str


class ErrorBody(BaseModel):
    code: str
    message: str
    details: list[ErrorDetail] = Field(default_factory=list)


class SuccessResponse[T](BaseModel):
    data: T
    meta: dict[str, Any] = Field(default_factory=dict)


class ErrorResponse(BaseModel):
    error: ErrorBody
    meta: dict[str, Any] = Field(default_factory=dict)


def get_request_id(request: Request | None) -> str | None:
    if request is None:
        return None
    request_id = getattr(request.state, "request_id", None)
    return request_id if isinstance(request_id, str) and request_id else None


def build_meta(
    request: Request | None = None,
    extra_meta: dict[str, Any] | None = None,
) -> dict[str, Any]:
    meta: dict[str, Any] = {}
    if extra_meta:
        meta.update(extra_meta)
    request_id = get_request_id(request)
    if request_id is not None:
        meta["request_id"] = request_id
    return meta


def build_success_response[T](
    data: T,
    request: Request | None = None,
    extra_meta: dict[str, Any] | None = None,
) -> SuccessResponse[T]:
    return SuccessResponse(
        data=data,
        meta=build_meta(request=request, extra_meta=extra_meta),
    )


def build_error_response(
    code: str,
    message: str,
    request: Request | None = None,
    details: list[ErrorDetail] | None = None,
) -> ErrorResponse:
    return ErrorResponse(
        error=ErrorBody(
            code=code,
            message=message,
            details=details or [],
        ),
        meta=build_meta(request=request),
    )

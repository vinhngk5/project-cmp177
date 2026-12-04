from __future__ import annotations

from fastapi import APIRouter, Request
from pydantic import BaseModel

from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["Health"])


class HealthData(BaseModel):
    status: str = "ok"
    service: str = "marketplace-api"
    api_version: str = "v1"


@router.get("/health", response_model=SuccessResponse[HealthData])
async def health_check(request: Request) -> SuccessResponse[HealthData]:
    return build_success_response(data=HealthData(), request=request)

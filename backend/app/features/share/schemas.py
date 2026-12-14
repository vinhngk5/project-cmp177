from __future__ import annotations

from enum import StrEnum

from pydantic import BaseModel


class ShareAvailability(StrEnum):
    AVAILABLE = "AVAILABLE"
    SOLD = "SOLD"
    UNAVAILABLE = "UNAVAILABLE"


class ShareMetadataResponse(BaseModel):
    title: str
    price_text: str
    canonical_url: str
    availability: ShareAvailability

from __future__ import annotations

import uuid
from datetime import datetime

from pydantic import BaseModel, Field, field_validator

from app.models.message import MessageType


class CreateConversationRequest(BaseModel):
    product_id: uuid.UUID


class ConversationCreatedResponse(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    buyer_id: uuid.UUID
    seller_id: uuid.UUID
    created_at: datetime
    is_new: bool


class ChatParticipantSummary(BaseModel):
    id: uuid.UUID
    display_name: str


class LastMessagePreview(BaseModel):
    text: str
    created_at: datetime


class ConversationListItem(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID
    product_title: str
    other_participant: ChatParticipantSummary
    last_message: LastMessagePreview | None
    unread_count: int


class MessageItem(BaseModel):
    id: uuid.UUID
    conversation_id: uuid.UUID
    sender_id: uuid.UUID
    type: MessageType
    text: str
    client_message_id: str
    created_at: datetime
    read_at: datetime | None


class MarkReadResponse(BaseModel):
    conversation_id: uuid.UUID
    unread_count: int = 0
    last_read_at: datetime


class WsMessageSendData(BaseModel):
    conversation_id: uuid.UUID
    client_message_id: str = Field(min_length=1, max_length=64)
    text: str = Field(min_length=1, max_length=1000)

    @field_validator("text", mode="before")
    @classmethod
    def _strip_text(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

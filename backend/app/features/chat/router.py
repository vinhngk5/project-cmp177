from __future__ import annotations

import asyncio
import contextlib
import uuid
from datetime import UTC, datetime
from typing import Annotated

import redis.asyncio as redis_async
from fastapi import APIRouter, Depends, Query, Request, WebSocket, WebSocketDisconnect, status
from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import get_read_session, get_write_session
from app.core.redis import get_redis_client
from app.core.security import InvalidTokenError, TokenExpiredError, decode_access_token
from app.features.chat.schemas import (
    ConversationCreatedResponse,
    ConversationListItem,
    CreateConversationRequest,
    MarkReadResponse,
    MessageItem,
    WsMessageSendData,
)
from app.features.chat.service import (
    find_or_create_conversation,
    list_conversation_messages,
    list_conversations,
    mark_conversation_read,
    persist_ws_message,
)
from app.features.chat.ws_manager import chat_ws_manager
from app.models.user import User, UserStatus
from app.shared.dependencies import get_current_active_user
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationDep
from app.shared.responses import SuccessResponse, build_success_response

router = APIRouter(tags=["chat"])

WS_PING_INTERVAL_SECONDS = 30


def _ensure_utc_iso(value: datetime) -> str:
    dt = value.replace(tzinfo=UTC) if value.tzinfo is None else value.astimezone(UTC)
    return dt.isoformat().replace("+00:00", "Z")


@router.get("/conversations", response_model=SuccessResponse[list[ConversationListItem]])
async def get_conversations(
    request: Request,
    pagination: PaginationDep,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
) -> SuccessResponse[list[ConversationListItem]]:
    items, meta = await list_conversations(
        session=session,
        current_user=current_user,
        pagination=pagination,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.post(
    "/conversations",
    response_model=SuccessResponse[ConversationCreatedResponse],
    status_code=status.HTTP_201_CREATED,
)
async def post_conversation(
    payload: CreateConversationRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[ConversationCreatedResponse]:
    data = await find_or_create_conversation(
        session=session,
        current_user=current_user,
        product_id=payload.product_id,
    )
    return build_success_response(data=data, request=request)


@router.get(
    "/conversations/{conversation_id}/messages",
    response_model=SuccessResponse[list[MessageItem]],
)
async def get_conversation_messages(
    conversation_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_read_session)],
    limit: Annotated[int, Query(ge=1, le=100)] = 30,
    before: Annotated[uuid.UUID | None, Query()] = None,
) -> SuccessResponse[list[MessageItem]]:
    items, meta = await list_conversation_messages(
        session=session,
        current_user=current_user,
        conversation_id=conversation_id,
        limit=limit,
        before=before,
    )
    return build_success_response(data=items, request=request, extra_meta=meta)


@router.post(
    "/conversations/{conversation_id}/read",
    response_model=SuccessResponse[MarkReadResponse],
)
async def post_conversation_read(
    conversation_id: uuid.UUID,
    request: Request,
    current_user: Annotated[User, Depends(get_current_active_user)],
    session: Annotated[AsyncSession, Depends(get_write_session)],
) -> SuccessResponse[MarkReadResponse]:
    data = await mark_conversation_read(
        session=session,
        current_user=current_user,
        conversation_id=conversation_id,
    )
    return build_success_response(data=data, request=request)


async def _heartbeat_loop(websocket: WebSocket) -> None:
    while True:
        await asyncio.sleep(WS_PING_INTERVAL_SECONDS)
        await websocket.send_json({"event": "ping", "data": {}})


def _extract_ws_token(websocket: WebSocket) -> str:
    auth_header = websocket.headers.get("authorization", "").strip()
    if auth_header:
        scheme, _, credentials = auth_header.partition(" ")
        if scheme.lower() == "bearer" and credentials.strip():
            return credentials.strip()
    return websocket.query_params.get("token", "").strip()


@router.websocket("/ws/chat")
async def ws_chat_endpoint(
    websocket: WebSocket,
    session: Annotated[AsyncSession, Depends(get_write_session)],
    redis_client: Annotated[redis_async.Redis, Depends(get_redis_client)],
) -> None:
    token = _extract_ws_token(websocket)
    if not token:
        await websocket.close(code=4401)
        return

    try:
        token_payload = decode_access_token(token)
        user_id = token_payload.sub
    except InvalidTokenError, TokenExpiredError:
        await websocket.close(code=4401)
        return

    user = (await session.execute(select(User).where(User.id == user_id))).scalar_one_or_none()
    if user is None:
        await websocket.close(code=4401)
        return
    if user.status == UserStatus.BANNED:
        await websocket.close(code=4403)
        return

    await websocket.accept()
    await chat_ws_manager.register(user.id, websocket)

    redis_task = asyncio.create_task(
        chat_ws_manager.listen_redis_for_user(redis_client, user.id, websocket)
    )
    heartbeat_task = asyncio.create_task(_heartbeat_loop(websocket))

    try:
        while True:
            raw = await websocket.receive_json()
            if not isinstance(raw, dict):
                await websocket.send_json(
                    {
                        "event": "error",
                        "data": {
                            "code": "CHAT_INVALID_REQUEST",
                            "message": "Định dạng sự kiện không hợp lệ.",
                            "retryable": False,
                        },
                    }
                )
                continue

            event_name = raw.get("event")
            if event_name == "pong":
                continue
            if event_name == "ping":
                await websocket.send_json({"event": "pong", "data": {}})
                continue

            if event_name != "message.send":
                await websocket.send_json(
                    {
                        "event": "error",
                        "data": {
                            "code": "CHAT_INVALID_REQUEST",
                            "message": "Loại sự kiện không được hỗ trợ.",
                            "retryable": False,
                        },
                    }
                )
                continue

            try:
                send_data = WsMessageSendData.model_validate(raw.get("data"))
            except ValidationError:
                await websocket.send_json(
                    {
                        "event": "error",
                        "data": {
                            "code": "VALIDATION_ERROR",
                            "message": "Dữ liệu tin nhắn không hợp lệ.",
                            "retryable": False,
                        },
                    }
                )
                continue

            try:
                msg, recipient_id, is_new = await persist_ws_message(session, user, send_data)
            except AppException as exc:
                await websocket.send_json(
                    {
                        "event": "error",
                        "data": {
                            "code": exc.code,
                            "message": exc.message,
                            "retryable": False,
                        },
                    }
                )
                continue

            created_iso = _ensure_utc_iso(msg.created_at)
            await websocket.send_json(
                {
                    "event": "message.ack",
                    "data": {
                        "client_message_id": msg.client_message_id,
                        "message_id": str(msg.id),
                        "status": "SENT",
                        "created_at": created_iso,
                    },
                }
            )

            if is_new:
                new_event = {
                    "event": "message.new",
                    "data": {
                        "conversation_id": str(msg.conversation_id),
                        "message": {
                            "id": str(msg.id),
                            "sender_id": str(msg.sender_id),
                            "type": msg.message_type.value,
                            "text": msg.content,
                            "created_at": created_iso,
                        },
                    },
                }
                await chat_ws_manager.publish_to_user(redis_client, recipient_id, new_event)
    except WebSocketDisconnect:
        pass
    finally:
        heartbeat_task.cancel()
        redis_task.cancel()
        with contextlib.suppress(asyncio.CancelledError, Exception):
            await heartbeat_task
        with contextlib.suppress(asyncio.CancelledError, Exception):
            await redis_task
        chat_ws_manager.unregister(user.id, websocket)

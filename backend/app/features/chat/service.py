from __future__ import annotations

import uuid
from datetime import UTC, datetime

from fastapi import status
from sqlalchemy import and_, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.features.chat.schemas import (
    ChatParticipantSummary,
    ConversationCreatedResponse,
    ConversationListItem,
    LastMessagePreview,
    MarkReadResponse,
    MessageItem,
    WsMessageSendData,
)
from app.models.conversation import Conversation
from app.models.message import Message, MessageType
from app.models.product import Product, ProductStatus
from app.models.user import User, UserStatus
from app.shared.exceptions import AppException
from app.shared.pagination import PaginationQuery, build_pagination_meta
from app.shared.permissions import ensure_conversation_participant


def _ensure_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


async def list_conversations(
    session: AsyncSession,
    current_user: User,
    pagination: PaginationQuery,
) -> tuple[list[ConversationListItem], dict[str, int]]:
    """Liệt kê các hội thoại mà người dùng hiện tại là người mua hoặc người bán."""
    participant_filter = or_(
        Conversation.buyer_id == current_user.id,
        Conversation.seller_id == current_user.id,
    )
    total_items = int(
        (
            await session.execute(select(func.count(Conversation.id)).where(participant_filter))
        ).scalar_one()
    )

    conversations = (
        (
            await session.execute(
                select(Conversation)
                .options(
                    selectinload(Conversation.product),
                    selectinload(Conversation.buyer),
                    selectinload(Conversation.seller),
                )
                .where(participant_filter)
                .order_by(
                    Conversation.last_message_at.desc().nullslast(),
                    Conversation.created_at.desc(),
                )
                .offset(pagination.offset)
                .limit(pagination.page_size)
            )
        )
        .scalars()
        .all()
    )

    items: list[ConversationListItem] = []
    for conv in conversations:
        is_buyer = conv.buyer_id == current_user.id
        other = conv.seller if is_buyer else conv.buyer
        my_last_read = conv.buyer_last_read_at if is_buyer else conv.seller_last_read_at

        last_msg = (
            await session.execute(
                select(Message)
                .where(Message.conversation_id == conv.id)
                .order_by(Message.created_at.desc(), Message.id.desc())
                .limit(1)
            )
        ).scalar_one_or_none()

        unread_conditions = [
            Message.conversation_id == conv.id,
            Message.sender_id != current_user.id,
        ]
        if my_last_read is not None:
            unread_conditions.append(Message.created_at > my_last_read)

        unread_count = int(
            (
                await session.execute(select(func.count(Message.id)).where(*unread_conditions))
            ).scalar_one()
        )

        items.append(
            ConversationListItem(
                id=conv.id,
                product_id=conv.product_id,
                product_title=conv.product.title,
                other_participant=ChatParticipantSummary(
                    id=other.id,
                    display_name=other.display_name,
                ),
                last_message=(
                    LastMessagePreview(
                        text=last_msg.content,
                        created_at=_ensure_utc(last_msg.created_at),
                    )
                    if last_msg is not None
                    else None
                ),
                unread_count=unread_count,
            )
        )

    meta = build_pagination_meta(pagination.page, pagination.page_size, total_items)
    return items, meta


async def find_or_create_conversation(
    session: AsyncSession,
    current_user: User,
    product_id: uuid.UUID,
) -> ConversationCreatedResponse:
    """Tìm hoặc tạo mới hội thoại theo cặp (product_id, buyer_id)."""
    product = (
        await session.execute(
            select(Product).options(selectinload(Product.seller)).where(Product.id == product_id)
        )
    ).scalar_one_or_none()
    if product is None or product.status in {
        ProductStatus.HIDDEN,
        ProductStatus.BLOCKED,
        ProductStatus.DELETED,
    }:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    if product.seller_id == current_user.id:
        raise AppException(
            status_code=status.HTTP_400_BAD_REQUEST,
            code="CHAT_INVALID_REQUEST",
            message="Bạn không thể tự tạo hội thoại với tin đăng của chính mình.",
        )

    existing = (
        await session.execute(
            select(Conversation).where(
                Conversation.product_id == product_id,
                Conversation.buyer_id == current_user.id,
            )
        )
    ).scalar_one_or_none()
    if existing is not None:
        return ConversationCreatedResponse(
            id=existing.id,
            product_id=existing.product_id,
            buyer_id=existing.buyer_id,
            seller_id=existing.seller_id,
            created_at=_ensure_utc(existing.created_at),
            is_new=False,
        )

    if product.status != ProductStatus.AVAILABLE:
        raise AppException(
            status_code=status.HTTP_409_CONFLICT,
            code="PRODUCT_NOT_AVAILABLE",
            message="Tin đăng đã bán hoặc không còn khả dụng để tạo hội thoại mới.",
        )

    if product.seller.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="PRODUCT_NOT_FOUND",
            message="Tin đăng không tồn tại hoặc không khả dụng.",
        )

    conv = Conversation(
        product_id=product.id,
        buyer_id=current_user.id,
        seller_id=product.seller_id,
    )
    session.add(conv)
    try:
        await session.flush()
        await session.commit()
    except IntegrityError:
        await session.rollback()
        existing_retry = (
            await session.execute(
                select(Conversation).where(
                    Conversation.product_id == product_id,
                    Conversation.buyer_id == current_user.id,
                )
            )
        ).scalar_one()
        return ConversationCreatedResponse(
            id=existing_retry.id,
            product_id=existing_retry.product_id,
            buyer_id=existing_retry.buyer_id,
            seller_id=existing_retry.seller_id,
            created_at=_ensure_utc(existing_retry.created_at),
            is_new=False,
        )

    return ConversationCreatedResponse(
        id=conv.id,
        product_id=conv.product_id,
        buyer_id=conv.buyer_id,
        seller_id=conv.seller_id,
        created_at=_ensure_utc(conv.created_at),
        is_new=True,
    )


async def list_conversation_messages(
    session: AsyncSession,
    current_user: User,
    conversation_id: uuid.UUID,
    *,
    limit: int = 30,
    before: uuid.UUID | None = None,
) -> tuple[list[MessageItem], dict[str, object]]:
    """Đọc lịch sử tin nhắn theo cursor pagination cho thành viên hội thoại."""
    conv = (
        await session.execute(select(Conversation).where(Conversation.id == conversation_id))
    ).scalar_one_or_none()
    if conv is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="CONVERSATION_NOT_FOUND",
            message="Không tìm thấy hội thoại.",
        )

    ensure_conversation_participant(current_user, conv.buyer_id, conv.seller_id)

    conditions = [Message.conversation_id == conversation_id]
    if before is not None:
        cursor_msg = (
            await session.execute(
                select(Message).where(
                    Message.id == before,
                    Message.conversation_id == conversation_id,
                )
            )
        ).scalar_one_or_none()
        if cursor_msg is None:
            raise AppException(
                status_code=status.HTTP_400_BAD_REQUEST,
                code="CHAT_INVALID_REQUEST",
                message="Con trỏ tin nhắn không hợp lệ.",
            )
        conditions.append(
            or_(
                Message.created_at < cursor_msg.created_at,
                and_(Message.created_at == cursor_msg.created_at, Message.id < cursor_msg.id),
            )
        )

    rows = (
        (
            await session.execute(
                select(Message)
                .where(*conditions)
                .order_by(Message.created_at.desc(), Message.id.desc())
                .limit(limit + 1)
            )
        )
        .scalars()
        .all()
    )

    has_more = len(rows) > limit
    page_rows = list(rows[:limit])
    next_cursor = str(page_rows[-1].id) if has_more and page_rows else None

    buyer_read = _ensure_utc(conv.buyer_last_read_at) if conv.buyer_last_read_at else None
    seller_read = _ensure_utc(conv.seller_last_read_at) if conv.seller_last_read_at else None

    items: list[MessageItem] = []
    for msg in page_rows:
        msg_created = _ensure_utc(msg.created_at)
        recipient_read = seller_read if msg.sender_id == conv.buyer_id else buyer_read
        read_at = (
            recipient_read
            if (recipient_read is not None and recipient_read >= msg_created)
            else None
        )
        items.append(
            MessageItem(
                id=msg.id,
                conversation_id=msg.conversation_id,
                sender_id=msg.sender_id,
                type=msg.message_type,
                text=msg.content,
                client_message_id=msg.client_message_id,
                created_at=msg_created,
                read_at=read_at,
            )
        )

    return items, {"next_cursor": next_cursor, "has_more": has_more}


async def mark_conversation_read(
    session: AsyncSession,
    current_user: User,
    conversation_id: uuid.UUID,
) -> MarkReadResponse:
    """Cập nhật mốc thời gian đã đọc của người dùng hiện tại trong hội thoại."""
    conv = (
        await session.execute(
            select(Conversation).where(Conversation.id == conversation_id).with_for_update()
        )
    ).scalar_one_or_none()
    if conv is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="CONVERSATION_NOT_FOUND",
            message="Không tìm thấy hội thoại.",
        )

    ensure_conversation_participant(current_user, conv.buyer_id, conv.seller_id)

    now = datetime.now(UTC)
    if conv.buyer_id == current_user.id:
        conv.buyer_last_read_at = now
    else:
        conv.seller_last_read_at = now
    await session.commit()

    return MarkReadResponse(
        conversation_id=conv.id,
        unread_count=0,
        last_read_at=now,
    )


async def persist_ws_message(
    session: AsyncSession,
    sender: User,
    payload: WsMessageSendData,
) -> tuple[Message, uuid.UUID, bool]:
    """Lưu tin nhắn WebSocket theo cơ chế idempotent (sender_id, client_message_id).

    Trả về tuple (message, recipient_id, is_newly_created).
    """
    conv = (
        await session.execute(
            select(Conversation)
            .options(selectinload(Conversation.buyer), selectinload(Conversation.seller))
            .where(Conversation.id == payload.conversation_id)
        )
    ).scalar_one_or_none()
    if conv is None:
        raise AppException(
            status_code=status.HTTP_404_NOT_FOUND,
            code="CONVERSATION_NOT_FOUND",
            message="Không tìm thấy hội thoại.",
        )

    ensure_conversation_participant(sender, conv.buyer_id, conv.seller_id)

    if conv.buyer.status == UserStatus.BANNED or conv.seller.status == UserStatus.BANNED:
        raise AppException(
            status_code=status.HTTP_403_FORBIDDEN,
            code="ACCOUNT_BANNED",
            message="Không thể gửi tin nhắn vì một thành viên trong hội thoại đã bị khóa tài khoản.",
        )

    recipient_id = conv.seller_id if conv.buyer_id == sender.id else conv.buyer_id

    existing = (
        await session.execute(
            select(Message).where(
                Message.sender_id == sender.id,
                Message.client_message_id == payload.client_message_id,
            )
        )
    ).scalar_one_or_none()
    if existing is not None:
        return existing, recipient_id, False

    now = datetime.now(UTC)
    msg = Message(
        conversation_id=conv.id,
        sender_id=sender.id,
        message_type=MessageType.TEXT,
        content=payload.text,
        client_message_id=payload.client_message_id,
    )
    session.add(msg)
    conv.last_message_at = now
    try:
        await session.flush()
        await session.commit()
    except IntegrityError:
        await session.rollback()
        dedup = (
            await session.execute(
                select(Message).where(
                    Message.sender_id == sender.id,
                    Message.client_message_id == payload.client_message_id,
                )
            )
        ).scalar_one()
        return dedup, recipient_id, False

    return msg, recipient_id, True

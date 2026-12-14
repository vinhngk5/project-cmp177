from __future__ import annotations

import asyncio
import json
import logging
import uuid
from collections import defaultdict
from typing import Any

import redis.asyncio as redis_async
from fastapi import WebSocket

logger = logging.getLogger("app.chat.ws")


def _channel_for_user(user_id: uuid.UUID) -> str:
    return f"chat:user:{user_id}"


class ChatConnectionManager:
    """Quản lý kết nối WebSocket cục bộ kết hợp Redis Pub/Sub cho đồng bộ multi-worker."""

    def __init__(self) -> None:
        self._worker_id: str = uuid.uuid4().hex
        self._connections: dict[uuid.UUID, set[WebSocket]] = defaultdict(set)

    async def register(self, user_id: uuid.UUID, websocket: WebSocket) -> None:
        self._connections[user_id].add(websocket)

    def unregister(self, user_id: uuid.UUID, websocket: WebSocket) -> None:
        sockets = self._connections.get(user_id)
        if sockets is None:
            return
        sockets.discard(websocket)
        if not sockets:
            self._connections.pop(user_id, None)

    async def send_local(self, user_id: uuid.UUID, payload: dict[str, Any]) -> None:
        sockets = list(self._connections.get(user_id, ()))
        for ws in sockets:
            try:
                await ws.send_json(payload)
            except Exception:
                self.unregister(user_id, ws)

    async def publish_to_user(
        self,
        redis_client: redis_async.Redis,
        user_id: uuid.UUID,
        payload: dict[str, Any],
    ) -> None:
        """Gửi tức thì tới kết nối trong worker hiện tại và phát qua Redis cho các worker khác."""
        await self.send_local(user_id, payload)
        envelope = json.dumps({"origin": self._worker_id, "payload": payload})
        try:
            await redis_client.publish(_channel_for_user(user_id), envelope)
        except Exception:
            logger.warning("Không thể phát sự kiện chat qua Redis Pub/Sub cho user %s", user_id)

    async def listen_redis_for_user(
        self,
        redis_client: redis_async.Redis,
        user_id: uuid.UUID,
        websocket: WebSocket,
    ) -> None:
        """Lắng nghe kênh Redis của user để nhận tin nhắn từ các worker khác."""
        pubsub = redis_client.pubsub()
        channel = _channel_for_user(user_id)
        await pubsub.subscribe(channel)
        try:
            async for raw_message in pubsub.listen():
                if raw_message.get("type") != "message":
                    continue
                data = raw_message.get("data")
                if not isinstance(data, str):
                    continue
                try:
                    parsed = json.loads(data)
                except json.JSONDecodeError:
                    continue
                if parsed.get("origin") == self._worker_id:
                    continue
                payload = parsed.get("payload")
                if isinstance(payload, dict):
                    await websocket.send_json(payload)
        except asyncio.CancelledError:
            raise
        except Exception:
            logger.debug("Dừng lắng nghe Redis Pub/Sub cho user %s", user_id)
        finally:
            try:
                await pubsub.unsubscribe(channel)
                await pubsub.aclose()
            except Exception:
                pass


chat_ws_manager = ChatConnectionManager()

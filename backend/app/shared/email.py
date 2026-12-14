from __future__ import annotations

import asyncio
import logging
import smtplib
from email.message import EmailMessage

from app.core.config import settings

logger = logging.getLogger(__name__)


def _send_smtp_message(message: EmailMessage) -> None:
    with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=15) as server:
        server.ehlo()
        server.starttls()
        server.ehlo()
        server.login(settings.smtp_username, settings.smtp_password)
        server.send_message(message)


async def send_password_reset_email(recipient_email: str, reset_token: str) -> None:
    """Gửi email chứa mã đặt lại mật khẩu qua SMTP mà không chặn event loop."""
    if not settings.smtp_username or not settings.smtp_password:
        logger.warning("Chưa cấu hình tài khoản SMTP; bỏ qua gửi email đặt lại mật khẩu.")
        return

    from_email = settings.smtp_from_email or settings.smtp_username
    message = EmailMessage()
    message["Subject"] = "Đặt lại mật khẩu - Chợ Đồ Cũ Sinh Viên"
    message["From"] = from_email
    message["To"] = recipient_email
    message.set_content(
        "Bạn vừa yêu cầu đặt lại mật khẩu cho tài khoản Chợ Đồ Cũ Sinh Viên.\n\n"
        f"Mã đặt lại mật khẩu (dùng một lần, có hiệu lực {settings.password_reset_token_expire_minutes} phút):\n"
        f"{reset_token}\n\n"
        "Nếu bạn không thực hiện yêu cầu này, vui lòng bỏ qua email này."
    )

    try:
        await asyncio.to_thread(_send_smtp_message, message)
    except smtplib.SMTPException, OSError:
        logger.exception("Không thể gửi email đặt lại mật khẩu qua SMTP.")


async def send_email_verification_email(recipient_email: str, verification_token: str) -> None:
    """Gửi email chứa mã xác minh tài khoản qua SMTP mà không chặn event loop."""
    if not settings.smtp_username or not settings.smtp_password:
        logger.warning("Chưa cấu hình tài khoản SMTP; bỏ qua gửi email xác minh tài khoản.")
        return

    from_email = settings.smtp_from_email or settings.smtp_username
    message = EmailMessage()
    message["Subject"] = "Xác minh email tài khoản - Chợ Đồ Cũ Sinh Viên"
    message["From"] = from_email
    message["To"] = recipient_email
    message.set_content(
        "Cảm ơn bạn đã đăng ký tài khoản Chợ Đồ Cũ Sinh Viên.\n\n"
        f"Mã xác minh email (dùng một lần, có hiệu lực {settings.email_verification_token_expire_minutes} phút):\n"
        f"{verification_token}\n\n"
        "Nếu bạn không thực hiện đăng ký này, vui lòng bỏ qua email này."
    )

    try:
        await asyncio.to_thread(_send_smtp_message, message)
    except smtplib.SMTPException, OSError:
        logger.exception("Không thể gửi email xác minh tài khoản qua SMTP.")

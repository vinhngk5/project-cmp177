from __future__ import annotations

import asyncio
import uuid

from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app.core.security import create_access_token
from app.models.admin_audit_log import AdminAuditLog
from app.models.category import Category
from app.models.product import Product, ProductCondition, ProductStatus
from app.models.report import Report, ReportStatus, ReportTargetType
from app.models.user import User, UserRole, UserStatus
from tests.conftest import SharedTestDB


def _seed_admin_data(db: SharedTestDB) -> dict[str, uuid.UUID]:
    async def _seed() -> dict[str, uuid.UUID]:
        async with db.session_factory() as session:
            cat = Category(name="Sách", icon_key="book", sort_order=1, is_active=True)
            admin = User(
                display_name="Quản Trị Viên",
                email="admin@example.com",
                password_hash="h",
                role=UserRole.ADMIN,
                status=UserStatus.ACTIVE,
            )
            owner = User(
                display_name="Chủ Tin Vi Phạm",
                email="violator@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            reporter = User(
                display_name="Người Báo Cáo",
                email="areporter@example.com",
                password_hash="h",
                role=UserRole.USER,
                status=UserStatus.ACTIVE,
            )
            session.add_all([cat, admin, owner, reporter])
            await session.flush()

            prod = Product(
                seller_id=owner.id,
                category_id=cat.id,
                title="Tin nghi vấn lừa đảo",
                description="Mô tả tin nghi vấn.",
                price_vnd=999_000,
                condition=ProductCondition.NEW,
                area="Thủ Đức",
                status=ProductStatus.AVAILABLE,
            )
            session.add(prod)
            await session.flush()

            report = Report(
                reporter_id=reporter.id,
                target_type=ReportTargetType.PRODUCT,
                target_id=prod.id,
                target_owner_id=owner.id,
                reason_code="SCAM",
                description="Có dấu hiệu yêu cầu chuyển khoản trước.",
                snapshot_json={"title": prod.title, "price_vnd": prod.price_vnd},
                status=ReportStatus.PENDING,
            )
            session.add(report)
            await session.commit()
            return {
                "admin": admin.id,
                "owner": owner.id,
                "reporter": reporter.id,
                "product": prod.id,
                "report": report.id,
            }

    return asyncio.run(_seed())


def test_admin_auth_resolve_conflict_self_ban_restore_and_audit(
    api_client: TestClient,
    test_db: SharedTestDB,
) -> None:
    ids = _seed_admin_data(test_db)
    admin_token, _ = create_access_token(ids["admin"], UserRole.ADMIN)
    user_token, _ = create_access_token(ids["reporter"], UserRole.USER)

    # User thường bị chặn 403 ADMIN_REQUIRED
    forbidden = api_client.get(
        "/api/v1/admin/reports",
        headers={"Authorization": f"Bearer {user_token}"},
    )
    assert forbidden.status_code == 403
    assert forbidden.json()["error"]["code"] == "ADMIN_REQUIRED"

    # Admin xem danh sách và chi tiết báo cáo
    list_resp = api_client.get(
        "/api/v1/admin/reports?status=PENDING",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert list_resp.status_code == 200
    assert list_resp.json()["meta"]["total_items"] == 1

    detail_resp = api_client.get(
        f"/api/v1/admin/reports/{ids['report']}",
        headers={"Authorization": f"Bearer {admin_token}"},
    )
    assert detail_resp.status_code == 200
    assert detail_resp.json()["data"]["target"]["status"] == "AVAILABLE"

    # Admin xử lý gỡ tin + khóa chủ tin -> 200
    resolve_ok = api_client.post(
        f"/api/v1/admin/reports/{ids['report']}/resolve",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={
            "action": "REMOVE_PRODUCT_AND_BAN_OWNER",
            "note": "Đã xác minh tin có dấu hiệu lừa đảo rõ ràng.",
        },
    )
    assert resolve_ok.status_code == 200
    body = resolve_ok.json()["data"]
    assert body["report_status"] == "RESOLVED"
    assert body["product_status"] == "BLOCKED"
    assert body["owner_status"] == "BANNED"

    # Xử lý lại report đã xử lý -> 409 REPORT_ALREADY_RESOLVED
    resolve_dup = api_client.post(
        f"/api/v1/admin/reports/{ids['report']}/resolve",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={"action": "REJECT_REPORT", "note": "Thử xử lý trùng lần hai."},
    )
    assert resolve_dup.status_code == 409
    assert resolve_dup.json()["error"]["code"] == "REPORT_ALREADY_RESOLVED"

    # Admin không thể tự ban chính mình -> 409 ADMIN_SELF_BAN_FORBIDDEN
    self_ban = api_client.post(
        f"/api/v1/admin/users/{ids['admin']}/ban",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={"reason": "Tự kiểm thử chặn tự ban."},
    )
    assert self_ban.status_code == 409
    assert self_ban.json()["error"]["code"] == "ADMIN_SELF_BAN_FORBIDDEN"

    # Admin khôi phục tin bị gỡ -> AVAILABLE
    restore_ok = api_client.post(
        f"/api/v1/admin/products/{ids['product']}/restore",
        headers={"Authorization": f"Bearer {admin_token}"},
        json={"note": "Khôi phục sau khi kiểm tra lại."},
    )
    assert restore_ok.status_code == 200
    assert restore_ok.json()["data"]["status"] == "AVAILABLE"

    # Kiểm tra đã ghi đủ 2 bản ghi AdminAuditLog (resolve + restore)
    async def _count_audit_logs() -> int:
        async with test_db.session_factory() as session:
            return int((await session.execute(select(func.count(AdminAuditLog.id)))).scalar_one())

    assert asyncio.run(_count_audit_logs()) == 2

from fastapi import APIRouter

from app.features.admin.router import router as admin_router
from app.features.auth.router import router as auth_router
from app.features.chat.router import router as chat_router
from app.features.files.router import router as files_router
from app.features.health.router import router as health_router
from app.features.products.router import router as products_router
from app.features.profile.router import router as profile_router
from app.features.reports.router import router as reports_router
from app.features.share.router import router as share_router
from app.features.transactions.router import router as transactions_router
from app.features.wishlist.router import router as wishlist_router

api_v1_router = APIRouter(prefix="/api/v1")

# Gom toàn bộ router từ các vertical slice trong app/features/
api_v1_router.include_router(health_router)
api_v1_router.include_router(auth_router)
api_v1_router.include_router(profile_router)
api_v1_router.include_router(files_router)
api_v1_router.include_router(products_router)
api_v1_router.include_router(wishlist_router)
api_v1_router.include_router(chat_router)
api_v1_router.include_router(transactions_router)
api_v1_router.include_router(share_router)
api_v1_router.include_router(reports_router)
api_v1_router.include_router(admin_router)

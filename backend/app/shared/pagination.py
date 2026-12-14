from __future__ import annotations

import math
from typing import Annotated

from fastapi import Depends, Query
from pydantic import BaseModel


class PaginationQuery(BaseModel):
    """Tham số phân trang chuẩn cho các API danh sách."""

    page: int
    page_size: int

    @property
    def offset(self) -> int:
        return (self.page - 1) * self.page_size


def get_pagination_query(
    page: Annotated[int, Query(ge=1, description="Số trang hiện tại, bắt đầu từ 1")] = 1,
    page_size: Annotated[
        int,
        Query(ge=1, le=50, description="Số bản ghi mỗi trang, tối đa 50"),
    ] = 20,
) -> PaginationQuery:
    return PaginationQuery(page=page, page_size=page_size)


PaginationDep = Annotated[PaginationQuery, Depends(get_pagination_query)]


def build_pagination_meta(page: int, page_size: int, total_items: int) -> dict[str, int]:
    """Tạo phần meta phân trang chuẩn cho Response Envelope."""
    total_pages = math.ceil(total_items / page_size) if total_items > 0 else 0
    return {
        "page": page,
        "page_size": page_size,
        "total_items": total_items,
        "total_pages": total_pages,
    }

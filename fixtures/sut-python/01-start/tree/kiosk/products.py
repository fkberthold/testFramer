"""Products: GET /products and GET /products/{product_id}."""

from fastapi import APIRouter, Depends, HTTPException

from kiosk import db
from kiosk.money import format_cents

router = APIRouter()


def _view(row) -> dict:
    return {
        "id": row["id"],
        "name": row["name"],
        "price_cents": row["price_cents"],
        "price": format_cents(row["price_cents"]),
        "stock": row["stock"],
    }


@router.get("/products")
def list_products(conn=Depends(db.get_conn)):
    rows = conn.execute("SELECT * FROM products ORDER BY id")
    return [_view(row) for row in rows]


@router.get("/products/{product_id}")
def get_product(product_id: int, conn=Depends(db.get_conn)):
    row = conn.execute("SELECT * FROM products WHERE id = ?", (product_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "no such product")
    return _view(row)

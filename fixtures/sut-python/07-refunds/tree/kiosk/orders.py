"""Orders: buy from a prepaid account.

POST /orders              place an order, debiting the account
GET /orders/{id}          read one order
POST /orders/{id}/refund  refund an order in full
"""

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from kiosk import db

MAX_QUANTITY = 10

router = APIRouter()


class OrderError(Exception):
    def __init__(self, status: int, detail: str):
        super().__init__(detail)
        self.status = status
        self.detail = detail


class OrderIn(BaseModel):
    account_id: int
    product_id: int
    quantity: int = 1


def place_order(conn, account_id: int, product_id: int, quantity: int = 1) -> dict:
    """Buy some of one product. Raises OrderError, and changes nothing, on a rejection."""
    if not 1 <= quantity <= MAX_QUANTITY:
        raise OrderError(422, f"quantity must be from 1 to {MAX_QUANTITY}")
    with db.transaction(conn):
        product = conn.execute("SELECT * FROM products WHERE id = ?", (product_id,)).fetchone()
        if product is None:
            raise OrderError(404, "no such product")
        account = conn.execute("SELECT * FROM accounts WHERE id = ?", (account_id,)).fetchone()
        if account is None:
            raise OrderError(404, "no such account")
        if product["stock"] < quantity:
            raise OrderError(409, "not enough stock")
        if account["balance_cents"] < product["price_cents"]:
            raise OrderError(402, "insufficient funds")
        total = product["price_cents"] * quantity
        conn.execute(
            "UPDATE accounts SET balance_cents = balance_cents - ? WHERE id = ?",
            (total, account_id),
        )
        conn.execute(
            "UPDATE products SET stock = stock - ? WHERE id = ?",
            (quantity, product_id),
        )
        cur = conn.execute(
            "INSERT INTO orders (account_id, product_id, quantity, total_cents, created_at)"
            " VALUES (?, ?, ?, ?, ?)",
            (account_id, product_id, quantity, total, _now()),
        )
    return get_order(conn, cur.lastrowid)


def refund_order(conn, order_id: int) -> dict:
    """Refund the whole order. Raises OrderError, and changes nothing, on a rejection."""
    with db.transaction(conn):
        order = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
        if order is None:
            raise OrderError(404, "no such order")
        if order["status"] == "refunded":
            raise OrderError(409, "order already refunded")
        conn.execute(
            "UPDATE accounts SET balance_cents = balance_cents + ? WHERE id = ?",
            (order["total_cents"], order["account_id"]),
        )
        conn.execute(
            "UPDATE products SET stock = stock + ? WHERE id = ?",
            (order["quantity"], order["product_id"]),
        )
        conn.execute(
            "UPDATE orders SET status = 'refunded', refunded_at = ? WHERE id = ?",
            (_now(), order_id),
        )
    return get_order(conn, order_id)


def get_order(conn, order_id: int) -> dict | None:
    row = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
    return dict(row) if row else None


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


@router.post("/orders", status_code=201)
def create_order(order: OrderIn, conn=Depends(db.get_conn)):
    try:
        return place_order(conn, order.account_id, order.product_id, order.quantity)
    except OrderError as err:
        raise HTTPException(err.status, err.detail) from err


@router.get("/orders/{order_id}")
def read_order(order_id: int, conn=Depends(db.get_conn)):
    order = get_order(conn, order_id)
    if order is None:
        raise HTTPException(404, "no such order")
    return order


@router.post("/orders/{order_id}/refund")
def refund(order_id: int, conn=Depends(db.get_conn)):
    try:
        return refund_order(conn, order_id)
    except OrderError as err:
        raise HTTPException(err.status, err.detail) from err

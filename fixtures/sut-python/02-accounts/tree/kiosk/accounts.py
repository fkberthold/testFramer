"""Prepaid accounts: GET /accounts/{account_id}."""

from fastapi import APIRouter, Depends, HTTPException

from kiosk import db

router = APIRouter()


@router.get("/accounts/{account_id}")
def get_account(account_id: int, conn=Depends(db.get_conn)):
    row = conn.execute("SELECT * FROM accounts WHERE id = ?", (account_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "no such account")
    return {"id": row["id"], "name": row["name"], "balance_cents": row["balance_cents"]}

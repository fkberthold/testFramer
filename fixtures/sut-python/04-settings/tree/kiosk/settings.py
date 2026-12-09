"""Store settings: GET and PUT /settings.

The settings table stores only what someone changed. DEFAULTS fill the rest.
"""

import json

from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict, Field

from kiosk import db

DEFAULTS = {"store_name": "Kiosk", "currency": "USD", "low_stock_threshold": 5}

router = APIRouter()


class SettingsUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    store_name: str | None = Field(default=None, min_length=1, max_length=60)
    currency: str | None = Field(default=None, pattern=r"^[A-Z]{3}$")
    low_stock_threshold: int | None = Field(default=None, ge=0)


def load(conn) -> dict:
    rows = conn.execute("SELECT key, value FROM settings")
    return {**DEFAULTS, **{row["key"]: json.loads(row["value"]) for row in rows}}


def save(conn, changes: dict) -> dict:
    with db.transaction(conn):
        for key, value in changes.items():
            conn.execute(
                "INSERT INTO settings (key, value) VALUES (?, ?)"
                " ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                (key, json.dumps(value)),
            )
    return load(conn)


@router.get("/settings")
def read_settings(conn=Depends(db.get_conn)):
    return load(conn)


@router.put("/settings")
def update_settings(update: SettingsUpdate, conn=Depends(db.get_conn)):
    return save(conn, update.model_dump(exclude_unset=True, exclude_none=True))

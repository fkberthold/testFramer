"""The kiosk HTTP service.

Run it with: uvicorn kiosk.app:create_app --factory
"""

import os
from pathlib import Path

from fastapi import FastAPI

from kiosk import accounts, db, orders, products, settings


def create_app(db_path: str | Path | None = None) -> FastAPI:
    app = FastAPI(title="kiosk")
    app.state.db_path = db_path or os.environ.get("KIOSK_DB", "kiosk.db")
    db.init(app.state.db_path)

    @app.get("/health")
    def health():
        return {"status": "ok"}

    app.include_router(products.router)
    app.include_router(accounts.router)
    app.include_router(orders.router)
    app.include_router(settings.router)
    return app

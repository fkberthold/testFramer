"""SQLite storage: the schema, demo data and one connection per request."""

import sqlite3
from contextlib import contextmanager
from pathlib import Path

from fastapi import Request

HERE = Path(__file__).parent


def connect(path: str | Path) -> sqlite3.Connection:
    # FastAPI may open the connection and run the endpoint on different
    # threads. Each request gets its own connection, so the thread check can go.
    conn = sqlite3.connect(path, isolation_level=None, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init(path: str | Path) -> None:
    """Create the tables, and load demo data into an empty database."""
    conn = connect(path)
    try:
        conn.executescript((HERE / "schema.sql").read_text())
        if conn.execute("SELECT COUNT(*) FROM products").fetchone()[0] == 0:
            conn.executescript((HERE / "seed.sql").read_text())
    finally:
        conn.close()


@contextmanager
def transaction(conn: sqlite3.Connection):
    """Run a block as one write transaction.

    BEGIN IMMEDIATE takes the write lock before the block reads anything, so
    two requests can't both pass a check on the same row.
    """
    conn.execute("BEGIN IMMEDIATE")
    try:
        yield conn
    except BaseException:
        conn.execute("ROLLBACK")
        raise
    conn.execute("COMMIT")


def get_conn(request: Request):
    """FastAPI dependency: a connection for one request, closed after it."""
    conn = connect(request.app.state.db_path)
    try:
        yield conn
    finally:
        conn.close()

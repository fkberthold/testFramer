"""Loads the local page in Chromium and splits a bill."""

import threading
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
from playwright.sync_api import Page, expect

SITE = Path(__file__).resolve().parents[2] / "site"


class _Quiet(SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


@pytest.fixture(scope="session")
def site_url():
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(_Quiet, directory=str(SITE)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_port}/"
    server.shutdown()


def test_splits_a_bill(page: Page, site_url: str):
    page.goto(site_url)
    expect(page).to_have_title("Tally")
    page.get_by_role("button", name="Split").click()
    expect(page.locator("#shares li")).to_have_text(["3.34", "3.33", "3.33"])

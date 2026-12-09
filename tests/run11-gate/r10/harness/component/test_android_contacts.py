"""android_handler.contacts on an empty and a filled wa.db."""
import logging
import os
import sqlite3
from pathlib import Path

from android_db import build_wa_db
from Whatsapp_Chat_Exporter import android_handler
from Whatsapp_Chat_Exporter.data_model import ChatCollection


def _open(path):
    db = sqlite3.connect(path)
    db.row_factory = sqlite3.Row
    return db


def test_empty_wa_db_warns_enrich_from_vcards(workdir, caplog):
    """A wa.db with no profiles warns to use --enrich-from-vcards and returns False.

    Driver: hole sut/Whatsapp_Chat_Exporter/android_handler.py:33-48, doc-10, hole sut/Whatsapp_Chat_Exporter/android_handler.py:41, hole sut/Whatsapp_Chat_Exporter/android_handler.py:44
    Proves: zero wa_contacts rows and no vCard path give the doc-10 warning at WARNING level and False
    Oracle: doc-10, docstring sut/Whatsapp_Chat_Exporter/android_handler.py:23
    Kind: spec
    """
    sut = Path(os.environ["FRAMER_SUT"]).resolve()
    assert Path(android_handler.__file__).resolve().is_relative_to(sut)

    db = _open(build_wa_db(workdir / "wa.db", []))
    data = ChatCollection()
    with caplog.at_level(logging.INFO):
        result = android_handler.contacts(db, data, None)

    assert result is False
    assert len(data) == 0
    hits = [r for r in caplog.records if "consider using --enrich-from-vcards" in r.getMessage()]
    assert len(hits) == 1
    assert hits[0].levelno == logging.WARNING


def test_filled_wa_db_loads_names(workdir, caplog):
    """A wa.db with profiles loads each contact's name and returns True, with no warning.

    Driver: hole sut/Whatsapp_Chat_Exporter/android_handler.py:33-48, doc-10
    Proves: two wa_contacts rows become two chats named by display_name, else wa_name
    Oracle: doc-10, docstring sut/Whatsapp_Chat_Exporter/android_handler.py:23
    Kind: spec
    """
    rows = [("111@s.whatsapp.net", "Alice", "alice_wa", "hi there"),
            ("222@s.whatsapp.net", None, "bob_wa", None)]
    db = _open(build_wa_db(workdir / "wa.db", rows))
    data = ChatCollection()
    with caplog.at_level(logging.INFO):
        result = android_handler.contacts(db, data, None)

    assert result is True
    alice, bob = rows
    assert data.get_chat(alice[0]).name == alice[1]
    assert data.get_chat(bob[0]).name == bob[2]
    assert not [r for r in caplog.records if r.levelno >= logging.WARNING]

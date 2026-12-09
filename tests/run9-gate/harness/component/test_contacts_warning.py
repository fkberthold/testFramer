"""Component tests for android_handler.contacts() on an empty contact db."""
import importlib.util
import logging
import os
import sqlite3

from Whatsapp_Chat_Exporter import android_handler

_spec = importlib.util.spec_from_file_location(
    "androiddb_build", os.path.join(os.environ["HARNESS_DIR"], "support", "androiddb", "build.py"))
androiddb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(androiddb)

HINT = ("No contacts profiles found in the default database, consider using "
        "--enrich-from-vcards for adopting names from exported contacts from Google")


def _empty_db(tmp_path):
    db = sqlite3.connect(androiddb.build_wa_db(str(tmp_path / "wa.db"), contacts=[]))
    db.row_factory = sqlite3.Row
    return db


def test_empty_contacts_warns_enrich_from_vcards(tmp_path, caplog):
    """An empty wa.db warns the user to try --enrich-from-vcards.

    Driver: doc-4, hole sut/Whatsapp_Chat_Exporter/android_handler.py:41, hole sut/Whatsapp_Chat_Exporter/android_handler.py:44
    Proves: contacts() on an empty wa_contacts returns False and logs one WARNING naming --enrich-from-vcards
    Oracle: doc-4, docstring sut/Whatsapp_Chat_Exporter/android_handler.py:23
    Kind: spec
    """
    caplog.set_level(logging.INFO)
    assert android_handler.contacts(_empty_db(tmp_path), {}, None) is False
    warnings = [r for r in caplog.records if r.levelno == logging.WARNING]
    assert [r.getMessage() for r in warnings] == [HINT]


def test_empty_contacts_with_vcards_no_hint(tmp_path, caplog):
    """With a vCard file given, the empty db gives no --enrich-from-vcards hint.

    Driver: doc-4
    Proves: contacts() with enrich_from_vcards set returns False and logs no warning naming the flag
    Oracle: doc-4, docstring sut/Whatsapp_Chat_Exporter/android_handler.py:23
    Kind: spec
    """
    caplog.set_level(logging.INFO)
    vcf = str(tmp_path / "contacts.vcf")
    assert android_handler.contacts(_empty_db(tmp_path), {}, vcf) is False
    assert not [r for r in caplog.records if "--enrich-from-vcards" in r.getMessage()]

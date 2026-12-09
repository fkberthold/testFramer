"""Incremental merge keeps what the target already holds."""
import json
import os

from Whatsapp_Chat_Exporter.utility import IncrementalMerger

JID = "123@s.whatsapp.net"


def _msg(key_id, text):
    return {"from_me": False, "timestamp": 1700000000, "time": "12:00",
            "key_id": key_id, "data": text}


def _export(root, messages, media_name):
    root.mkdir()
    chat = {JID: {"type": "android", "name": "Ann",
                  "messages": {k: _msg(k, v) for k, v in messages.items()}}}
    (root / "result.json").write_text(json.dumps(chat), encoding="utf-8")
    (root / "media").mkdir()
    (root / "media" / media_name).write_bytes(media_name.encode())


def test_merge_keeps_target_message_and_media_and_adds_new(tmp_path):
    """Merge adds the source's new message and deletes nothing in the target.

    Driver: doc-10, hotspot sut/Whatsapp_Chat_Exporter/utility.py
    Proves: a target-only message and media file survive merge, the source's new message is added
    Oracle: doc-10
    Kind: spec
    """
    source, target = tmp_path / "source", tmp_path / "target"
    _export(source, {"m2": "new from device"}, "new.jpg")
    _export(target, {"m1": "deleted from device"}, "old.jpg")

    IncrementalMerger(2, False).merge(str(source), str(target), "media")

    merged = json.loads((target / "result.json").read_text(encoding="utf-8"))
    messages = merged[JID]["messages"]
    assert messages["m1"]["data"] == "deleted from device"
    assert messages["m2"]["data"] == "new from device"
    assert sorted(os.listdir(target / "media")) == ["new.jpg", "old.jpg"]
    assert (target / "media" / "old.jpg").read_bytes() == b"old.jpg"

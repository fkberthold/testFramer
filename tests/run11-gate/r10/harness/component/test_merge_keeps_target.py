"""Incremental merge never deletes target data and leaves the union."""
import json
import os
from pathlib import Path

from Whatsapp_Chat_Exporter import utility


def _msg(key_id, text):
    return {"from_me": False, "timestamp": 1700000000, "time": "10:00",
            "key_id": key_id, "data": text}


def _write(folder, chats, media):
    folder.mkdir()
    (folder / "result.json").write_text(json.dumps(chats))
    for rel in media:
        path = folder / "WhatsApp" / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(rel)


def test_merge_keeps_every_target_message_and_media_file(workdir):
    """A merge keeps all target messages and media and adds the source ones.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/utility.py, inv-1
    Proves: shared chat holds the union, target-only chat and media survive
    Oracle: inv-1, docstring sut/Whatsapp_Chat_Exporter/utility.py:450
    Kind: spec
    """
    sut = Path(os.environ["FRAMER_SUT"]).resolve()
    assert Path(utility.__file__).resolve().is_relative_to(sut)

    shared = "111@s.whatsapp.net"
    only_target = "222@s.whatsapp.net"
    only_source = "333@s.whatsapp.net"
    target_chats = {
        shared: {"name": "A", "type": "android",
                 "messages": {"t1": _msg("t1", "old one"), "t2": _msg("t2", "old two")}},
        only_target: {"name": "B", "type": "android",
                      "messages": {"t3": _msg("t3", "keep me")}},
    }
    source_chats = {
        shared: {"name": "A", "type": "android",
                 "messages": {"s1": _msg("s1", "new one")}},
        only_source: {"name": "C", "type": "android",
                      "messages": {"s2": _msg("s2", "brand new")}},
    }
    src, tgt = workdir / "source", workdir / "target"
    _write(tgt, target_chats, ["a/old.jpg", "t.opus"])
    _write(src, source_chats, ["a/new.jpg"])

    utility.incremental_merge(str(src), str(tgt), "WhatsApp", 2, False)

    merged = json.loads((tgt / "result.json").read_text())
    assert set(merged[shared]["messages"]) == {"t1", "t2", "s1"}
    assert set(merged[only_target]["messages"]) == {"t3"}
    assert set(merged[only_source]["messages"]) == {"s2"}
    assert merged[shared]["messages"]["t1"]["data"] == "old one"
    for rel in ["a/old.jpg", "t.opus", "a/new.jpg"]:
        assert (tgt / "WhatsApp" / rel).read_text() == rel

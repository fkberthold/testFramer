"""A second incremental merge of the same source changes nothing."""
import json

from Whatsapp_Chat_Exporter.utility import IncrementalMerger


def _msg(key_id, timestamp, text):
    return {"from_me": False, "timestamp": timestamp, "time": "10:00",
            "key_id": key_id, "data": text}


def _chat(messages):
    return {"type": "android", "name": "Ann", "messages": messages}


def test_second_merge_of_same_source_leaves_target_unchanged(tmp_path):
    """Merging the same source twice leaves the target byte for byte the same.

    Driver: inv-1
    Proves: after one merge adds a new message, a second merge of the same source keeps result.json bytes equal
    Oracle: inv-1, docstring sut/Whatsapp_Chat_Exporter/utility.py:450
    Kind: spec
    """
    jid = "123@s.whatsapp.net"
    source = tmp_path / "source"
    target = tmp_path / "target"
    source.mkdir()
    target.mkdir()
    (target / "result.json").write_text(json.dumps(
        {jid: _chat({"m1": _msg("m1", 1700000000, "old")})}), encoding="utf-8")
    (source / "result.json").write_text(json.dumps(
        {jid: _chat({"m2": _msg("m2", 1700000060, "new")})}), encoding="utf-8")

    merger = IncrementalMerger(2, False)
    merger.merge(str(source), str(target), "media")
    after_first = (target / "result.json").read_bytes()
    merger.merge(str(source), str(target), "media")
    after_second = (target / "result.json").read_bytes()

    assert len(json.loads(after_first)[jid]["messages"]) == 2
    assert after_second == after_first

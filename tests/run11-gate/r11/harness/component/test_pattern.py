"""Pattern for the component layer. Copy this file, then change the data,
the call and the assertions. Import the SUT in process and keep files
under tmp_path."""
import json

from Whatsapp_Chat_Exporter.utility import IncrementalMerger


def test_load_chat_data_returns_the_files_json(tmp_path):
    """The merger loads a JSON file back as the data it holds.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/utility.py
    Proves: _load_chat_data on a JSON file returns its parsed contents
    Oracle: docstring sut/Whatsapp_Chat_Exporter/utility.py:306
    Kind: spec
    """
    data = {"123@s.whatsapp.net": {"name": "Ann", "messages": {}}}
    path = tmp_path / "result.json"
    path.write_text(json.dumps(data), encoding="utf-8")

    loaded = IncrementalMerger(2, False)._load_chat_data(str(path))

    assert loaded == {"123@s.whatsapp.net": {"name": "Ann", "messages": {}}}

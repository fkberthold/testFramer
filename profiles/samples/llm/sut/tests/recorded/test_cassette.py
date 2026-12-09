"""Replay a recorded model reply. No network is needed once the cassette exists.

To record, run pytest with --record-mode=rewrite. RECORD_WITH_FAKE=1 records
against tests/fake_model.py on port 8765. With a live model, leave it unset
and set RECORD_BASE_URL and ANTHROPIC_API_KEY instead.
"""

import os

import pytest

from triage.core import make_client, triage

from fake_model import FakeModel

BASE_URL = os.environ.get("RECORD_BASE_URL", "http://127.0.0.1:8765")


@pytest.fixture
def recording_target():
    if os.environ.get("RECORD_WITH_FAKE") != "1":
        yield
        return
    fake = FakeModel(['{"category": "billing", "urgency": "high"}'], port=8765).start()
    yield
    fake.stop()


@pytest.mark.vcr
def test_triage_from_a_recorded_reply(recording_target):
    key = os.environ.get("ANTHROPIC_API_KEY", "test-key")
    client = make_client(base_url=BASE_URL, api_key=key, max_retries=0)
    assert triage("I was charged twice!", client) == {"category": "billing", "urgency": "high"}

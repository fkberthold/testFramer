"""Stub the model by URL with pytest-httpx2, when the SUT builds its own client.

The httpx2_mock fixture is a respx router patched into httpx2. A request
that matches no route fails the test, so nothing reaches a live model.
"""

from triage.core import triage

from fake_model import message_body

URL = "https://api.anthropic.com/v1/messages"


def test_triage_with_the_sut_s_own_client(httpx2_mock, monkeypatch):
    monkeypatch.delenv("ANTHROPIC_BASE_URL", raising=False)
    monkeypatch.setenv("ANTHROPIC_API_KEY", "test-key")
    route = httpx2_mock.post(URL).respond(200, json=message_body('{"category": "account", "urgency": "low"}'))
    assert triage("I can't log in.") == {"category": "account", "urgency": "low"}
    assert route.call_count == 1

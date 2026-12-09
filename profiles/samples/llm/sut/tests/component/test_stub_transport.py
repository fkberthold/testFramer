"""Stub the model in process, at the SDK's HTTP transport.

anthropic 2.x sends requests through httpx2. A handler passed as an
httpx2.MockTransport answers them, and no socket opens.
"""

import json

import anthropic
import httpx2
import pytest

from triage.core import TriageError, make_client, triage

from fake_model import message_body


def client_with(handler):
    transport = httpx2.MockTransport(handler)
    return make_client(api_key="test-key", max_retries=0, http_client=anthropic.DefaultHttpxClient(transport=transport))


def test_sends_the_message_and_reads_the_reply():
    seen = []

    def handler(request):
        seen.append(json.loads(request.content))
        return httpx2.Response(200, json=message_body('{"category": "bug", "urgency": "low"}'))

    assert triage("The app crashes.", client_with(handler)) == {"category": "bug", "urgency": "low"}
    assert seen[0]["messages"][0]["content"].endswith("The app crashes.")


@pytest.mark.parametrize("status", [429, 500, 529])
def test_a_failed_call_becomes_a_triage_error(status):
    def handler(request):
        return httpx2.Response(status, json={"type": "error", "error": {"type": "api_error", "message": "x"}})

    with pytest.raises(TriageError, match="model call failed"):
        triage("The app crashes.", client_with(handler))


def test_a_reply_outside_the_labels_becomes_a_triage_error():
    def handler(request):
        return httpx2.Response(200, json=message_body('{"category": "refund", "urgency": "low"}'))

    with pytest.raises(TriageError, match="outside the allowed set"):
        triage("Give me my money back.", client_with(handler))

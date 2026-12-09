"""Tolerate varied replies: assert invariants over many calls, not exact text."""

import pytest

from triage.core import CATEGORIES, URGENCIES, make_client, triage

from conftest import BILLING_HIGH
from fake_model import FakeModel


def test_same_answer_across_twenty_varied_replies(fake_model):
    client = make_client(base_url=fake_model.url, api_key="test-key", max_retries=0)
    results = [triage("I was charged twice!", client) for _ in range(20)]
    assert all(r == {"category": "billing", "urgency": "high"} for r in results)


@pytest.mark.parametrize("seed", range(3))
def test_labels_stay_in_the_allowed_set(seed):
    # Two different answers. The test pins the invariant, not the answer.
    fake = FakeModel(BILLING_HIGH + ['{"category": "bug", "urgency": "low"}'], seed=seed).start()
    try:
        client = make_client(base_url=fake.url, api_key="test-key", max_retries=0)
        for _ in range(10):
            result = triage("The app crashes when I pay.", client)
            assert result["category"] in CATEGORIES
            assert result["urgency"] in URGENCIES
    finally:
        fake.stop()

import pytest

from triage.core import TriageError, parse_reply

from conftest import BILLING_HIGH


@pytest.mark.parametrize("text", BILLING_HIGH)
def test_every_valid_phrasing_gives_the_same_labels(text):
    assert parse_reply(text) == {"category": "billing", "urgency": "high"}


@pytest.mark.parametrize(
    "text",
    ["I think it's billing.", '{"category": "refund", "urgency": "low"}', "{not json}"],
)
def test_unusable_replies_raise(text):
    with pytest.raises(TriageError):
        parse_reply(text)

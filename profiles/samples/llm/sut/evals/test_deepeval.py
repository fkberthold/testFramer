"""DeepEval over the triage SUT, with the SUT talking to the fake model server.

ExactMatchMetric and PatternMatchMetric compare text, so no judge model is
built or called. JsonCorrectnessMetric builds one, so it needs a provider key
even when it never calls it. Run this with
`deepeval test run evals/test_deepeval.py`.
"""

import json
import sys
from pathlib import Path

import pytest
from deepeval import assert_test
from deepeval.metrics import ExactMatchMetric, PatternMatchMetric
from deepeval.test_case import LLMTestCase

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from fake_model import FakeModel  # noqa: E402

from triage.core import make_client, triage  # noqa: E402

MESSAGE = "I was charged twice!"


# Any labels from the allowed set, in the CLI's output shape.
ALLOWED = r'\{"category": "(billing|bug|account|other)", "urgency": "(low|high)"\}'


@pytest.fixture
def fake():
    server = FakeModel(['Sure. Here is the result:\n{"category": "Billing", "urgency": "HIGH"}']).start()
    yield server
    server.stop()


def test_triage_gives_the_expected_labels(fake):
    client = make_client(base_url=fake.url, api_key="test-key", max_retries=0)
    output = json.dumps(triage(MESSAGE, client))
    assert len(fake.requests) == 1
    case = LLMTestCase(
        input=MESSAGE,
        actual_output=output,
        expected_output=json.dumps({"category": "billing", "urgency": "high"}),
    )
    assert_test(case, [ExactMatchMetric(), PatternMatchMetric(pattern=ALLOWED)])

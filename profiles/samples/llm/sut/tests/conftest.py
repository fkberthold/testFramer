import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parent))

from fake_model import FakeModel  # noqa: E402

# Four valid phrasings of one answer, in shapes models produce.
BILLING_HIGH = [
    '{"category": "billing", "urgency": "high"}',
    '```json\n{"urgency": "high", "category": "billing"}\n```',
    'Sure. Here is the result:\n{"category": "Billing", "urgency": "HIGH"}',
    '{\n  "category": "billing",\n  "urgency": "high"\n}\n',
]


@pytest.fixture
def fake_model():
    fake = FakeModel(BILLING_HIGH).start()
    yield fake
    fake.stop()


@pytest.fixture
def vcr_config():
    # Keep the API key out of recorded cassettes.
    return {"filter_headers": ["x-api-key", "authorization"]}

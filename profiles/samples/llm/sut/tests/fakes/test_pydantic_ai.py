"""pydantic-ai's fake models stand in for the model above HTTP.

The agent here plays the part of an SUT built on pydantic-ai. The fakes
answer in process, so the SDK's HTTP, retry and parsing code never runs.
ALLOW_MODEL_REQUESTS = False makes any real model request raise. A named
model builds its provider when the agent is created, so the agent needs a
key even when a fake replaces the model.
"""

from typing import Literal

import pytest

pydantic_ai = pytest.importorskip("pydantic_ai")

from pydantic import BaseModel  # noqa: E402
from pydantic_ai import Agent, models  # noqa: E402
from pydantic_ai.messages import ModelResponse, TextPart  # noqa: E402
from pydantic_ai.models.function import AgentInfo, FunctionModel  # noqa: E402
from pydantic_ai.models.test import TestModel  # noqa: E402

from triage.core import PROMPT, parse_reply  # noqa: E402


class Labels(BaseModel):
    category: Literal["billing", "bug", "account", "other"]
    urgency: Literal["low", "high"]


@pytest.fixture(autouse=True)
def no_real_models(monkeypatch):
    monkeypatch.setattr(models, "ALLOW_MODEL_REQUESTS", False)
    monkeypatch.setenv("ANTHROPIC_API_KEY", "test-key")


def test_testmodel_fills_the_output_schema():
    agent = Agent("anthropic:claude-opus-5-5", output_type=Labels, instructions=PROMPT)
    with agent.override(model=TestModel(custom_output_args={"category": "billing", "urgency": "high"})):
        result = agent.run_sync("I was charged twice!")
    assert result.output == Labels(category="billing", urgency="high")


def test_functionmodel_feeds_a_reply_to_the_parser():
    seen = []

    def reply(messages, info: AgentInfo) -> ModelResponse:
        seen.append(messages)
        return ModelResponse(parts=[TextPart('```json\n{"category": "Billing", "urgency": "HIGH"}\n```')])

    agent = Agent("anthropic:claude-opus-5-5", instructions=PROMPT)
    with agent.override(model=FunctionModel(reply)):
        result = agent.run_sync("I was charged twice!")
    assert parse_reply(result.output) == {"category": "billing", "urgency": "high"}
    assert len(seen) == 1


def test_the_named_model_is_refused_without_the_fake():
    agent = Agent("anthropic:claude-opus-5-5", instructions=PROMPT)
    with pytest.raises(RuntimeError, match="ALLOW_MODEL_REQUESTS is False"):
        agent.run_sync("I was charged twice!")

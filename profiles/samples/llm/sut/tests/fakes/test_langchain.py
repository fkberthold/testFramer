"""LangChain's fake chat models stand in for the model above HTTP.

They answer from a list in process, so no provider package or key is
needed. The SUT's parser still checks what they return.
"""

import pytest

pytest.importorskip("langchain_core")

from langchain_core.language_models import FakeListChatModel, GenericFakeChatModel  # noqa: E402
from langchain_core.messages import AIMessage  # noqa: E402

from triage.core import PROMPT, parse_reply  # noqa: E402


def test_generic_fake_returns_its_messages_in_order():
    model = GenericFakeChatModel(
        messages=iter(
            [
                AIMessage(content='{"category": "billing", "urgency": "high"}'),
                AIMessage(content='Sure.\n{"category": "Bug", "urgency": "LOW"}'),
            ]
        )
    )
    first = model.invoke(PROMPT + "I was charged twice!")
    second = model.invoke(PROMPT + "The app crashes on upload.")
    assert parse_reply(first.content) == {"category": "billing", "urgency": "high"}
    assert parse_reply(second.content) == {"category": "bug", "urgency": "low"}


def test_fake_list_model_cycles_its_responses():
    model = FakeListChatModel(responses=['{"category": "account", "urgency": "low"}'])
    for _ in range(3):
        assert parse_reply(model.invoke("x").content) == {"category": "account", "urgency": "low"}

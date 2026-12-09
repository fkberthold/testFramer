"""Ask a model to triage a support message, then check what it said.

The model's text is untrusted. parse_reply accepts the shapes models
actually produce (bare JSON, JSON in a code fence, JSON after a sentence)
and rejects anything outside the allowed labels.
"""

import json
import os
import re

import anthropic

CATEGORIES = {"billing", "bug", "account", "other"}
URGENCIES = {"low", "high"}
MODEL = os.environ.get("TRIAGE_MODEL", "claude-opus-5-5")

PROMPT = (
    "Classify this support message. Reply with JSON only, like "
    '{"category": "billing", "urgency": "low"}. '
    "category is one of billing, bug, account, other. urgency is low or high.\n\n"
    "Message: "
)

_OBJECT = re.compile(r"\{.*\}", re.DOTALL)


class TriageError(Exception):
    """The model's reply couldn't be used, or the model couldn't be reached."""


def parse_reply(text: str) -> dict:
    match = _OBJECT.search(text)
    if match is None:
        raise TriageError(f"no JSON object in reply: {text!r}")
    try:
        data = json.loads(match.group(0))
    except json.JSONDecodeError as err:
        raise TriageError(f"bad JSON in reply: {err}") from err
    category = str(data.get("category", "")).strip().lower()
    urgency = str(data.get("urgency", "")).strip().lower()
    if category not in CATEGORIES or urgency not in URGENCIES:
        raise TriageError(f"labels outside the allowed set: {data!r}")
    return {"category": category, "urgency": urgency}


def make_client(**options) -> anthropic.Anthropic:
    """Build the client. ANTHROPIC_BASE_URL and ANTHROPIC_API_KEY apply."""
    return anthropic.Anthropic(**options)


def triage(message: str, client: anthropic.Anthropic | None = None) -> dict:
    client = client or make_client()
    try:
        response = client.messages.create(
            model=MODEL,
            max_tokens=256,
            messages=[{"role": "user", "content": PROMPT + message}],
        )
    except anthropic.APIError as err:
        raise TriageError(f"model call failed: {err}") from err
    text = "".join(block.text for block in response.content if block.type == "text")
    return parse_reply(text)

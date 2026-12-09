"""Inspect eval of the whole SUT, not of a model.

The solver calls triage() and the scorer checks the category. Here the SUT
talks to the fake model, so one sample passes and one fails. Point
ANTHROPIC_BASE_URL at a live model to score real replies.
"""

import os
import sys
from pathlib import Path

from inspect_ai import Task, task
from inspect_ai.dataset import Sample
from inspect_ai.scorer import match
from inspect_ai.solver import Generate, TaskState, solver

from triage.core import TriageError, triage

sys.path.insert(0, str(Path(__file__).parent.parent / "tests"))
from fake_model import FakeModel  # noqa: E402


@solver
def run_triage():
    async def solve(state: TaskState, generate: Generate) -> TaskState:
        try:
            state.output.completion = triage(state.input_text)["category"]
        except TriageError as err:
            state.output.completion = f"error: {err}"
        return state

    return solve


@task
def triage_eval():
    if "ANTHROPIC_BASE_URL" not in os.environ:
        fake = FakeModel(['{"category": "billing", "urgency": "high"}']).start()
        os.environ["ANTHROPIC_BASE_URL"] = fake.url
        os.environ.setdefault("ANTHROPIC_API_KEY", "test-key")
    return Task(
        dataset=[
            Sample(input="I was charged twice!", target="billing"),
            Sample(input="The app crashes when I pay.", target="bug"),
        ],
        solver=run_triage(),
        scorer=match(),
    )

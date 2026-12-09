"""promptfoo's exec: provider runs this once for each test case.

It starts the fake model server, runs the triage CLI against it on the
message promptfoo passes first, and prints what the CLI printed. It exits 1
when the fake saw no request, so a CLI that went around the fake can't
pass. No model is called.
"""

import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from fake_model import FakeModel  # noqa: E402

REPLIES = [
    '{"category": "billing", "urgency": "high"}',
    'Sure. Here is the result:\n{"category": "Billing", "urgency": "HIGH"}',
]


def main() -> int:
    message = sys.argv[1]
    fake = FakeModel(REPLIES).start()
    try:
        env = {**os.environ, "ANTHROPIC_BASE_URL": fake.url, "ANTHROPIC_API_KEY": "test-key"}
        run = subprocess.run(
            [sys.executable, "-m", "triage", message], env=env, capture_output=True, text=True, timeout=60
        )
    finally:
        fake.stop()
    if not fake.requests:
        print("the CLI sent no request to the fake model", file=sys.stderr)
        return 1
    if run.returncode != 0:
        print(run.stderr, file=sys.stderr, end="")
        return run.returncode
    print(run.stdout, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())

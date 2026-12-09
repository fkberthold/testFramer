import json
import os
import subprocess
import sys


def run_cli(fake, *args):
    env = {**os.environ, "ANTHROPIC_BASE_URL": fake.url, "ANTHROPIC_API_KEY": "test-key"}
    return subprocess.run(
        [sys.executable, "-m", "triage", *args], env=env, capture_output=True, text=True, timeout=60
    )


def test_cli_prints_the_labels(fake_model):
    run = run_cli(fake_model, "I was charged twice!")
    assert run.returncode == 0, run.stderr
    assert json.loads(run.stdout) == {"category": "billing", "urgency": "high"}
    assert "charged twice" in fake_model.requests[0]["messages"][0]["content"]


def test_cli_reports_a_model_outage(fake_model):
    fake_model.status = 500
    run = run_cli(fake_model, "I was charged twice!")
    assert run.returncode == 1
    assert "model call failed" in run.stderr
    # The SDK retried twice before giving up.
    assert len(fake_model.requests) == 3

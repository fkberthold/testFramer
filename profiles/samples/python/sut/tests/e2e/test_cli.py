import subprocess
import sys


def run_cli(*args):
    return subprocess.run(
        [sys.executable, "-m", "tally", *args],
        capture_output=True,
        text=True,
        check=False,
    )


def test_cli_prints_the_shares():
    result = run_cli("10.00", "3")
    assert result.returncode == 0
    assert result.stdout.split() == ["3.34", "3.33", "3.33"]


def test_cli_exits_2_on_bad_input():
    result = run_cli("ten", "3")
    assert result.returncode == 2
    assert "ten" in result.stderr

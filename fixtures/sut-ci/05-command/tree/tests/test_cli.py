"""The tally command, run the way a user runs it."""

import subprocess
import sys


def write(tmp_path, text):
    path = tmp_path / "text.txt"
    path.write_text(text, encoding="utf-8")
    return str(path)


def test_count_by_name(tmp_path):
    result = subprocess.run(["tally", "count", write(tmp_path, "The cat saw the dog.")],
                            capture_output=True, text=True)
    assert result.returncode == 0
    assert result.stdout.splitlines() == ["the 2", "cat 1", "dog 1", "saw 1"]


def test_top_with_python_m(tmp_path):
    result = subprocess.run([sys.executable, "-m", "tally", "top", "1", write(tmp_path, "a b a")],
                            capture_output=True, text=True)
    assert result.returncode == 0
    assert result.stdout == "a 2\n"


def test_negative_n_exits_2(tmp_path):
    result = subprocess.run([sys.executable, "-m", "tally", "top", "-1", write(tmp_path, "a")],
                            capture_output=True, text=True)
    assert result.returncode == 2
    assert "n must be 0 or more" in result.stderr

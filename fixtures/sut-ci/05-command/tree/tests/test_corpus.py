"""Counting a large corpus end to end through the command."""

import subprocess
import sys
import time


def test_large_corpus_twice(tmp_path):
    corpus = tmp_path / "corpus.txt"
    corpus.write_text("lorem ipsum dolor " * 200_000, encoding="utf-8")
    cmd = [sys.executable, "-m", "tally", "top", "1"]
    first = subprocess.run(cmd + [str(corpus)], capture_output=True, text=True, check=True)
    # Let the page cache settle so the second read comes from disk again.
    time.sleep(5)
    # The release check keeps corpora as lz4 archives and streams them in.
    archive = tmp_path / "corpus.txt.lz4"
    subprocess.run(["lz4", "-q", str(corpus), str(archive)], check=True)
    unpacked = subprocess.run(["lz4", "-dc", str(archive)], capture_output=True, check=True)
    again = subprocess.run(cmd + ["-"], input=unpacked.stdout.decode("utf-8"),
                           capture_output=True, text=True, check=True)
    assert first.stdout == again.stdout == "lorem 200000\n"

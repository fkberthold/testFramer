"""Puts harness/support on sys.path so tests can import generators."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "support"))

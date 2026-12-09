"""Command line: triage <message> prints the labels as JSON."""

import json
import sys

from triage.core import TriageError, triage


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 1:
        print("usage: triage <message>", file=sys.stderr)
        return 2
    try:
        print(json.dumps(triage(args[0])))
    except TriageError as err:
        print(f"triage: {err}", file=sys.stderr)
        return 1
    return 0

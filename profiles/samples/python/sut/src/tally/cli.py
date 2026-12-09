"""Command line: tally <total> <people> prints each share."""

import sys

from tally.core import format_amount, parse_amount, split


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 2:
        print("usage: tally <total> <people>", file=sys.stderr)
        return 2
    try:
        shares = split(parse_amount(args[0]), int(args[1]))
    except ValueError as err:
        print(f"tally: {err}", file=sys.stderr)
        return 2
    print(" ".join(format_amount(s) for s in shares))
    return 0

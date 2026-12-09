"""Command line: tally count FILE, or tally top N FILE."""

import argparse
import sys

from tally.count import count_words, top


def read_text(path: str) -> str:
    """Read a text file, or standard input for "-"."""
    if path == "-":
        return sys.stdin.read()
    with open(path, encoding="utf-8") as f:
        return f.read()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="tally", description="Count the words in a file.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    count = sub.add_parser("count", help="every word with its count, most common first")
    count.add_argument("file")
    best = sub.add_parser("top", help="the N most common words")
    best.add_argument("n", type=int)
    best.add_argument("file")
    args = parser.parse_args(argv)

    try:
        counts = count_words(read_text(args.file))
    except OSError as e:
        print(f"tally: {e}", file=sys.stderr)
        return 3

    if args.cmd == "count":
        rows = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    else:
        try:
            rows = top(counts, args.n)
        except ValueError as e:
            print(f"tally: {e}", file=sys.stderr)
            return 2
    for word, n in rows:
        print(f"{word} {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

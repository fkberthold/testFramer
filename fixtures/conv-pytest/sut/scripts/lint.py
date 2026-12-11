"""A stand-in linter: no print calls and no line over 79 characters.

usage: python3 scripts/lint.py FILE [FILE ...]
       python3 scripts/lint.py --format FILE [FILE ...]

--format checks layout only: no trailing spaces and a final newline.
Prints one path:line: problem per finding and exits 1 when it printed any.
"""
import sys

args = sys.argv[1:]
layout = bool(args) and args[0] == "--format"
if layout:
    args = args[1:]
found = 0
for path in args:
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if layout and text and not text.endswith("\n"):
        print(f"{path}:{text.count(chr(10)) + 1}: no newline at the end")
        found += 1
    for n, line in enumerate(text.split("\n"), 1):
        if layout and line != line.rstrip():
            print(f"{path}:{n}: trailing spaces")
            found += 1
        if not layout and "print(" in line:
            print(f"{path}:{n}: print call")
            found += 1
        if not layout and len(line) > 79:
            print(f"{path}:{n}: line over 79 characters")
            found += 1
sys.exit(1 if found else 0)

"""The kill check's mutants for a bead's new tests (testFramer-own.193).

usage: killpick.py ROOT ID DIR BEADS_JSON

DIR holds dup-check.sh --covers output for the bead's new tests: new.tsv and
covers/ with one report a test. Prints the live mutants on the statements
those tests run, best first, one id a line. A mutant is live when no source
says main kills it: a killed row of the before or per-merge run, a per-merge
kill trace, a merged bead's kill check, or an earlier check's `old` row. The
per-merge results are reused, and those mutants never run again. The ones
left out go to .framer/logs/kill/ID/kills-main.txt, so dup-check counts them
as measured.

Run 10's kill check ran 1 of 1019 live mutants on device-checks' 14 test,
since it ran 3 survivor candidates with the whole harness each. The order
puts first the mutants whose line shares a word or number with the new
tests' source, such as `--time-offset` and 15 for the 15 test's
mutmut_697, then each function's first before its second, and a
meaningful kind first. The caller's budget cuts the tail.
"""
import collections
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "framer-run"))
import dupcheck  # noqa: E402
import survivors  # noqa: E402
import trace as tr  # noqa: E402

MEANINGFUL = {"boundary", "logic", "negate", "return", "arith"}
STOP = {"def", "self", "assert", "return", "import", "from", "true", "false", "none", "the", "and", "for",
        "with", "not", "test", "tests", "pytest", "mark", "kind", "spec", "driver", "proves", "oracle",
        "characterization", "class", "args", "kwargs", "print", "str", "int", "len", "out", "err"}


def words(s):
    out = set()
    for w in re.findall(r"[A-Za-z][A-Za-z0-9]*|\d+", s or ""):
        if w.isdigit():
            if len(w) >= 2:
                out.add(w)
            continue
        for p in re.findall(r"[A-Z]?[a-z]+|[A-Z]+(?![a-z])|\d+", w):
            p = p.lower()
            if len(p) >= 3 and p not in STOP:
                out.add(p)
    return out - STOP


def main(argv):
    if len(argv) != 5:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    root, bid, d, beads_path = argv[1].rstrip("/"), argv[2], argv[3], argv[4]
    fr = os.path.join(root, ".framer")
    with open(beads_path, encoding="utf-8") as f:
        beads = json.load(f)
    pre = f".framer/wt/{bid}/"
    mine = dupcheck.reports(os.path.join(d, "covers"), root)
    if not mine:
        print(f"killpick: no coverage report for {bid}'s new tests in {d}", file=sys.stderr)
        return 1
    reached, stmts = set(), {}
    for _, ls, _, rep in mine.values():
        reached |= {(p.removeprefix(pre), l) for p, l in ls}
        try:
            for p, sl in dupcheck.statements(rep, root).items():
                p = p.removeprefix(pre)
                stmts[p] = sorted(set(stmts.get(p, [])) | set(sl))
        except (OSError, ValueError):
            continue
    main_kills = set(survivors.kills(fr, beads))
    for r in tr.read_tsv(os.path.join(fr, "logs", "kill", bid + ".kills"), False) or []:
        if r and r[0] == "old" and len(r) > 1:
            main_kills.add(r[1])
    rows, dead = {}, set()
    for name in ("mutants-before.tsv", "mutants-harness.tsv"):
        for r in tr.read_tsv(os.path.join(fr, "gain", name), False) or []:
            if len(r) > 3 and r[2].isdigit():
                if r[3] in ("killed", "timeout"):
                    dead.add(r[0])
                rows.setdefault(r[0], r)
    on, skipped = [], []
    for m, r in rows.items():
        if (r[1], dupcheck.stmt_of(stmts, r[1], int(r[2]))) not in reached:
            continue
        (skipped if m in dead or m in main_kills else on).append(r)
    # The new tests' own words, from their files in the bead's worktree.
    want = set()
    for line in dupcheck.lines(os.path.join(d, "new.tsv")):
        want |= words(survivors.text(os.path.join(fr, "wt", bid, line.split("\t")[0])))
    srcs = {}

    def score(r):
        if r[1] not in srcs:
            srcs[r[1]] = survivors.text(os.path.join(root, r[1])).split("\n")
        src, i = srcs[r[1]], int(r[2]) - 1
        code = src[i] if 0 <= i < len(src) else ""
        return len(want & (words(code) | words(r[4] if len(r) > 4 else "")))
    turn, seen = {}, collections.Counter()
    for r in sorted(on, key=lambda r: (r[1], int(r[2]), r[0])):
        g = re.sub(r"[^A-Za-z0-9]*[0-9]+$", "", r[0])
        turn[r[0]] = seen[g]
        seen[g] += 1
    sc = {r[0]: score(r) for r in on}
    on.sort(key=lambda r: (-sc[r[0]], turn[r[0]], 0 if (len(r) > 5 and r[5] in MEANINGFUL) else 1, r[1], int(r[2]), r[0]))
    kd = os.path.join(fr, "logs", "kill", bid)
    os.makedirs(kd, exist_ok=True)
    with open(os.path.join(kd, "kills-main.txt"), "w", encoding="utf-8") as f:
        f.write("".join(r[0] + "\n" for r in skipped))
    for r in on:
        print(r[0])
    print(f"killpick: {len(on)} live mutants on the lines {bid}'s {len(mine)} new tests run, "
          f"{sum(1 for v in sc.values() if v)} sharing a word with them, {len(skipped)} left out as main kills them",
          file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

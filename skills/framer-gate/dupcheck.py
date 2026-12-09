"""dup-check.sh's measure: what each new test adds over main (testFramer-own.174).

usage: dupcheck.py ROOT ID DIR

DIR holds trace.sh covers' output for the bead's new tests (covers/<n>.id,
reports, JUnit, logs) and new.tsv, file TAB test. See dup-check.sh.
"""
import bisect
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "framer-run"))
import trace as tr  # noqa: E402


def reports(cdir, root):
    """{test id: (lines, branches)} for each good report in cdir, as (file, n) sets."""
    out = {}
    for idf in glob.glob(os.path.join(cdir, "*.id")):
        stem = idf[:-3]
        rep = next((stem + e for e in (".json", ".info") if os.path.isfile(stem + e)), None)
        if rep is None or tr.junit_trouble(stem + ".xml"):
            continue
        with open(idf, encoding="utf-8") as f:
            t = f.read().strip()
        try:
            h = {p: v for p, v in tr.report_hits(rep, root).items() if tr.sut_file(p) and v[0]}
        except (OSError, ValueError):
            continue
        if h:
            out[t] = (os.path.getmtime(rep), {(p, l) for p, (ls, _) in h.items() for l in ls},
                      {(p, a) for p, (_, bs) in h.items() for a in bs}, rep)
    return out


def statements(rep, root):
    """{file: sorted statement lines} from a coverage.py JSON (run and missed) or lcov (DA) report."""
    out = {}
    with open(rep, encoding="utf-8") as f:
        text = f.read()
    if text.lstrip().startswith("{"):
        for p, v in json.loads(text).get("files", {}).items():
            out[tr.norm_path(p, root)] = set(v.get("executed_lines", [])) | set(v.get("missing_lines", []))
    else:
        cur = None
        for line in text.split("\n"):
            if line.startswith("SF:"):
                cur = out.setdefault(tr.norm_path(line[3:].strip(), root), set())
            elif cur is not None and line.startswith("DA:"):
                cur.add(int(line[3:].split(",")[0]))
    return {p: sorted(v) for p, v in out.items()}


def stmt_of(stmts, path, line):
    """The statement a mutant's line belongs to: the last statement line at or before it.
    Coverage names a statement by its first line, a mutation tool by the line it changed."""
    ls = stmts.get(path)
    if not ls:
        return line
    i = bisect.bisect_right(ls, line)
    return ls[i - 1] if i else line


def lines(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip()]
    except OSError:
        return []


def main(argv):
    if len(argv) != 4:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    root, bid, d = argv[1].rstrip("/"), argv[2], argv[3]
    fr = os.path.join(root, ".framer")
    with open(os.path.join(d, "new.tsv"), encoding="utf-8") as f:
        new = [tuple(l.rstrip("\n").split("\t", 1)) for l in f if "\t" in l]
    # Main's footprint: the newest good report of each test on main.
    on_main = {f"{p['file']}::{p['test']}" for p in tr.traced(root)}
    best = {}
    for cdir in [os.path.join(fr, "logs", "trace", "covers")] + glob.glob(os.path.join(fr, "logs", "mutation", "inc", "covers", "*", "covers")):
        for t, v in reports(cdir, root).items():
            if t in on_main and (t not in best or v[0] > best[t][0]):
                best[t] = v
    main_lines = set().union(*(v[1] for v in best.values())) if best else set()
    main_br = set().union(*(v[2] for v in best.values())) if best else set()
    # The new tests' own runs, and why any recorded nothing.
    errs = {}
    for r in tr.read_tsv(os.path.join(d, "covers.tsv")) or []:
        if len(r) > 6 and r[6].startswith("error"):
            errs[r[0]] = r[6]
    mine = reports(os.path.join(d, "covers"), root)
    pre = f".framer/wt/{bid}/"
    stmts = {}
    for v in mine.values():
        try:
            for p, ls in statements(v[3], root).items():
                stmts[p.removeprefix(pre)] = sorted(set(stmts.get(p.removeprefix(pre), [])) | set(ls))
        except (OSError, ValueError):
            continue
    # Kills: kill-check's rows, new or old, mutant, file, class::name.
    kills = tr.read_tsv(os.path.join(fr, "logs", "kill", bid + ".kills"), False) or []
    old = {r[1] for r in kills if r[0] == "old"}
    # Mutants the kill check left out since main already kills them (.193).
    old |= set(lines(os.path.join(fr, "logs", "kill", bid, "kills-main.txt")))
    # A test is redundant only when measured (.184). Its kills are known
    # once the kill check ran every mutant on its lines that main doesn't
    # kill. A mutant main kills can't be a unique kill.
    live, have_mutants = {}, False
    for name in ("mutants-before.tsv", "mutants-harness.tsv"):
        rows = tr.read_tsv(os.path.join(fr, "gain", name), False)
        if rows is None:
            continue
        have_mutants = True
        for r in rows:
            if len(r) > 3 and r[2].isdigit():
                if r[3] in ("killed", "timeout") or r[0] in old:
                    live.pop(r[0], None)
                else:
                    live[r[0]] = (r[1], int(r[2]))
    on_line = {}
    for m, (p, l) in live.items():
        on_line.setdefault((p, stmt_of(stmts, p, l)), set()).add(m)
    ran = set(lines(os.path.join(fr, "logs", "kill", bid, "kills-ran.txt")))
    # A checked-decision bead's test catches probes no test on main checks,
    # from writer.py check's rows (testFramer-6ew.2). It covers lines main
    # already runs, so that catch is what it adds.
    caught = {}
    for r in tr.read_tsv(os.path.join(fr, "logs", "kill", bid + ".probes"), False) or []:
        if len(r) >= 3 and r[0] == "caught" and "::" in r[2]:
            caught.setdefault(tuple(r[2].split("::", 1)), set()).add(r[1])
    # check-tests' xfail lines: a strict xfail pins a bug, so it stays.
    strict = set()
    for l in lines(os.path.join(fr, "logs", f"gate-{bid}.tests")):
        m = re.match(r"xfail: (\S+?):\d+ (\S+): strict", l)
        if m:
            strict.add((m.group(1), m.group(2)))
    rc, n_main = 0, len(best)
    print(f"dup-check: main's footprint from {n_main} of {len(on_main)} tests on main")
    for f, t in new:
        rid = f".framer/wt/{bid}/{f}::{t}"
        if rid in errs or rid not in mine:
            print(f"dup-check: couldn't measure {f}::{t}: {errs.get(rid, 'error: no report')}")
            rc = 2
            continue
        _, ls, bs, _ = mine[rid]
        # Report paths come from the worktree, so map them back to main's.
        ls = {(p.removeprefix(pre), l) for p, l in ls}
        bs = {(p.removeprefix(pre), a) for p, a in bs}
        nl, nb = len(ls - main_lines), len(bs - main_br)
        uk = {r[1] for r in kills if r[0] == "new" and r[1] not in old and len(r) > 3
              and tr.junit_key_matches(*r[3].rsplit("::", 1), f, t)}
        mine_live = set().union(*(on_line.get(x, set()) for x in ls)) if ls else set()
        if nl or nb or uk:
            print(f"ok: {f}::{t} adds {nl} lines, {nb} branches and {len(uk)} kills over main")
        elif caught.get((f, t)):
            n_p = len(caught[(f, t)])
            print(f"ok: {f}::{t} catches {n_p} probe{'s' if n_p > 1 else ''} by an assert that no test on main checks")
        elif (f, t.split("::")[-1]) in strict:
            print(f"ok: {f}::{t} is a strict expected failure, which pins a bug, so it isn't judged redundant")
        elif not have_mutants:
            print(f"unmeasured: {f}::{t} adds no line or branch over main, and there's no mutation data for its lines, so it can't be judged")
        elif mine_live - ran:
            print(f"unmeasured: {f}::{t} adds no line or branch over main, and the kill check ran {len(mine_live & ran)} of the "
                  f"{len(mine_live)} live mutants on its lines, so it can't be judged")
        else:
            print(f"redundant: {f}::{t} adds no unique kill and no line or branch main's {n_main} tests don't run")
            rc = max(rc, 1) if rc != 2 else 2
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv))

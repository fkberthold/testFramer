#!/usr/bin/env python3
"""Render the build docs whole from facts and prose records.

usage: docs-render.py ROOT recon           RECON.md whole, once report.md is final
       docs-render.py ROOT merged          RECON.md and BUILD.md whole, and the Updated lines of guide.md and questions.md
       docs-render.py ROOT final           the same, plus PRESENT.md whole
       docs-render.py ROOT close           prose slots still pending say the budget cut them

In run 9 a model wrote every per-merge row and rewrote BUILD.md and
PRESENT.md whole at wrap. The docs lagged about a minute a merge and wrap's
docs ran 10 minutes (testFramer-own.150). Then a script edited BUILD's rows
in place and left the agent's typed rows alone, and run 12's BUILD said
0 merged beside 10 Done rows (testFramer-y7n).

Now RECON.md, BUILD.md and PRESENT.md are only rendered (docs_layout.py,
testFramer-y7n.4, .5). Run 12's RECON.md was typed at 03:16 and still
said 17 entries, 10 picks and every plan row Planned at T+82. Each run rebuilds .framer/docs/facts.json, then writes
each doc whole from its layout, the facts and the docs agent's prose
records. Nothing in the old markdown survives a render. A run takes a
second and reads the latest state, so one run covers every merge since the
last. guide.md and questions.md stay agent-edited markdown, and this script
only moves their Updated lines.
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import docs_layout  # noqa: E402
import facts as factlib  # noqa: E402

PENDING = docs_layout.PENDING
CUT = docs_layout.CUT


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def write(path, text):
    """Replace the file in one rename, so a reader never sees half of it."""
    if read(path) == text:
        return False
    tmp = path + ".render.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)
    return True


def guide_lines(root, facts):
    """The Updated lines of guide.md and questions.md name every merged bead, in merge order."""
    fr = os.path.join(root, ".framer")

    def v(key):
        return (facts.get(key) or {}).get("value")
    ids = [k.split(".")[1] for k in facts if re.match(r"^bead\.[^.]+\.status$", k) and v(k) == "closed"]
    if not ids:
        return
    ids.sort(key=lambda i: (v(f"merge.{i}.minute") if v(f"merge.{i}.minute") is not None else 9999, i))
    start = factlib.num(factlib.env_file(os.path.join(fr, "run.env")).get("BUILD_START") or "") or 0
    t = max(0, (int(time.time()) - start) // 60) if start else 0
    last = ids[-1]
    for name, line in (("guide.md", f"Updated: T+{t} after {last}, {len(ids)} of {v('beads.total')} beads merged. "
                                    f"Merged: {' '.join(ids)}"),
                       ("questions.md", f"Updated: T+{t} after {last}. Merged: {' '.join(ids)}")):
        path = os.path.join(fr, name)
        text = read(path)
        if not text:
            continue
        old = re.search(r"^Updated: .*$", text, re.M)
        if old:
            # The minute moves only when the merged set does, so a rerun changes nothing.
            if old.group(0).endswith("Merged: " + " ".join(ids)):
                continue
            text = text[:old.start()] + line + text[old.end():]
        else:
            text = re.sub(r"^(# .*\n)", r"\1\n" + line + "\n", text, count=1)
        write(path, text)


def render_build(root):
    """BUILD.md from layouts/BUILD.json, once the plan is in or the doc exists.

    Before go there's no plan and nothing to build, so no BUILD.md appears."""
    fr = os.path.join(root, ".framer")
    if os.path.isfile(os.path.join(fr, "plan.json")) or os.path.isfile(os.path.join(fr, "BUILD.md")):
        docs_layout.write(root, "BUILD")


def render_recon(root):
    """RECON.md from layouts/RECON.json, once report.md is final or the doc exists.

    framer-recon renders it when the report goes final, before any pick is
    shown. framer.sh renders it again after a pick, a record and a merge, so
    its counts and plan rows follow the run."""
    fr = os.path.join(root, ".framer")
    final = re.match(r"STATUS: final", read(os.path.join(fr, "report.md")))
    if final or os.path.isfile(os.path.join(fr, "RECON.md")):
        docs_layout.write(root, "RECON")


def close(root):
    """Slots the docs pass didn't reach say so, so no marker is left. A replay
    (.framer/replay.env, from checkpoint.sh restore) runs wrap's scripted steps
    only, so it says that, not that the budget cut them (testFramer-94u).
    Roll-forward 7's PRESENT showed 10 sections pending. BUILD and PRESENT
    render their empty slots from .framer/docs/closed."""
    fr = os.path.join(root, ".framer")
    replay = os.path.exists(os.path.join(fr, "replay.env"))
    os.makedirs(os.path.join(fr, "docs"), exist_ok=True)
    with open(os.path.join(fr, "docs", "closed"), "w", encoding="utf-8") as f:
        f.write("replay\n" if replay else "budget\n")
    for doc in ("RECON", "BUILD", "PRESENT"):
        if os.path.isfile(os.path.join(fr, doc + ".md")):
            docs_layout.write(root, doc)
    for name in ("guide.md", "questions.md"):
        path = os.path.join(fr, name)
        text = read(path)
        if PENDING in text:
            write(path, text.replace(PENDING, docs_layout.REPLAY_CUT if replay else CUT))


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("recon", "merged", "final", "close"):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        sys.exit(2)
    root, mode = sys.argv[1], sys.argv[2]
    if not os.path.isabs(root):
        print("docs-render.py: the root must be an absolute path, got %r" % root, file=sys.stderr)
        sys.exit(2)
    facts = factlib.collect(root)
    factlib.write(root, facts)
    if mode == "close":
        close(root)
        return
    render_recon(root)
    if mode == "recon":
        return
    render_build(root)
    guide_lines(root, facts)
    if mode == "final":
        # PRESENT.md whole, from layouts/PRESENT.json and prose/PRESENT.json (testFramer-y7n).
        docs_layout.write(root, "PRESENT")


if __name__ == "__main__":
    main()

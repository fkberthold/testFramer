#!/usr/bin/env python3
"""Put a folder outside the run on the SUT's Python import path.

usage: sutpath.py add ROOT DIR REASON...
       sutpath.py list ROOT

bond_pricing imports isda_daycounters for its date mode, and doesn't
declare it. That module is on GitHub, not PyPI, and has no setup.py. With
it on the path all 29 doctests pass, without it 5 fail. The user brought
ISDA date mode into scope on 2026-12-09 (testFramer-qkr).

add writes three lines to ROOT/.framer/test.env: a `# sut-path: DIR | REASON`
mark and lines that append DIR to PYTHONPATH and FRAMER_SUT_PYTHONPATH
once. Every run of the SUT's code sources test.env: sut-env.sh (the tests,
coverage, mutation and slow runs), harness/run, trace.sh, checked.py and
writer.py's kill checks. test.env is tracked, so a gate worktree has it too.
devbox run sets PYTHONPATH to its Python's site-packages, so the run's
devbox.json init_hook appends FRAMER_SUT_PYTHONPATH back. In the VM proof
the 5 ISDA doctests failed under devbox run until it did. DIR must exist
and sit outside ROOT, so its source never lands in the run.

list prints each mark's folder and reason.
"""
import os
import sys

MARK = "# sut-path: "


def env_file(root):
    return os.path.join(root, ".framer", "test.env")


def entries(root):
    """[(dir, reason)] from test.env's marks."""
    out = []
    try:
        with open(env_file(root), encoding="utf-8") as f:
            for line in f:
                if line.startswith(MARK):
                    d, _, why = line[len(MARK):].rstrip("\n").partition(" | ")
                    out.append((d.strip(), why.strip()))
    except OSError:
        pass
    return out


def cmd_add(root, d, reason):
    root = os.path.realpath(root)
    d = os.path.realpath(os.path.expanduser(d))
    reason = " ".join(reason.split())
    if not os.path.isdir(d):
        print("sutpath: %s isn't a folder" % d, file=sys.stderr)
        return 1
    if d == root or d.startswith(root + os.sep):
        print("sutpath: %s is inside the run. Keep it outside, so its source never lands in the run." % d,
              file=sys.stderr)
        return 1
    if any(e[0] == d for e in entries(root)):
        print("SUT-PATH: %s is already on the SUT's import path, in .framer/test.env" % d)
        return 0
    os.makedirs(os.path.dirname(env_file(root)), exist_ok=True)
    with open(env_file(root), "a", encoding="utf-8") as f:
        f.write("%s%s | %s\n" % (MARK, d, reason))
        for var in ("FRAMER_SUT_PYTHONPATH", "PYTHONPATH"):
            f.write('case ":${%s:-}:" in *":%s:"*) ;; *) export %s="${%s:+$%s:}%s" ;; esac\n'
                    % (var, d, var, var, var, d))
    print("SUT-PATH: %s on the SUT's import path, in .framer/test.env (%s)" % (d, reason))
    return 0


def main(a):
    if len(a) >= 4 and a[0] == "add":
        return cmd_add(a[1], a[2], " ".join(a[3:]))
    if len(a) == 2 and a[0] == "list":
        for d, why in entries(a[1]):
            print("%s\t%s" % (d, why))
        return 0
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

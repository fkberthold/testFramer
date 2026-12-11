"""Rank a SUT's fix commits as sources of intent (testFramer-6w8.10).

usage: history.py [--root ROOT] [--diffs DIR] GITDIR [PREFIX]
       history.py refs < MESSAGES

history.sh runs this. A fix commit names a behavior that broke, so it is an
intent entry with a source, the way a changelog line is. The history lane
reads the top rows with their diffs and the linked issues in
.framer/history/github.json, and writes the expectations entries.

Columns, best first:
  rank              1 is the best source
  sha, date         the commit's short sha and commit date
  kind              fix, or revert for a commit that undid another
  fix_without_test  1 when the commit changed no test file
  weak              uncovered lines plus surviving mutants in the functions
                    the commit touched, at HEAD, or in its files past the
                    diff cap. "-" with no coverage or mutation file to read
  linked            issue and pull request numbers: #N, GH-N, issue and pull
                    URLs, the PR of a merge, and the issues a linked PR
                    closes per github.json. "-" for none
  files             SUT code files the commit changed that HEAD still has
  tests             test files it changed, "-" for none
  functions         functions its hunks changed, top rows only, else "-"
  subject           the first line of the message

A fix is a commit whose message names a fix, bug, regression, revert, crash
or closed issue, as hotspots.sh counts them. It counts only when it changed
a code file HEAD still has. Bot and dependency commits, and fixes to typos,
lint, formatting, docs or types, are left out. The history is first-parent,
so a merged branch is one row with all its files, as in hotspots.sh.

refs reads commit messages, newest first, each ended by a 0x1e byte, and
prints each issue or pull request number they name, once, as number TAB
commit for one a fix commit names and number TAB ref for the rest, the
commit ones first. history-fetch.sh runs it on the host to pick the issues
to fetch, with the same fix and noise rules as the ranking.

Ranking: fix_without_test, then weak, then linked, then the newest. Every row
first ranks with weak counted over its whole files. The top HISTORY_DIFFS
rows then get their diffs, functions and per-function weak, and rank again
among themselves. Only their blobs are fetched, in one batch on a blobless
clone, and no rename detection runs.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

TEST = re.compile(
    r"(^|/)(tests?|specs?|__tests__|testdata|fixtures)/|(^|/)(test_[^/]*|conftest\.py)$"
    r"|_test\.[A-Za-z]+$|\.(test|spec)\.[A-Za-z]+$|(Test|Tests|Spec)\.[A-Za-z]+$"
)
SKIP = re.compile(
    r"(^|/)(docs?|examples?|demos?|samples?|vendor|third_party|node_modules|dist|build|site-packages)/"
)
CODE = re.compile(
    r"\.(py|pyx|js|jsx|mjs|cjs|ts|tsx|go|rs|java|kt|kts|scala|sc|cs|fs|vb|rb|php|ex|exs|erl"
    r"|c|h|cc|cpp|cxx|hpp|hh|m|mm|swift|dart|lua|pl|pm|clj|cljs|hs|ml|sql|vue|svelte)$"
)
FIX = re.compile(
    r"(^|[^a-z])(fix|fixes|fixed|fixing|bugfix|hotfix|bug|bugs|regression|revert|reverts|reverted"
    r"|crash|crashes|broken|incorrect)([^a-z]|$)|(close[sd]?|fix(e[sd])?|resolve[sd]?) #[0-9]+"
)
# Version and packaging files hold no behavior a test could check.
NONCODE = re.compile(r"(^|/)(_?version|__version__|__about__|setup|noxfile)\.py$|(^|/)_?version\.[a-z]+$")
BOT = re.compile(r"\[bot\]|renovate|dependabot|pre-commit-ci|github-actions")
DEP = re.compile(
    r"^(lock file maintenance|update (all )?dependenc|update .* docker tag|bump |chore\(deps"
    r"|(fix|build)\(deps|\[pre-commit\.ci\]|pre-commit autoupdate)|^[^ ]*/(renovate|dependabot)/"
)
# A fix to these changes no behavior a test could check.
NOISE = re.compile(
    r"(^|[^a-z])(typos?|spelling|whitespace|lint|linting|linter|flake8|pylint|ruff|mypy|isort"
    r"|prettier|eslint|pre-commit|docstrings?|type hints?|typing)([^a-z]|$)"
    r"|^(fix|fixes|fixed|fixing)(\([^)]*\))?:? (the |a |some )?(format|formatting|style|docs?"
    r"|documentation|comments?|readme|changelog|ci|links?|examples?|badges?)([^a-z]|$)"
    r"|^(docs|style|ci|chore|test|tests|build)(\([^)]*\))?!?:"
)
REF = re.compile(r"(?<![\w/&.-])(?:#|gh-)(\d{1,7})(?!\d)", re.I)
REF_URL = re.compile(r"github\.com/[\w.-]+/[\w.-]+/(?:issues|pull)/(\d{1,7})(?!\d)")
MERGE_PR = re.compile(r"^Merge pull request #[0-9]+ from ")

# Git's built-in hunk header rules for the languages that have one. The
# default rule misses an indented method.
DRIVERS = {
    "py": "python", "pyx": "python", "go": "golang", "rs": "rust", "java": "java",
    "kt": "kotlin", "kts": "kotlin", "cs": "csharp", "rb": "ruby", "php": "php",
    "pl": "perl", "pm": "perl", "ex": "elixir", "exs": "elixir", "c": "cpp", "h": "cpp",
    "cc": "cpp", "cpp": "cpp", "cxx": "cpp", "hpp": "cpp", "hh": "cpp", "m": "objc",
    "mm": "objc", "scala": "java", "swift": "cpp", "dart": "cpp",
}

KEYWORDS = {
    "if", "for", "while", "switch", "catch", "return", "function", "func", "def", "fn",
    "else", "elif", "new", "throw", "await", "yield", "with", "do", "try", "sizeof", "print",
}
DEFS = [
    # def, func (with a Go receiver), function, fn, sub, class and the like
    re.compile(
        r"^\s*(?:export\s+)?(?:default\s+)?(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?"
        r"(?:function\*?|def|func|fn|sub|class|module|struct|interface|trait|impl|object)(?![\w$])\s*"
        r"(?:\([^)]*\)\s*)?([A-Za-z_$][\w$]*)"
    ),
    # const name = (...) => or = function
    re.compile(
        r"^\s*(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?"
        r"(?:function\b|\([^)]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)"
    ),
    # a typed method: modifiers, a type, then the name and its arguments.
    # A statement such as return f(x) or raise E(x) isn't one.
    re.compile(
        r"^\s*(?:(?:public|private|protected|internal|static|final|abstract|override|virtual"
        r"|async|synchronized|inline|unsafe|extern|const)\s+)*"
        r"(?!(?:return|raise|throw|new|await|yield|else|elif|print|assert|del|not|and|or|in|is"
        r"|case|delete|typeof|echo|puts|go|defer|lambda|if|while|for|with|except|catch)\b)"
        r"[\w<>\[\],.?*&:]+\s+(?:[A-Za-z_]\w*::)*([A-Za-z_]\w*)\s*\([^;]*$"
    ),
    # a method in a class body: name(args) {
    re.compile(r"^\s*(?:async\s+)?(?:static\s+)?([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*\{\s*$"),
]
CLOSER = re.compile(r"^\s*([}\])]|end\b)")


def die(msg, code=1):
    print(f"history.sh: {msg}", file=sys.stderr)
    sys.exit(code)


def git(gitdir, *args, stdin=None, check=True, env=None):
    r = subprocess.run(
        ["git", "-C", gitdir, *args], input=stdin, capture_output=True,
        text=True, errors="replace", env=env,
    )
    if check and r.returncode != 0:
        die(f"git {' '.join(args[:3])} failed: {r.stderr.strip()[:200]}")
    return r.stdout


def def_name(line):
    """The name a definition line defines, or None."""
    for rx in DEFS:
        m = rx.match(line)
        if m and m.group(1) not in KEYWORDS:
            return m.group(1)
    return None


def indent(line):
    s = line.expandtabs(4)
    return len(s) - len(s.lstrip())


def refs(text):
    seen = []
    for m in list(REF.finditer(text)) + list(REF_URL.finditer(text)):
        n = int(m.group(1))
        if n > 0 and n not in seen:
            seen.append(n)
    return seen


def read_log(gitdir, present):
    """Every first-parent commit as a dict, newest first, and the count read."""
    out = git(
        gitdir, "log", "--first-parent", "-m", "--no-renames", "--name-only",
        "--format=%x1e%H%x1f%h%x1f%ct%x1f%cs%x1f%an%x1f%ae%x1f%B%x1f", "HEAD",
    )
    rows, total = [], 0
    for rec in out.split("\x1e")[1:]:
        f = rec.split("\x1f")
        if len(f) < 8:
            continue
        total += 1
        sha, short, ct, cs, an, ae, msg, names = f[:8]
        if BOT.search(f"{an} {ae}".lower()):
            continue
        subject = msg.strip().split("\n", 1)[0].strip()
        if not is_fix(msg):
            continue
        changed = [n for n in names.split("\n") if n.strip()]
        files = [n for n in changed if n in present]
        if not files:
            continue
        tests = [n for n in changed if TEST.search(n)]
        kind = "revert" if re.match(r'revert\b', subject, re.I) else "fix"
        rows.append({
            "sha": sha, "short": short, "ct": int(ct), "date": cs, "kind": kind,
            "subject": subject.replace("\t", " "), "msg": msg.strip(), "files": files,
            "tests": tests, "linked": refs(msg), "functions": None, "weak": 0,
        })
    return rows, total


def missing_lines(spec):
    out = set()
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        a, _, b = part.partition("-")
        try:
            lo, hi = int(a), int(b or a)
        except ValueError:
            continue
        out.update(range(lo, hi + 1))
    return out


def read_weak(root):
    """Uncovered lines and surviving mutant lines per file, and what was read."""
    gain = Path(root) / ".framer" / "gain"
    miss, surv, used = {}, {}, []
    cov = gain / "before.tsv"
    if cov.is_file():
        used.append("coverage")
        for line in cov.read_text(errors="replace").splitlines():
            c = line.split("\t")
            if line.startswith("#") or len(c) < 4:
                continue
            miss[c[0]] = missing_lines(c[3])
    tri, raw = gain / "survivors-before.tsv", gain / "mutants-before.tsv"
    if tri.is_file() or raw.is_file():
        used.append("mutation")
    for line in (tri.read_text(errors="replace").splitlines() if tri.is_file() else []):
        c = line.split("\t") + [""] * 7
        if line.startswith("#") or c[4] == "wording-only" or c[5] == "likely":
            continue
        if c[2].isdigit():
            surv.setdefault(c[1], []).append(int(c[2]))
    if not tri.is_file() and raw.is_file():
        for line in raw.read_text(errors="replace").splitlines():
            c = line.split("\t")
            if not line.startswith("#") and len(c) >= 4 and c[3] == "survived" and c[2].isdigit():
                surv.setdefault(c[1], []).append(int(c[2]))
    return miss, surv, used


def weak_in(path, lo, hi, miss, surv):
    m = miss.get(path, set())
    s = surv.get(path, [])
    if lo is None:
        return len(m) + len(s)
    return sum(1 for n in m if lo <= n <= hi) + sum(1 for n in s if lo <= n <= hi)


def func_range(lines, name):
    """The first and last line, 1-based, of the first definition of name."""
    for i, line in enumerate(lines):
        if def_name(line) != name:
            continue
        ind, end = indent(line), len(lines)
        for j in range(i + 1, len(lines)):
            if not lines[j].strip():
                continue
            if indent(lines[j]) <= ind:
                end = j + 1 if CLOSER.match(lines[j]) else j
                break
        while end > i + 1 and not lines[end - 1].strip():
            end -= 1
        return i + 1, end
    return None


def hunk_functions(patch, code_files):
    """(file, function) pairs the patch's changed lines sit in, in order."""
    out, cur_file, cur, cur_ind = [], None, None, -1
    for line in patch.split("\n"):
        if line.startswith("diff --git "):
            cur_file, cur = None, None
            continue
        if line.startswith("+++ "):
            p = line[4:].strip()
            cur_file = p[2:] if p.startswith("b/") else None
            continue
        if line.startswith("--- ") and cur_file is None:
            p = line[4:].strip()
            if p.startswith("a/"):
                cur_file = p[2:]
            continue
        if cur_file not in code_files:
            continue
        if line.startswith("@@"):
            head = line.split("@@", 2)[2] if line.count("@@") >= 2 else ""
            head = head[1:] if head.startswith(" ") else head
            cur = def_name(head)
            cur_ind = indent(head) if cur else -1
            continue
        if not line or line[0] not in " +-":
            continue
        text, changed = line[1:], line[0] in "+-"
        if text.strip():
            name = def_name(text)
            if name:
                cur, cur_ind = name, indent(text)
            elif cur and indent(text) <= cur_ind:
                if CLOSER.match(text):
                    if changed and (cur_file, cur) not in out:
                        out.append((cur_file, cur))
                    cur = None
                    continue
                cur = None
        if changed and cur and text.strip() and (cur_file, cur) not in out:
            out.append((cur_file, cur))
    return out


def prefetch(gitdir, top, want):
    """Fetch the top rows' blobs in one batch when the clone is blobless."""
    remotes = git(gitdir, "config", "--get-regexp", r"^remote\..*\.promisor$", check=False)
    remote = next((ln.split()[0][7:-9] for ln in remotes.splitlines() if ln.split()[-1] == "true"), None)
    if not remote or not top:
        return
    raw = git(
        gitdir, "log", "--no-walk=unsorted", "--first-parent", "-m", "--no-renames", "--raw",
        "--no-abbrev", "--format=%x1e%H", *[r["sha"] for r in top], check=False,
    )
    oids = set()
    for rec in raw.split("\x1e")[1:]:
        sha, _, body = rec.partition("\n")
        for ln in body.splitlines():
            if not ln.startswith(":") or "\t" not in ln:
                continue
            meta, path = ln.split("\t", 1)
            if path not in want.get(sha.strip(), ()):
                continue
            for oid in meta.split()[2:4]:
                if oid.strip("0"):
                    oids.add(oid)
    if oids:
        git(
            gitdir, "-c", "fetch.negotiationAlgorithm=noop", "fetch", "-q", "--no-tags",
            "--no-write-fetch-head", "--recurse-submodules=no", "--filter=blob:none", remote,
            "--stdin", stdin="\n".join(sorted(oids)) + "\n", check=False,
        )


def diff_of(gitdir, sha, paths, attrs):
    return git(
        gitdir, "-c", f"core.attributesFile={attrs}", "log", "-1", "-p", "--first-parent", "-m",
        "--no-renames", "--format=", sha, "--", *paths, check=False,
    )


def write_diff(dest, row, prefix, patch, cap):
    lines = patch.rstrip("\n").split("\n") if patch.strip() else []
    body = "\n".join("    " + ln if ln else "" for ln in row["msg"].split("\n"))
    head = [
        f"commit {row['sha']}",
        f"Date: {row['date']}",
        f"Linked: {','.join(map(str, row['linked'])) or '-'}",
        f"Files: {' '.join(prefix + f for f in row['files'])}",
        "",
        body,
        "",
    ]
    if len(lines) > cap:
        lines = lines[:cap] + [f"... {len(lines) - cap} more lines, see git show {row['short']}"]
    (Path(dest) / f"{row['short']}.diff").write_text("\n".join(head + lines) + "\n")


def key(r):
    return (-(not r["tests"]), -r["weak"], -(bool(r["linked"])), -r["ct"])


def is_fix(msg):
    low = MERGE_PR.sub("", msg.strip()).lower()
    first = low.split("\n", 1)[0]
    subject = msg.strip().split("\n", 1)[0].strip().lower()
    return bool(FIX.search(low)) and not DEP.search(first) and not NOISE.search(subject)


def print_refs(text):
    fix, other = [], []
    for msg in text.split("\x1e"):
        if not msg.strip():
            continue
        dest = fix if is_fix(msg) else other
        for n in refs(msg):
            if n not in fix and n not in other:
                dest.append(n)
    for n in fix:
        print(f"{n}\tcommit")
    for n in other:
        print(f"{n}\tref")


def main(argv):
    if argv[:1] == ["refs"]:
        print_refs(sys.stdin.read())
        return
    root = diffs = None
    args = []
    it = iter(argv)
    for a in it:
        if a in ("--root", "--diffs"):
            v = next(it, None)
            if v is None:
                die(f"{a} needs a value", 2)
            if a == "--root":
                root = v
            else:
                diffs = v
        elif a.startswith("-") and a != "-":
            die(f"unknown option {a}", 2)
        else:
            args.append(a)
    if not 1 <= len(args) <= 2:
        print("usage: history.sh [--root ROOT] [--diffs DIR] <git dir> [<prefix>]", file=sys.stderr)
        sys.exit(2)
    if root is not None and not Path(root).is_dir():
        die(f"--root {root} isn't a directory", 2)
    gitdir = args[0]
    prefix = args[1].rstrip("/") + "/" if len(args) == 2 and args[1] else ""
    if subprocess.run(["git", "-C", gitdir, "rev-parse", "-q", "--verify", "HEAD"],
                      capture_output=True).returncode != 0:
        die(f"{gitdir} has no history: no commits, or not a git repo")
    ndiffs = int(os.environ.get("HISTORY_DIFFS", "40"))
    nmax = int(os.environ.get("HISTORY_MAX", "300"))
    cap = int(os.environ.get("HISTORY_DIFF_LINES", "400"))

    present = {
        p for p in git(gitdir, "ls-tree", "-r", "--name-only", "HEAD").split("\n")
        if CODE.search(p) and not TEST.search(p) and not SKIP.search(p) and not NONCODE.search(p)
    }
    rows, total = read_log(gitdir, present)

    if root:
        gh = Path(root) / ".framer" / "history" / "github.json"
        try:
            items = json.loads(gh.read_text()).get("items", []) if gh.is_file() else []
        except (OSError, ValueError):
            items = []
        closes = {i.get("number"): i.get("closes") or [] for i in items if i.get("kind") == "pr"}
        for r in rows:
            for n in list(r["linked"]):
                for c in closes.get(n, []):
                    if isinstance(c, int) and c not in r["linked"]:
                        r["linked"].append(c)
    miss, surv, used = read_weak(root) if root else ({}, {}, [])

    for r in rows:
        r["weak"] = sum(weak_in(prefix + f, None, None, miss, surv) for f in r["files"])
    rows.sort(key=key)
    top = rows[:max(ndiffs, 0)]

    want = {r["sha"]: set(r["files"]) | set(r["tests"]) for r in top}
    prefetch(gitdir, top, want)
    if diffs:
        Path(diffs).mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", suffix=".attributes", delete=False) as fh:
        fh.write("".join(f"*.{ext} diff={drv}\n" for ext, drv in DRIVERS.items()))
        attrs = fh.name
    sources = {}
    try:
        for r in top:
            patch = diff_of(gitdir, r["sha"], r["files"] + r["tests"], attrs)
            pairs = hunk_functions(patch, set(r["files"]))
            names = []
            for _, n in pairs:
                if n not in names:
                    names.append(n)
            r["functions"] = names
            if root:
                weak = 0
                for f in r["files"]:
                    path = prefix + f
                    fn = [n for ff, n in pairs if ff == f]
                    if path not in sources:
                        src = Path(root) / path
                        sources[path] = src.read_text(errors="replace").split("\n") if src.is_file() else []
                    spans = [func_range(sources[path], n) for n in fn]
                    spans = [s for s in spans if s]
                    if not fn:
                        weak += weak_in(path, None, None, miss, surv)
                    for lo, hi in spans:
                        weak += weak_in(path, lo, hi, miss, surv)
                r["weak"] = weak
            if diffs:
                write_diff(diffs, r, prefix, patch, cap)
    finally:
        os.unlink(attrs)
    rows = sorted(top, key=key) + rows[len(top):]

    print("# rank\tsha\tdate\tkind\tfix_without_test\tweak\tlinked\tfiles\ttests\tfunctions\tsubject")
    for i, r in enumerate(rows[:nmax], 1):
        fns = r["functions"]
        print("\t".join([
            str(i), r["short"], r["date"], r["kind"], "0" if r["tests"] else "1",
            str(r["weak"]) if used else "-",
            ",".join(map(str, r["linked"])) or "-",
            ",".join(prefix + f for f in r["files"]),
            ",".join(prefix + f for f in r["tests"]) or "-",
            ",".join(fns) if fns else "-",
            r["subject"],
        ]))
    untested = sum(1 for r in rows if not r["tests"])
    linked = sum(1 for r in rows if r["linked"])
    note = f", weak from {' and '.join(used)}" if used else ""
    print(f"history: {len(rows)} fix commits of {total}, {untested} with no test, {linked} linked, "
          f"diffs for {len(top)}{note}", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1:])

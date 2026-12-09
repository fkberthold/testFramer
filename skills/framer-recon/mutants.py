#!/usr/bin/env python3
"""The mutmut half of mutants.sh: lines, operator kinds and survivor triage.

usage: mutants.py kind OLD NEW
       mutants.py line ID SOURCE              (a mutmut show diff on stdin)
       mutants.py catalog MUTANTS SOURCE REL  (mutant ids on stdin)
       mutants.py queue SEED                  (catalog rows on stdin)
       mutants.py triage RESULTS ROOT
       mutants.py compare BEFORE HARNESS [--root ROOT] [SURVIVORS ...]
       mutants.py render ROOT FILE...

render prints file TAB reason for each FILE (a path from ROOT) that renders
output: it imports a plotting, notebook display or page template library at
module level, or a module of its own package that does. targets leaves
those out (testFramer-own.245).

kind prints the operator class of a one-line change and a short form of it,
tab separated. The classes are none (a value replaced with None), boundary
(a comparison flipped or a number moved by one), logic (and, or), negate
(not, ==, is, in, True and False), arith, return, string and other. The
first five past none are the meaningful ones: a crash kills a None
replacement, so it flatters the score.

line maps a mutant to its line in the SOURCE file. mutmut's show diff counts
from the first line of the function's text, which holds any comment above
the def. On rehearsal 1 run 7, 4 of 108 mutants sat 2 to 5 lines off that
way, and 2 more took the first def of a method's name in another class.
line finds the def under its class and then the hunk's own text.

catalog reads mutmut's mutants/ copy of a file, diffs each listed mutant
of that file against the function's orig copy, and prints id, REL, line,
kind, change. Ids of other modules are skipped, so one list serves all.
It runs no test and no mutmut, so it lists 2,000 mutants in a second.

queue orders catalog rows for a time-budgeted run, best first. Within a
file, each function's first pick comes before any second pick, and a
meaningful mutant before another of the same function. A None replacement
waits 2 rounds. Files take turns, so every target file gets mutants before
the clock runs out.

triage reads a results TSV and prints one row per survivor: id, file, line,
change, class, equivalent, why. The class is behavior, documented-message
or wording-only (testFramer-own.122). A survivor whose line only logs or
prints, or whose condition only picks between logs, is a message. So is a
string or None change inside a raise or an exit, which keeps the flow. It's
documented when 4 words in a row of its text appear in the SUT's docs.
A change to an argparse call's help, description, epilog, usage, prog,
title or metavar text, or to a group's title, is wording-only even when a
doc quotes it, since only --help shows it (testFramer-own.139). equivalent
is likely when the change can't alter behavior: the case of a codec name, a
dropped None argument, or dest=None where argparse derives the same dest
from the flag. In run 8, 6 of 12 survivor beads were that last case.

compare BEFORE HARNESS [--root ROOT] [SURVIVORS ...] prints, per file, the mutants run in
both phases, killed before, killed after, not run after and left out as
equivalent or wording-only, then the same for the meaningful kinds, then an
all row (testFramer-own.142). A mutant the after phase never ran stays out
of both scores. In run 8 the after phase ran 3278 of 5781, and gain.md had
scored the rest as survivors. With --root, a mutant of argparse text or an
argparse-undone dest leaves the score whatever its status, so a --help
test's kill doesn't count as a gain either.
"""
import collections
import os
import re
import subprocess
import sys

MEANINGFUL = {"boundary", "logic", "negate", "return", "arith"}
OPS = set("+-*/%<>&|^=!~")
CMP = {"<", "<=", ">", ">="}
ARITH = {"+", "-", "*", "/", "//", "%", "**", "<<", ">>", "^", "|", "&",
         "+=", "-=", "*=", "/=", "//=", "%=", "**=", "=", "|=", "&=", "^="}
NEGATE = [{"==", "!="}, {"True", "False"}, {"is", "is not"}, {"in", "not in"}]
CODECS = {"utf-8", "utf8", "ascii", "latin-1", "latin1", "iso-8859-1", "cp1252",
          "utf-16", "utf-32", "utf-8-sig"}
NAME = re.compile(r"^(?:x_|xǁ).*?(?=__mutmut_(?:orig|\d+)$)")
DEF = re.compile(r"^(\s*)(?:async\s+)?def\s+((?:x_|xǁ)[^\s(]*?)__mutmut_(orig|\d+)\s*\(")
REPORT = re.compile(
    r"^(?:(?:\w+\.)*(?:logging|logger|log|LOGGER|_log|_logger|warnings)\.\w+\("
    r"|print\(|click\.echo\(|(?:\w+\.)*(?:info|debug|warning|warn|exception|critical)\()")
# A raise or an exit changes control flow, so it's a message only when the
# change sits in its text.
EXIT = re.compile(r"^(?:raise\s+[\w.]+\(|sys\.exit\(\s*[rbfuRBFU]*['\"]|(?:\w+\.)*error\()")
LITERAL = re.compile(r"[rbfuRBFU]*(\"(?:[^\"\\]|\\.)*\"|'(?:[^'\\]|\\.)*')")


TOKEN = re.compile(r"[rbfuRBFU]*(?:\"(?:[^\"\\]|\\.)*\"|'(?:[^'\\]|\\.)*')|\w+|[+\-*/%<>&|^=!~]+|\S")


def split_change(o, n):
    """The differing middles of two lines, in whole tokens."""
    to, tn = list(TOKEN.finditer(o)), list(TOKEN.finditer(n))
    p = 0
    while p < min(len(to), len(tn)) and to[p].group() == tn[p].group():
        p += 1
    s = 0
    while s < min(len(to), len(tn)) - p and to[-1 - s].group() == tn[-1 - s].group():
        s += 1

    def mid(line, toks):
        if p >= len(toks) - s:
            return ""
        return line[toks[p].start():toks[len(toks) - s - 1].end()]
    return mid(o, to).strip(), mid(n, tn).strip()


def is_num(t):
    return re.fullmatch(r"-?\d+(\.\d+)?", t) is not None


def is_str(t):
    return re.match(r"^[rbfuRBFU]*['\"]", t) is not None


def kind(o, n):
    ot, nt = split_change(o, n)
    a, b = ot, nt
    if b == "None" and a != "None":
        k = "none"
    elif (a in CMP and b in CMP) or (is_num(a) and is_num(b)):
        k = "boundary"
    elif {a, b} in ({"and", "or"},):
        k = "logic"
    elif {a, b} in NEGATE or {a, b} == {"not", ""}:
        k = "negate"
    elif (a or b) and set(a + b) <= OPS and (a in ARITH or not a) and (b in ARITH or not b):
        k = "arith"
    elif is_str(a) or is_str(b) or ("XX" in b and b.replace("XX", "") == a) or (a != b and a.lower() == b.lower()):
        k = "string"
    elif o.strip().startswith("return") and a and b:
        k = "return"
    else:
        k = "other"

    def short(t):
        t = t.replace("\t", " ")
        return (t[:40] + "...") if len(t) > 43 else (t or "''")
    return k, f"{short(ot)} -> {short(nt)}"


def key_of(mutant_id):
    """x_count or xǁBoxǁfits, from a full mutmut id."""
    last = mutant_id
    m = re.search(r"(?:^|\.)((?:x_|xǁ)[^.]*)$", mutant_id)
    if m:
        last = m.group(1)
    num = re.search(r"__mutmut_(\d+|orig)$", last)
    return (last[:num.start()] if num else last), (num.group(1) if num else "")


def find_def(src, key):
    """Index of the def line for a key, or -1."""
    if key.startswith("xǁ"):
        parts = key[2:].split("ǁ")
        cname, fname = (parts[0], parts[1]) if len(parts) == 2 else ("", parts[-1])
        inside = False
        for i, line in enumerate(src):
            if re.match(r"class\s+" + re.escape(cname) + r"\b", line):
                inside = True
                continue
            if inside and re.match(r"\S", line) and not line.startswith(("#", "@", ")")):
                inside = False
            if inside and re.match(r"\s+(?:async\s+)?def\s+" + re.escape(fname) + r"\s*\(", line):
                return i
        return -1
    fname = key[2:]
    for i, line in enumerate(src):
        if re.match(r"(?:async\s+)?def\s+" + re.escape(fname) + r"\s*\(", line):
            return i
    return -1


def nearest(src, text, around, lo, hi):
    """The index nearest `around` in [lo, hi) whose stripped line is text."""
    best = -1
    for i in range(max(lo, 0), min(hi, len(src))):
        if src[i].strip() == text and (best < 0 or abs(i - around) < abs(best - around)):
            best = i
    return best


def read_lines(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read().split("\n")


def cmd_line(mutant_id, source):
    src = read_lines(source)
    key, _ = key_of(mutant_id)
    d = find_def(src, key)
    old, k, start, first = [], None, None, None
    for line in sys.stdin.read().split("\n"):
        if start is None:
            m = re.match(r"^@@ -(\d+)", line)
            if m:
                start = int(m.group(1))
            continue
        if line.startswith("@@"):
            break
        if line[:1] in "-+" and first is None:
            first = len(old)
        if line[:1] == "+":
            continue
        old.append(line[1:] if line[:1] in " -" else line)
    if start is None or first is None:
        print("mutants.sh line: no changed line in the diff on stdin", file=sys.stderr)
        return 1
    block = [x.strip() for x in old[:first + 1]]
    guess = (d if d >= 0 else 0) + start - 1
    lo = (d if d >= 0 else 0) - 50
    best = -1
    for i in range(max(lo, 0), len(src) - len(block) + 1):
        if [src[i + j].strip() for j in range(len(block))] == block:
            if best < 0 or (i <= guess and (best > guess or i > best)) or (best > guess and i < best):
                best = i
    if best < 0:
        print("mutants.sh line: the diff's text isn't in the source, so the def line plus the hunk offset is a guess", file=sys.stderr)
        print(guess + first + 1)
        return 0
    print(best + first + 1)
    return 0


def functions(path):
    """{key: {'orig' or n: [lines from the def on]}} from a mutants/ file."""
    lines = read_lines(path)
    out = {}
    i = 0
    while i < len(lines):
        m = DEF.match(lines[i])
        if not m:
            i += 1
            continue
        ind = len(m.group(1))
        body = [lines[i]]
        j = i + 1
        while j < len(lines):
            line = lines[j]
            if line.strip() and len(line) - len(line.lstrip()) <= ind and not line.lstrip().startswith((")", "]")):
                break
            body.append(line)
            j += 1
        while body and not body[-1].strip():
            body.pop()
        name = f"{m.group(2)}__mutmut_{m.group(3)}"
        body[0] = body[0].replace(name, "NAME", 1)
        out.setdefault(m.group(2), {})[m.group(3)] = body
        i = j
    return out


def same_module(module, rel):
    """Whether a dotted module, as mutmut names it, is the file at rel."""
    dotted = re.sub(r"\.py$", "", rel).replace("/", ".")
    for d in (dotted, re.sub(r"\.__init__$", "", dotted)):
        if d == module or d.endswith("." + module):
            return True
    return False


def cmd_catalog(mutants, source, rel):
    fns = functions(mutants)
    src = read_lines(source)
    for raw in sys.stdin:
        mid = raw.strip()
        if not mid:
            continue
        key, num = key_of(mid)
        module = mid[:-len(f"{key}__mutmut_{num}")].rstrip(".")
        if module and not same_module(module, rel):
            continue
        f = fns.get(key, {})
        if num not in f or "orig" not in f:
            continue
        orig, mut = f["orig"], f[num]
        i = 0
        while i < min(len(orig), len(mut)) and orig[i] == mut[i]:
            i += 1
        if i >= len(orig) or i >= len(mut):
            i = min(len(orig), len(mut)) - 1
        o = orig[i]
        n = mut[i]
        d = find_def(src, key)
        line = -1
        if d >= 0:
            if d + i < len(src) and src[d + i].strip() == o.strip():
                line = d + i
            else:
                line = nearest(src, o.strip(), d + i, d, d + len(orig) + 20)
        if line < 0:
            line = (d if d >= 0 else 0) + i
        k, change = kind(o, n)
        print(f"{mid}\t{rel}\t{line + 1}\t{k}\t{change}")
    return 0


def djb(s):
    h = 5381
    for c in s:
        h = (h * 33 + ord(c)) % 2147483647
    return h


def tier(k):
    return 0 if k in MEANINGFUL else (2 if k == "none" else 1)


def cmd_queue(seed):
    rows, files = [], []
    for raw in sys.stdin:
        f = raw.rstrip("\n").split("\t")
        if len(f) < 4 or f[0].startswith("#"):
            continue
        if f[1] not in files:
            files.append(f[1])
        rows.append(f)
    per_file = {}
    for f in rows:
        g = re.sub(r"[^A-Za-z0-9]*[0-9]+$", "", f[0])
        per_file.setdefault(f[1], {}).setdefault(g, []).append(f)
    out = []
    for fi, name in enumerate(files):
        picks = []
        for g, ms in per_file[name].items():
            ms.sort(key=lambda r: (tier(r[3]), djb(f"{seed}:{r[0]}")))
            for j, r in enumerate(ms):
                rnd = j + (2 if r[3] == "none" else 0)
                picks.append((rnd, tier(r[3]), djb(f"{seed}:{r[0]}"), r))
        picks.sort(key=lambda t: t[:3])
        for pos, t in enumerate(picks):
            out.append((pos, fi, t[3]))
    out.sort(key=lambda t: t[:2])
    for _, _, r in out:
        print("\t".join(r))
    return 0


def depth(lines):
    t = re.sub(LITERAL, "", " ".join(lines))
    return t.count("(") + t.count("[") + t.count("{") - t.count(")") - t.count("]") - t.count("}")


def statement(src, i, back=8):
    """Start and end index of the statement holding line i, looking up to
    back lines up for its start."""
    start = i
    for j in range(i - 1, max(-1, i - back), -1):
        if depth(src[j:i]) > 0:
            start = j
    end = start
    while end + 1 < len(src) and depth(src[start:end + 1]) > 0 and end - start < 12 + back:
        end += 1
    return start, max(end, i)


def indent(line):
    return len(line) - len(line.lstrip())


def block_after(src, i, ind):
    """Indexes of the body lines under the header at i."""
    out = []
    j = i + 1
    while j < len(src) and (not src[j].strip() or indent(src[j]) > ind):
        if src[j].strip():
            out.append(j)
        j += 1
    return out, j


PARSER_CALLS = {"ArgumentParser", "add_argument", "add_parser", "add_subparsers",
                "add_argument_group", "add_mutually_exclusive_group"}
# Text only --help or a usage line shows. argparse never reads it back.
HELP_KWS = {"help", "description", "epilog", "usage", "prog", "title", "metavar"}


def mask(text):
    """text with each string literal's inside blanked, so brackets in it don't count."""
    return LITERAL.sub(lambda m: m.group(0)[0] + " " * (len(m.group(0)) - 2) + m.group(0)[-1], text)


def parser_arg(src, i, change):
    """(call, keyword or None, positional index, call text) for the argument of
    an argparse call that the change at line i sits in, or None."""
    old = change.split(" -> ", 1)[0].strip()
    stem = (old[:-3] if old.endswith("...") else old).rstrip(", ")
    if not stem or stem in ("''", '""') or not (0 <= i < len(src)):
        return None
    pos = src[i].find(stem)
    if pos < 0:
        return None
    # An argparse call can run 30 lines, as a help=( ... ) of five
    # literals does in run 8's --incremental-merge.
    s, e = statement(src, i, 40)
    text = "\n".join(src[s:e + 1])
    at = sum(len(src[k]) + 1 for k in range(s, i)) + pos
    m = mask(text)
    kw, j, opened, start = None, at, None, None
    while True:
        depth, start, opened = 0, None, None
        for j in range(j - 1, -1, -1):
            c = m[j]
            if c in ")]}":
                depth += 1
            elif c in "([{":
                if depth == 0:
                    opened = j
                    break
                depth -= 1
            elif c == "," and depth == 0 and start is None:
                start = j + 1
        if opened is None or m[opened] != "(":
            return None
        # help=("a " "b") is the help keyword's value, so its call is further out.
        paren_kw = re.search(r"(\w+)\s*=\s*$", m[:opened])
        if not paren_kw:
            break
        kw, j = paren_kw.group(1), paren_kw.start()
    name = re.search(r"([A-Za-z_]\w*)\s*$", m[:opened])
    if not name or name.group(1) not in PARSER_CALLS:
        return None
    start = opened + 1 if start is None else start
    if kw is None:
        found = re.match(r"\s*(\w+)\s*=(?!=)", m[start:at] + stem)
        kw = found.group(1) if found else None
    index = sum(1 for k in range(opened + 1, start) if m[k] == "," and depth_at(m, opened + 1, k) == 0)
    close, d = len(m), 0
    for k in range(opened + 1, len(m)):
        if m[k] in "([{":
            d += 1
        elif m[k] in ")]}":
            if d == 0:
                close = k
                break
            d -= 1
    return name.group(1), kw, index, text[opened + 1:close]


def depth_at(m, a, b):
    return sum(1 if c in "([{" else -1 if c in ")]}" else 0 for c in m[a:b])


def derived_dest(args):
    """The dest argparse derives from an add_argument call's option strings."""
    opts, depth, cur, pieces, mk = [], 0, "", [], mask(args)
    for k, c in enumerate(mk):
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        if c == "," and depth == 0:
            pieces.append(cur)
            cur = ""
        else:
            cur += args[k]
    pieces.append(cur)
    for p in pieces:
        lit = re.fullmatch(r"\s*[rbuRBU]*(['\"])(-[^'\"]*)\1\s*", p)
        if lit:
            opts.append(lit.group(2))
    if not opts:
        return None
    longs = [o for o in opts if o.startswith("--")]
    return (longs or opts)[0].lstrip("-").replace("-", "_")


def parser_class(src, i, change):
    """("wording-only" | "equivalent", why) for a change argparse undoes or only
    shows in --help, or None."""
    got = parser_arg(src, i, change)
    if not got:
        return None
    call, kw, index, args = got
    if kw in HELP_KWS or (call == "add_argument_group" and kw is None and index <= 1):
        what = kw or ("title" if index == 0 else "description")
        return "wording-only", f"changes the {what} text of {call}(), which only --help shows"
    if call != "add_argument" or kw not in ("dest", "default", "required") or " -> " not in change:
        return None
    a, b = (x.strip().rstrip(",").strip() for x in change.split(" -> ", 1))
    a = re.sub(r"^\w+\s*=\s*", "", a)
    # mutmut drops an argument by showing the next one in its place.
    gone = b in ("None", "''", "") or (re.match(r"\w+\s*=", b) and not b.startswith(kw + "="))
    if not gone:
        return None
    if kw == "dest":
        dest = derived_dest(args)
        if dest and a.strip("\"'") == dest:
            return "equivalent", f"argparse derives dest {dest} from the flag when dest is None, so the change does nothing"
        return None
    action = re.search(r"\baction\s*=\s*['\"](\w+)['\"]", args)
    action = action.group(1) if action else "store"
    implied = {"store_true": "False", "store_false": "True"}.get(action, "None") if kw == "default" else "False"
    if a == implied:
        return "equivalent", f"{kw}={a} is what argparse uses for action {action} anyway, so dropping it does nothing"
    return None


def message_lines(src, i, k):
    """Index ranges of the reports the line at i makes or picks between, or None."""
    s, e = statement(src, i)
    head = src[s].strip()
    if REPORT.match(head) or (k in ("string", "none") and EXIT.match(head)):
        return [(s, e)]
    if not re.match(r"(if|elif|while)\b", head):
        return None
    ind = indent(src[s])
    found = []
    j = s
    while True:
        body, nxt = block_after(src, j, ind)
        if not body:
            return None
        k = 0
        bind = indent(src[body[0]])
        while k < len(body):
            b = body[k]
            if indent(src[b]) > bind:
                k += 1
                continue
            text = src[b].strip()
            if text == "pass":
                k += 1
                continue
            if not REPORT.match(text):
                return None
            bs, be = statement(src, b)
            found.append((bs, be))
            k += 1
        if nxt < len(src) and indent(src[nxt]) == ind and re.match(r"(elif\b|else\s*:)", src[nxt].strip()):
            j = nxt
            continue
        return found


def words(t):
    return re.sub(r"[^a-z0-9]+", " ", t.lower()).split()


def doc_files(root):
    sut = os.path.join(root, "sut")
    skip = {".git", ".venv", "venv", "node_modules", "__pycache__", "mutants", ".tox", "site-packages"}
    for d, dirs, files in os.walk(sut):
        dirs[:] = sorted(x for x in dirs if x not in skip and not x.startswith("."))
        for f in sorted(files):
            if f.lower().endswith((".md", ".rst", ".txt")) or f.upper().startswith("README"):
                yield os.path.join(d, f)


def documented(root, texts, cache):
    if "docs" not in cache:
        cache["docs"] = []
        for p in doc_files(root):
            try:
                for n, line in enumerate(read_lines(p), 1):
                    cache["docs"].append((os.path.relpath(p, root), n, " " + " ".join(words(line)) + " "))
            except OSError:
                continue
    for t in texts:
        for frag in re.split(r"\{[^}]*\}|%[-#0 +]*\d*[sdrfx]", t):
            w = words(frag)
            for a in range(0, len(w) - 3):
                needle = " " + " ".join(w[a:a + 4]) + " "
                for path, n, hay in cache["docs"]:
                    if needle in hay:
                        return f"{path}:{n}"
    return None


def equivalent(change):
    if " -> " not in change:
        return None
    a, b = change.split(" -> ", 1)
    a, b = a.strip(), b.strip()
    ua, ub = a.strip("\"'"), b.strip("\"'")
    if a != b and ua.lower() == ub.lower() and ua.lower() in CODECS:
        return f"codec names ignore case, {ua} and {ub} name one codec"
    if a.strip(" ,") == "None" and b.strip(" ,") in ("", "''"):
        return "drops a None argument, which is the usual default"
    return None


# An exit's argument is the exit code a caller sees. sys.exit("text") exits
# 1, so even a string there turns into code 0 when it becomes None.
EXIT_CALL = re.compile(r"^(?:raise\s+SystemExit\b|(?:sys\.)?exit\(|quit\(|os\._exit\()")


def exit_code_change(src, i, change):
    """True when the line at i is an exit and the change alters its code, not
    only its text (testFramer-own.169). Run 9's SystemExit(1) to
    SystemExit(None) exits 0, and triage had hidden it as wording."""
    if " -> " not in change:
        return False
    s, _ = statement(src, i)
    if not EXIT_CALL.match(src[s].strip()):
        return False
    a, b = (x.strip().rstrip(",").strip() for x in change.split(" -> ", 1))
    return not (is_str(a) and is_str(b))


REPORT_FUNCS = {"debug", "info", "warning", "warn", "error", "exception", "critical", "log"}
REPORT_OWNERS = {"logging", "logger", "log", "LOGGER", "_log", "_logger", "warnings"}


def is_report_call(node):
    import ast
    if not isinstance(node, ast.Call):
        return False
    f = node.func
    if isinstance(f, ast.Name):
        return f.id == "print"
    if isinstance(f, ast.Attribute) and f.attr in REPORT_FUNCS:
        v = f.value
        if isinstance(v, ast.Attribute):
            v = ast.Name(id=v.attr)
        return isinstance(v, ast.Name) and v.id in REPORT_OWNERS
    return False


def ast_of(src, cache):
    """The ast of a source, cached by its text, or None when it won't parse."""
    import ast
    key = ("ast", id(src))
    if key not in cache:
        try:
            cache[key] = ast.parse("\n".join(src))
        except (SyntaxError, ValueError):
            cache[key] = None
    return cache[key]


def log_only_arg(src, i, change, cache):
    """The callee's name when the change swaps an argument of a call to a
    function in the same file that only logs that parameter, else None.

    Run 9's merge__mutmut_22 passed None for the file name _copy_new_file
    puts in one logging.info line, and a survivor bead pinned that log text
    (testFramer-own.162). Python only, through ast."""
    import ast
    if " -> " not in change:
        return None
    a, b = (x.strip() for x in change.split(" -> ", 1))
    kw = None
    m = re.fullmatch(r"(\w+)\s*=\s*(.+)", a)
    if m:
        kw, a = m.group(1), m.group(2).strip()
    if not re.fullmatch(r"[A-Za-z_]\w*(?:\.\w+)*", a):
        return None
    tree = ast_of(src, cache)
    if tree is None:
        return None
    line = i + 1
    defs = [n for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))]
    for call in ast.walk(tree):
        if not isinstance(call, ast.Call) or not (call.lineno <= line <= (call.end_lineno or call.lineno)):
            continue
        f = call.func
        if isinstance(f, ast.Name):
            name, method = f.id, False
        elif isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) and f.value.id in ("self", "cls"):
            name, method = f.attr, True
        else:
            continue
        pos = None
        for k, arg in enumerate(call.args):
            if arg.lineno == line and ast.unparse(arg) == a and kw is None:
                pos = k
        key = None
        for k in call.keywords:
            if k.arg and k.value.lineno == line and ast.unparse(k.value) == a and (kw is None or k.arg == kw):
                key = k.arg
        if pos is None and key is None:
            continue
        cands = [d for d in defs if d.name == name]
        if method:
            cls = [c for c in ast.walk(tree) if isinstance(c, ast.ClassDef)
                   and c.lineno <= line <= (c.end_lineno or c.lineno)]
            cands = [d for d in cands if cls and d in cls[-1].body]
        if len(cands) != 1:
            continue
        d = cands[0]
        params = [p.arg for p in d.args.posonlyargs + d.args.args]
        if method and params and params[0] in ("self", "cls"):
            params = params[1:]
        names = params + [p.arg for p in d.args.kwonlyargs]
        p = key if key is not None else (params[pos] if pos is not None and pos < len(params) else None)
        if p is None or p not in names:
            continue
        uses, ok = 0, True
        parents = {}
        for node in ast.walk(d):
            for c in ast.iter_child_nodes(node):
                parents[c] = node
        for node in ast.walk(d):
            if isinstance(node, ast.Name) and node.id == p:
                if not isinstance(node.ctx, ast.Load):
                    ok = False
                    break
                uses += 1
                up = parents.get(node)
                while up is not None and up is not d and not is_report_call(up):
                    up = parents.get(up)
                if up is None or up is d:
                    ok = False
                    break
        if ok and uses:
            return name
    return None


def triage_row(root, rel, line, change, k, srcs, cache):
    """(class, equivalent reason or None, why) for one survivor. srcs and cache
    hold sources and docs across calls, so a caller can triage one module at
    a time (testFramer-own.149)."""
    if rel not in srcs:
        try:
            srcs[rel] = read_lines(os.path.join(root, rel))
        except OSError:
            srcs[rel] = []
    src = srcs[rel]
    i = int(line) - 1 if str(line).isdigit() else -1
    klass, why = "behavior", f"{k or 'a'} change the tests run but don't check"
    eq = equivalent(change)
    if 0 <= i < len(src):
        parsed = parser_class(src, i, change)
        if parsed and parsed[0] == "equivalent":
            return klass, parsed[1], why
        if parsed:
            return parsed[0], eq, parsed[1]
        if exit_code_change(src, i, change):
            return "behavior", eq, "changes the exit code a caller sees"
        callee = log_only_arg(src, i, change, cache)
        if callee:
            return "wording-only", eq, f"the argument reaches only log text in {callee}"
        msgs = message_lines(src, i, k)
        if re.match(r"(file\s*=|sys\.std(err|out)\b)", change):
            msgs = None
        if msgs is not None:
            texts = []
            for s, e in msgs:
                texts += [m.group(1)[1:-1] for m in LITERAL.finditer(" ".join(src[s:e + 1]))]
            hit = documented(root, texts, cache)
            if hit:
                klass, why = "documented-message", f"changes a message the docs give at {hit}"
            else:
                klass, why = "wording-only", "changes only report text the docs don't give"
    return klass, eq, why


def cmd_triage(results, root):
    print("# id\tfile\tline\tchange\tclass\tequivalent\twhy")
    cache, srcs = {}, {}
    for r in read_tsv(results):
        if len(r) < 5 or r[3] != "survived":
            continue
        klass, eq, why = triage_row(root, r[1], r[2], r[4], r[5] if len(r) > 5 else "", srcs, cache)
        print("\t".join([r[0], r[1], r[2], r[4], klass, "likely" if eq else "no", eq or why]))
    return 0


def read_tsv(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [r.rstrip("\n").split("\t") for r in f if r.strip() and not r.startswith("#")]
    except OSError:
        return []


def left_out(survivor_rows):
    """Ids a mutation score leaves out: likely equivalent or wording-only."""
    return {r[0] for r in survivor_rows if len(r) >= 6 and (r[5] == "likely" or r[4] == "wording-only")}


DEAD = {"killed", "timeout", "segfault"}
# A mutant that doesn't compile, or that the tool's config skips, was never
# a test of anything, so no score counts it. Stryker4s gives both.
INVALID = {"compile-error", "ignored"}


def compare(before, harness, out=frozenset()):
    """{file: counts} over the before rows, in their order, plus "all".

    A mutant counts only when the after phase ran it too. Killed after means
    either phase killed it. counts holds both, kb, ka, notrun, out, and mboth,
    mkb, mka for the meaningful kinds.
    """
    after = {r[0]: r[3] for r in harness if len(r) >= 4}
    res = {}
    keys = ("both", "kb", "ka", "notrun", "out", "mboth", "mkb", "mka")
    for r in before:
        if len(r) < 4 or r[3] in INVALID:
            continue
        for f in (r[1], "all"):
            c = res.setdefault(f, dict.fromkeys(keys, 0))
            if r[0] in out:
                c["out"] += 1
                continue
            if r[0] not in after:
                c["notrun"] += 1
                continue
            kb, ka = r[3] in DEAD, r[3] in DEAD or after[r[0]] in DEAD
            mean = len(r) > 5 and r[5] in MEANINGFUL
            c["both"] += 1
            c["kb"] += kb
            c["ka"] += ka
            c["mboth"] += mean
            c["mkb"] += kb and mean
            c["mka"] += ka and mean
    res.setdefault("all", dict.fromkeys(keys, 0))
    return res


def parser_out(root, rows):
    """Ids of rows whose change argparse undoes or only --help shows, whatever
    their status. A help-text test kills those, and a kill there is no more
    a gain than a survivor is a gap. In run 8 a --help test killed 2."""
    srcs, out = {}, set()
    for r in rows:
        if len(r) < 5 or not r[2].isdigit():
            continue
        if r[1] not in srcs:
            try:
                srcs[r[1]] = read_lines(os.path.join(root, r[1]))
            except OSError:
                srcs[r[1]] = []
        if parser_class(srcs[r[1]], int(r[2]) - 1, r[4]):
            out.add(r[0])
    return out


def cmd_compare(before, harness, *rest):
    out, rest = set(), list(rest)
    rows = read_tsv(before)
    if rest[:1] == ["--root"] and len(rest) >= 2:
        out |= parser_out(rest[1], rows)
        rest = rest[2:]
    for p in rest:
        out |= left_out(read_tsv(p))
    res = compare(rows, read_tsv(harness), out)
    print("# file\tboth\tkilled_before\tkilled_after\tnot_run\tleft_out\tmeaningful_both\tmeaningful_before\tmeaningful_after")
    for f, c in sorted(res.items(), key=lambda kv: kv[0] == "all"):
        print("\t".join([f] + [str(c[k]) for k in ("both", "kb", "ka", "notrun", "out", "mboth", "mkb", "mka")]))
    return 0


def is_test_path(p):
    b = os.path.basename(p)
    return bool(re.search(r"(^|/)(tests?|spec|__tests__)/", p) or re.match(r"^test_", b)
                or re.search(r"[._-](test|spec)\.[^.]+$", b))


def named_files(fr, ext=None):
    """Source files beyond the RISK line that stakes.md or the cut names, best hotspot first.

    stakes.md names a file by its path or its file name anywhere in its text.
    The cut (report.md's CUT LINE) and a STAKES: line also name a module by
    the first part of its name, so "iOS" names ios_handler.py. Test files
    and dunder modules never match by a word (testFramer-own.194)."""
    root = os.path.dirname(os.path.abspath(fr))
    def tracked(where, prefix):
        try:
            out = subprocess.run(["git", "-C", where, "ls-files", "--", "."], capture_output=True,
                                 text=True, check=True).stdout.split("\n")
        except (OSError, subprocess.CalledProcessError):
            return []
        return [prefix + f for f in out if f]
    # A replay copy may hold sut/ as a link into another checkout.
    files = tracked(os.path.join(root, "sut"), "sut/") or tracked(os.path.realpath(os.path.join(root, "sut")), "sut/")

    def read(p):
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""
    stakes = read(os.path.join(fr, "recon", "stakes.md"))
    short = "\n".join(l for t in (stakes, read(os.path.join(fr, "report.md")))
                      for l in t.split("\n") if re.match(r"^(STAKES|CUT LINE):", l)).lower()
    words = set(re.findall(r"[a-z0-9]+", short))
    risk = set()
    for l in stakes.split("\n"):
        if l.startswith("---"):
            break
        if l.startswith("RISK:"):
            risk = {p.strip() for p in l[5:].split(",") if p.strip()}
    out, names = [], collections.Counter(os.path.basename(f) for f in files)
    for f in files:
        b = os.path.basename(f)
        if not f or f in risk or (ext and not b.endswith("." + ext)) or is_test_path(f):
            continue
        stem = os.path.splitext(b)[0]
        # A file name two files share names neither, only a path does.
        hit = (names[b] == 1 and re.search(rf"(?<![\w.-]){re.escape(b)}(?![\w-])", stakes)) or f in stakes or (
            "/" in f[4:] and f[4:] in stakes)
        if not hit and not stem.startswith("__"):
            first = re.split(r"[_\-.]", stem.strip("_"))[0].lower()
            hit = len(first) >= 3 and first in words
        if hit:
            out.append(f)
    rank = {}
    try:
        with open(os.path.join(fr, "recon", "hotspots.tsv"), encoding="utf-8") as fh:
            for l in fh:
                c = l.rstrip("\n").split("\t")
                if len(c) >= 2 and c[0].isdigit():
                    rank.setdefault(c[1], int(c[0]))
    except OSError:
        pass
    return sorted(out, key=lambda f: (rank.get(f, 999999), f))


# Libraries that draw a chart, show output in a notebook or fill a page
# template. A module that imports one at module level renders output.
RENDER_LIBS = ("matplotlib", "seaborn", "plotly", "bokeh", "altair", "pygal", "holoviews",
               "plotnine", "ggplot", "pandas.plotting", "IPython.display", "ipywidgets",
               "jinja2", "mako", "chameleon", "reportlab", "weasyprint", "xhtml2pdf",
               "pdfkit", "dash", "streamlit", "kaleido")


def top_package(root, rel):
    """(import base dir, top package dir), both relative to root, or None
    when the file sits in no package."""
    d = os.path.dirname(os.path.join(root, rel))
    if not os.path.isfile(os.path.join(d, "__init__.py")):
        return None
    while os.path.isfile(os.path.join(os.path.dirname(d), "__init__.py")) and os.path.dirname(d) != d:
        d = os.path.dirname(d)
    return os.path.relpath(os.path.dirname(d), root), os.path.relpath(d, root)


def module_index(root, rels):
    """{dotted module: path from root} for every .py file of each package a
    file in rels lies in."""
    out = {}
    for rel in rels:
        tp = top_package(root, rel)
        if not tp:
            continue
        base, pkg = tp
        for dirpath, dirs, files in os.walk(os.path.join(root, pkg)):
            dirs[:] = sorted(x for x in dirs if x != "__pycache__" and not x.startswith("."))
            for f in files:
                if f.endswith(".py"):
                    p = os.path.relpath(os.path.join(dirpath, f), root)
                    mod = os.path.splitext(os.path.relpath(p, base))[0].replace(os.sep, ".")
                    out[re.sub(r"\.__init__$", "", mod)] = p
    return out


def imports_of(path, mod, index, top_only):
    """Dotted names a file imports. top_only skips imports in a function body,
    so a lazy import inside one plot method doesn't mark a whole module.
    A from-import also gives base.name, which may be a module."""
    import ast
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            tree = ast.parse(f.read())
    except (OSError, SyntaxError, ValueError):
        return [], {}
    pkg = mod if path.endswith("__init__.py") else mod.rpartition(".")[0]
    names, aliases = [], {}

    def visit(node):
        for ch in ast.iter_child_nodes(node):
            if top_only and isinstance(ch, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
                continue
            if isinstance(ch, ast.Import):
                for a in ch.names:
                    names.append(a.name)
                    if a.asname:
                        aliases[a.asname] = a.name
                    else:
                        aliases.setdefault(a.name.split(".")[0], a.name.split(".")[0])
            elif isinstance(ch, ast.ImportFrom):
                if ch.level:
                    parts = pkg.split(".") if pkg else []
                    parts = parts[:len(parts) - (ch.level - 1)] if ch.level > 1 else parts
                    base = ".".join(parts + ([ch.module] if ch.module else []))
                else:
                    base = ch.module or ""
                names.append(base)
                for a in ch.names:
                    if a.name != "*" and f"{base}.{a.name}" in index:
                        names.append(f"{base}.{a.name}")
            visit(ch)
    visit(tree)
    return names, (aliases, tree)


def lib_of(name):
    for lib in RENDER_LIBS:
        if name == lib or name.startswith(lib + "."):
            return lib
    return None


def render_modules(root, rels):
    """{rel: reason} for each file in rels that renders output: it imports a
    plotting, display or page template library at module level, or a module
    of its own package that does (testFramer-own.245). In run demo-qs-1,
    quantstats' reports.py held the HTML tear sheet and took mutmut over 6
    minutes to generate, and plots.py drew the charts. Neither holds the
    metric math the stakes named. Only Python files can tell."""
    index = module_index(root, [r for r in rels if r.endswith(".py")])
    by_path = {p: m for m, p in index.items()}
    # A package's __init__ often imports every submodule, so an edge through
    # it would mark the whole package. It's no edge, and it renders only by
    # its own imports.
    pkgs = {m for m, p in index.items() if p.endswith("__init__.py")}
    direct, edges = {}, {}
    for mod, p in index.items():
        names, _ = imports_of(os.path.join(root, p), mod, index, True)
        for n in names:
            lib = lib_of(n)
            if lib and mod not in direct:
                direct[mod] = f"imports {lib}"
        edges[mod] = [] if mod in pkgs else [n for n in names if n in index and n != mod and n not in pkgs]
    why = dict(direct)
    changed = True
    while changed:
        changed = False
        for mod, outs in edges.items():
            if mod in why:
                continue
            for n in outs:
                if n in why:
                    why[mod] = f"imports {n}"
                    changed = True
                    break
    return {r: why[by_path[r]] for r in rels if r in by_path and by_path[r] in why}


def render_tests(root, tests, rels):
    """{test file: modules} for each test file that exercises only rendering:
    every module of rels' packages it names renders output. A test that names
    none, or names the package alone (as qs.extend_pandas), can't tell and
    stays (testFramer-own.248)."""
    import ast
    index = module_index(root, [r for r in rels if r.endswith(".py")])
    if not index:
        return {}
    why = render_modules(root, sorted(index.values()))
    rmods = {m for m, p in index.items() if p in why and not p.endswith("__init__.py")}
    out = {}
    for t in tests:
        names, extra = imports_of(os.path.join(root, t), "", index, False)
        aliases, tree = extra if extra else ({}, None)
        refs = set()
        for n in names:
            if n in index:
                refs.add(n)
        # import pkg as qs, then qs.plots.x names pkg.plots. Any other use of
        # qs names the package itself.
        if tree is not None:
            for al, full in aliases.items():
                if full not in index:
                    continue
                for node in ast.walk(tree):
                    if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name) and node.value.id == al:
                        sub = f"{full}.{node.attr}"
                        refs.add(sub if sub in index else full)
        # A from-import of a submodule names the package as its base too.
        refs = {r for r in refs if not any(o.startswith(r + ".") for o in refs)} if refs else refs
        if refs and refs <= rmods:
            out[t] = sorted(refs)
    return out


def cmd_render(root, rels):
    for r, why in render_modules(root, rels).items():
        print(f"{r}\t{why}")
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "render":
        return cmd_render(argv[1], argv[2:])
    if len(argv) == 3 and argv[0] == "named":
        for f in named_files(argv[1].rstrip("/"), argv[2]):
            print(f)
        return 0
    if len(argv) == 3 and argv[0] == "kind":
        print("\t".join(kind(argv[1], argv[2])))
        return 0
    if len(argv) == 3 and argv[0] == "line":
        return cmd_line(argv[1], argv[2])
    if len(argv) == 4 and argv[0] == "catalog":
        return cmd_catalog(*argv[1:])
    if len(argv) == 2 and argv[0] == "queue":
        return cmd_queue(argv[1])
    if len(argv) == 3 and argv[0] == "triage":
        return cmd_triage(argv[1], argv[2])
    if len(argv) >= 3 and argv[0] == "compare":
        return cmd_compare(*argv[1:])
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

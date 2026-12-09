#!/usr/bin/env python3
"""Each function's decisions, read with tree-sitter: the shape of the file view's branch tree.

usage: outline.py FILE...
       outline.py --stdin

With FILE arguments it prints {"by": ..., "files": {FILE: outline}}. With
--stdin it reads {"files": [{"path": ..., "source": ...}]} and prints the
same shape, which is how explore.py calls it. A file's outline is
{"lang": ..., "functions": [...]}, and each function holds the decisions
in its body: if and else arms, loops, try and except, switch and match
cases, and early returns and raises. TREE.md says what a decision holds.

It needs py-tree-sitter and one grammar wheel per language, pinned in PINS.
outlines() runs it in this process when tree_sitter imports, else in the
outline venv lib/prewarm.sh devbox builds in the home dir, else through
`uv run --offline` with the pins. The venv serves every working repo in the
VM, whatever uv the repo has or lacks. A language with no grammar here gets no
outline, and the file view falls back to per-line branch markers.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import groups  # noqa: E402

# Checked 2026-12-04 on Python 3.13: tree-sitter 0.25.2 wheels with these grammar wheels.
CORE = ("tree-sitter", "0.25.2")
GRAMMARS = {
    # lang: (wheel, version, module, function)
    "python": ("tree-sitter-python", "0.25.0", "tree_sitter_python", "language"),
    "javascript": ("tree-sitter-javascript", "0.25.0", "tree_sitter_javascript", "language"),
    "typescript": ("tree-sitter-typescript", "0.23.2", "tree_sitter_typescript", "language_typescript"),
    "tsx": ("tree-sitter-typescript", "0.23.2", "tree_sitter_typescript", "language_tsx"),
    "go": ("tree-sitter-go", "0.25.0", "tree_sitter_go", "language"),
}
TEXT_MAX = 100

PY = {
    "funcs": {"function_definition"},
    "blocks": {"block"},
    "loops": {"for_statement", "while_statement"},
    "switch": {"match_statement"},
    "exits": {"return_statement", "raise_statement"},
    "boolops": {"boolean_operator", "conditional_expression"},
}
JS = {
    "funcs": {"function_declaration", "generator_function_declaration", "method_definition", "arrow_function",
              "function_expression", "generator_function", "function"},
    "blocks": {"statement_block"},
    "loops": {"for_statement", "for_in_statement", "while_statement", "do_statement"},
    "switch": {"switch_statement"},
    "exits": {"return_statement", "throw_statement"},
    "boolops": {"ternary_expression"},
    "ops": {"&&", "||", "??"},
}
GO = {
    "funcs": {"function_declaration", "method_declaration", "func_literal"},
    "blocks": {"block", "statement_list"},
    "loops": {"for_statement"},
    "switch": {"expression_switch_statement", "type_switch_statement", "select_statement"},
    "exits": {"return_statement"},
    "boolops": set(),
    "ops": {"&&", "||"},
}
SPECS = {"python": PY, "javascript": JS, "typescript": JS, "tsx": JS, "go": GO}
WEAK = {
    "bool": "short-circuit and/or in the condition, so each operand is a branch the outline can't split",
    "finally": "try/finally: the finally block runs on every path, so its arm can't say which path got there",
    "match": "pattern matching: a case can guard, fall through or match more than one way",
}


def lang_for(path):
    if path.endswith(".tsx"):
        return "tsx"
    lang = groups.lang_of(path)
    return lang if lang in GRAMMARS else None


def pins():
    """The packages to install, as uv --with arguments want them."""
    seen = ["%s==%s" % CORE]
    for wheel, ver, _, _ in GRAMMARS.values():
        p = "%s==%s" % (wheel, ver)
        if p not in seen:
            seen.append(p)
    return seen


class Walker:
    def __init__(self, lang, src):
        self.lang = lang
        self.spec = SPECS[lang]
        self.src = src
        self.lines = src.decode("utf-8", "replace").splitlines()

    # -- small helpers --
    @staticmethod
    def ln(node):
        return node.start_point[0] + 1

    @staticmethod
    def end(node):
        r, c = node.end_point
        # A node that ends at column 0 ends on the line before.
        return r if c == 0 and r > node.start_point[0] else r + 1

    def text(self, node):
        return self.src[node.start_byte:node.end_byte].decode("utf-8", "replace")

    def line_text(self, n):
        t = self.lines[n - 1].strip() if 0 < n <= len(self.lines) else ""
        return t if len(t) <= TEXT_MAX else t[:TEXT_MAX - 3] + "..."

    def short(self, node):
        if node.type == "parenthesized_expression" and node.named_child_count == 1:
            node = node.named_children[0]
        t = " ".join(self.text(node).split())
        return t if len(t) <= 60 else t[:57] + "..."

    def is_func(self, node):
        return node.type in self.spec["funcs"]

    def stmts(self, node):
        """The statements a body holds, flattening blocks, never comments."""
        if node is None:
            return []
        if node.type in self.spec["blocks"]:
            out = []
            for c in node.named_children:
                if c.type in self.spec["blocks"]:
                    out += self.stmts(c)
                elif c.type != "comment":
                    out.append(c)
            return out
        return [] if node.type == "comment" else [node]

    def has_boolop(self, node):
        if node is None:
            return False
        stack = [node]
        while stack:
            n = stack.pop()
            if n.type in self.spec["boolops"]:
                return True
            if n.type == "binary_expression" and "ops" in self.spec:
                op = n.child_by_field_name("operator")
                if op is not None and op.type in self.spec["ops"]:
                    return True
            if not self.is_func(n):
                stack.extend(n.named_children)
        return False

    # -- functions --
    def name_of(self, node):
        n = node.child_by_field_name("name")
        if n is not None:
            name = self.text(n)
            if node.type == "method_declaration" and self.lang == "go":
                r = node.child_by_field_name("receiver")
                if r is not None:
                    name = "(%s).%s" % (self.text(r).strip("()").split()[-1], name)
            return name
        p = node.parent
        if p is not None:
            for field in ("name", "key", "left"):
                k = p.child_by_field_name(field)
                if k is not None and k.id != node.id:
                    return self.text(k)
        return "(anonymous)"

    def functions(self, root):
        out = []
        stack = [root]
        while stack:
            n = stack.pop()
            if self.is_func(n):
                body = n.child_by_field_name("body")
                start = n.parent if n.parent is not None and n.parent.type == "decorated_definition" else n
                st = self.stmts(body)
                ds = self.scan_list(st)
                # A function's last statement is its normal way out, not an early one.
                if st and ds and ds[-1]["kind"] == "exit" and ds[-1]["end"] >= self.end(st[-1]):
                    ds.pop()
                out.append({"name": self.name_of(n), "line": self.ln(n), "from": self.ln(start), "end": self.end(n),
                            "decisions": ds})
            stack.extend(reversed(n.named_children))
        return sorted(out, key=lambda f: (f["line"], f["end"]))

    # -- decisions --
    def scan_list(self, nodes):
        out = []
        for n in nodes:
            out += self.scan(n)
        return out

    def scan(self, node):
        """The decisions at or under node, stopping at nested functions."""
        t = node.type
        if self.is_func(node):
            return []
        if t == "if_statement":
            return [self.if_node(node)]
        if t in self.spec["loops"]:
            return [self.loop_node(node)]
        if t == "try_statement":
            return [self.try_node(node)]
        if t in self.spec["switch"]:
            return [self.switch_node(node)]
        if t in self.spec["exits"]:
            return [self.node("exit", node, self.ln(node), [], None)]
        return self.scan_list(node.named_children)

    def node(self, kind, n, header_end, arms, weak):
        return {"kind": kind, "line": self.ln(n), "end": self.end(n), "head": max(self.ln(n), header_end),
                "text": self.line_text(self.ln(n)), "weak": weak, "arms": arms}

    def arm(self, label, body, test, at=None, implicit=False, line=None):
        st = self.stmts(body)
        return {"label": label, "at": at or (self.ln(body) if body is not None else line),
                "line": self.ln(body) if body is not None else line,
                "end": self.end(body) if body is not None else line,
                "test": test, "implicit": implicit,
                "stmts": sorted({self.ln(s) for s in st}),
                "decisions": self.scan_list(st)}

    def if_node(self, n):
        cond = n.child_by_field_name("condition")
        arms = [self.arm("then", n.child_by_field_name("consequence"), self.ln(n), at=self.ln(n))]
        weak = self.has_boolop(cond)
        test = self.ln(n)
        has_else = False
        if self.lang == "python":
            for alt in n.children_by_field_name("alternative"):
                if alt.type == "elif_clause":
                    c = alt.child_by_field_name("condition")
                    weak = weak or self.has_boolop(c)
                    test = self.ln(alt)
                    arms.append(self.arm("elif " + self.short(c), alt.child_by_field_name("consequence"), test,
                                         at=self.ln(alt)))
                else:
                    has_else = True
                    arms.append(self.arm("else", alt.child_by_field_name("body"), test, at=self.ln(alt)))
        else:
            alt = n.child_by_field_name("alternative")
            while alt is not None:
                inner = alt
                if alt.type == "else_clause":  # JS and TS wrap the else, Go doesn't
                    kids = [c for c in alt.named_children if c.type != "comment"]
                    inner = kids[0] if kids else None
                if inner is not None and inner.type == "if_statement":
                    c = inner.child_by_field_name("condition")
                    weak = weak or self.has_boolop(c)
                    test = self.ln(inner)
                    arms.append(self.arm("else if " + self.short(c), inner.child_by_field_name("consequence"), test,
                                         at=test))
                    alt = inner.child_by_field_name("alternative")
                    continue
                has_else = True
                arms.append(self.arm("else", inner, test, at=self.ln(alt)))
                break
        if not has_else:
            arms.append(self.arm("no else", None, test, implicit=True, line=test))
        return self.node("if", n, self.end(cond) if cond is not None else self.ln(n), arms,
                         WEAK["bool"] if weak else None)

    def loop_node(self, n):
        body = n.child_by_field_name("body")
        cond = n.child_by_field_name("condition")
        test = self.ln(cond) if n.type == "do_statement" and cond is not None else self.ln(n)
        arms = [self.arm("body", body, test, at=self.ln(n))]
        alt = n.child_by_field_name("alternative") if self.lang == "python" else None
        if alt is not None:
            arms.append(self.arm("else", alt.child_by_field_name("body"), test, at=self.ln(alt)))
        else:
            arms.append(self.arm("exit", None, test, implicit=True, line=test))
        head = self.ln(body) - 1 if body is not None and self.ln(body) > self.ln(n) else self.ln(n)
        if n.type == "do_statement":
            head = self.ln(n)
        return self.node("loop", n, head, arms, WEAK["bool"] if self.has_boolop(cond) else None)

    def try_node(self, n):
        arms = [self.arm("try", n.child_by_field_name("body"), None, at=self.ln(n))]
        weak = None
        for c in n.named_children:
            if c.type in ("except_clause", "except_group_clause"):
                body = next((k for k in c.named_children if k.type == "block"), None)
                what = " ".join(self.short(k) for k in c.named_children if k.type != "block")
                arms.append(self.arm(("except " + what).strip(), body, None, at=self.ln(c)))
            elif c.type == "catch_clause":
                p = c.child_by_field_name("parameter")
                arms.append(self.arm("catch" + (" " + self.short(p) if p is not None else ""),
                                     c.child_by_field_name("body"), None, at=self.ln(c)))
            elif c.type == "else_clause":
                arms.append(self.arm("else", c.child_by_field_name("body"), None, at=self.ln(c)))
            elif c.type == "finally_clause":
                body = c.child_by_field_name("body") or next((k for k in c.named_children if k.type == "block"), None)
                arms.append(self.arm("finally", body, None, at=self.ln(c)))
                weak = WEAK["finally"]
        return self.node("try", n, self.ln(n), arms, weak)

    def switch_node(self, n):
        arms = []
        cases = []
        stack = list(n.named_children)
        while stack:
            c = stack.pop(0)
            if c.type in ("case_clause", "switch_case", "switch_default", "expression_case", "type_case",
                          "default_case", "communication_case"):
                cases.append(c)
            elif c.type in ("block", "switch_body"):
                stack = list(c.named_children) + stack
        for c in cases:
            if c.type in ("switch_default", "default_case"):
                label, body = "default", [k for k in c.named_children]
            elif c.type == "case_clause":  # Python match
                cons = c.child_by_field_name("consequence")
                pats = [k for k in c.named_children if k.id != (cons.id if cons is not None else None)]
                label = "case " + " ".join(self.short(k) for k in pats)
                body = self.stmts(cons)
            else:
                v = c.child_by_field_name("value") or c.child_by_field_name("type") or c.child_by_field_name(
                    "communication")
                label = "case " + (self.short(v) if v is not None else "")
                body = [k for k in c.named_children if v is None or k.id != v.id]
            st = []
            for b in body:
                st += self.stmts(b) if b.type in self.spec["blocks"] else ([] if b.type == "comment" else [b])
            arms.append({"label": label.strip(), "at": self.ln(c), "line": self.ln(c), "end": self.end(c),
                         "test": self.ln(n), "implicit": False, "stmts": sorted({self.ln(s) for s in st}),
                         "decisions": self.scan_list(st)})
        return self.node("switch", n, self.ln(n), arms, WEAK["match"])


def outline_sources(files):
    """{path: source text} to ({path: outline}, by). Needs tree_sitter importable."""
    import importlib
    from importlib.metadata import version, PackageNotFoundError
    import tree_sitter
    out, used = {}, {}
    parsers = {}
    for path, source in files.items():
        lang = lang_for(path)
        if lang is None or source is None:
            continue
        if lang not in parsers:
            wheel, _, mod, fn = GRAMMARS[lang]
            try:
                m = importlib.import_module(mod)
                parsers[lang] = tree_sitter.Parser(tree_sitter.Language(getattr(m, fn)()))
                used[wheel] = version(wheel)
            except (ImportError, AttributeError, PackageNotFoundError, ValueError):
                parsers[lang] = None
        if parsers[lang] is None:
            continue
        src = source.encode("utf-8")
        w = Walker(lang, src)
        out[path] = {"lang": lang, "functions": w.functions(parsers[lang].parse(src).root_node)}
    try:
        core = version("tree-sitter")
    except PackageNotFoundError:
        core = "?"
    by = "tree-sitter %s" % core + "".join(", %s %s" % kv for kv in sorted(used.items()))
    return out, by


def outlines(files, timeout=120):
    """{path: source} to ({path: outline}, by, None), or ({}, None, why) when tree-sitter can't run.

    FRAMER_OUTLINE=off turns it off. It tries tree_sitter in this process,
    then the venv lib/prewarm.sh devbox builds (FRAMER_OUTLINE_VENV, by
    default the outline dir under the home's framer state), then uv run
    --offline with PINS."""
    files = {p: s for p, s in files.items() if s is not None and lang_for(p)}
    if not files:
        return {}, None, None
    if os.environ.get("FRAMER_OUTLINE") == "off":
        return {}, None, "FRAMER_OUTLINE is off"
    try:
        import tree_sitter  # noqa: F401
        return outline_sources(files) + (None,)
    except ImportError:
        pass
    payload = json.dumps({"files": [{"path": p, "source": s} for p, s in files.items()]})
    why = []
    venv_py = os.path.join(venv_dir(), "bin", "python3")
    if os.access(venv_py, os.X_OK):
        got = run_outline([venv_py, os.path.abspath(__file__), "--stdin"], payload, timeout)
        if got[2] is None:
            return got
        why.append("venv: " + got[2])
    else:
        why.append("no venv at %s (run lib/prewarm.sh devbox)" % venv_dir())
    cmd = ["uv", "run", "--offline", "--no-project", "--quiet"]
    for p in pins():
        cmd += ["--with", p]
    cmd += ["python3", os.path.abspath(__file__), "--stdin"]
    got = run_outline(cmd, payload, timeout)
    if got[2] is None:
        return got
    why.append("uv: " + got[2])
    return {}, None, "tree-sitter didn't run: " + "; ".join(why)


def venv_dir():
    return os.environ.get("FRAMER_OUTLINE_VENV") or os.path.join(os.path.expanduser("~"), ".framer", "outline")


def run_outline(cmd, payload, timeout):
    """Run outline.py --stdin under cmd: ({path: outline}, by, None) or ({}, None, why)."""
    try:
        r = subprocess.run(cmd, input=payload, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as e:
        return {}, None, str(e)[:200]
    if r.returncode != 0:
        last = (r.stderr.strip().splitlines() or ["exit %d" % r.returncode])[-1]
        return {}, None, last[:200]
    try:
        doc = json.loads(r.stdout)
    except ValueError:
        return {}, None, "printed something that isn't JSON"
    return doc.get("files") or {}, doc.get("by"), None


def main(argv):
    if len(argv) < 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    if argv[1] == "--stdin":
        req = json.load(sys.stdin)
        files = {f["path"]: f["source"] for f in req.get("files", [])}
        out, by = outline_sources(files)
    else:
        files = {}
        for p in argv[1:]:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    files[p] = f.read()
            except OSError as e:
                print("outline.py: %s" % e, file=sys.stderr)
                return 2
        out, by, why = outlines(files)
        if why:
            print("outline.py: %s" % why, file=sys.stderr)
            return 1
    json.dump({"by": by, "files": out}, sys.stdout, separators=(",", ":"))
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

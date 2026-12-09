"""List the documented functions in Python files, for the docs lane.

usage: docstrings.py ROOT PATH [PATH ...]

A docstring states what a function should do, so it's an intent source
(testFramer-own.124). For each function or method with a docstring this
prints its path:line and signature, then indented lines: the docstring's
path:line, its sections (Args, Returns, Raises, Yields, Examples), the
values it names (numbers and quoted or backticked text, in order), how
specific it is, whether the signature is typed, and the docstring itself
after "| ". A function with no docstring gets an "undocumented:" line.

specific is high when the docstring has a section and names a value,
medium when it has one of the two, and low for prose alone.

A PATH is relative to ROOT and may be a directory. A file that isn't Python
gets a "skip:" line. The last line counts functions, documented ones and
typed ones. Exit 0, or 2 on a usage error.
"""
import ast
import os
import re
import sys

SECTIONS = (
    ("Args", r"^\s*(Args|Arguments|Parameters|Params|Keyword Args)\s*:?\s*$|^\s*:param\b"),
    ("Returns", r"^\s*(Returns?)\s*:?\s*$|^\s*:returns?:"),
    ("Raises", r"^\s*(Raises|Throws)\s*:?\s*$|^\s*:raises?\b"),
    ("Yields", r"^\s*(Yields?)\s*:?\s*$|^\s*:yields?:"),
    ("Examples", r"^\s*(Examples?)\s*:?\s*$|^\s*>>> "),
)
VALUE = re.compile(r'"([^"\n]+)"|`([^`\n]+)`|(?<![\w.])(-?[0-9]+(?:\.[0-9]+)?)(?![\w])')


def sections(doc):
    lines = doc.split("\n")
    return [name for name, pat in SECTIONS if any(re.search(pat, line) for line in lines)]


def values(doc):
    out = []
    for m in VALUE.finditer(doc):
        if m.group(1) is not None:
            v = f'"{m.group(1)}"'
        elif m.group(2) is not None:
            v = f"`{m.group(2)}`"
        else:
            v = m.group(3)
        if v not in out:
            out.append(v)
    return out


def typed(node):
    a = node.args
    params = [p for p in a.posonlyargs + a.args + a.kwonlyargs if p.arg not in ("self", "cls")]
    params += [p for p in (a.vararg, a.kwarg) if p is not None]
    return node.returns is not None and all(p.annotation is not None for p in params)


def signature(node):
    args = ast.unparse(node.args)
    ret = f" -> {ast.unparse(node.returns)}" if node.returns is not None else ""
    return f"{node.name}({args}){ret}"


def functions(tree):
    """Each function or method, with its class name for a method."""
    out = []

    def walk(body, owner):
        for n in body:
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
                out.append((owner, n))
            elif isinstance(n, ast.ClassDef):
                walk(n.body, n.name)
    walk(tree.body, None)
    return out


def report(root, rel, counts):
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            tree = ast.parse(f.read())
    except (OSError, SyntaxError, ValueError) as e:
        print(f"skip: {rel}: {e.__class__.__name__}")
        return
    for owner, node in functions(tree):
        counts[0] += 1
        is_typed = typed(node)
        counts[2] += is_typed
        name = f"{owner}.{node.name}" if owner else node.name
        doc = ast.get_docstring(node)
        if not doc:
            print(f"undocumented: {rel}:{node.lineno} {name}")
            continue
        counts[1] += 1
        secs, vals = sections(doc), values(doc)
        level = "high" if secs and vals else "medium" if secs or vals else "low"
        sig = signature(node)
        print(f"{rel}:{node.lineno} {owner + '.' if owner else ''}{sig}")
        print(f"  docstring: {rel}:{node.body[0].lineno}")
        print(f"  sections: {', '.join(secs) or 'none'}")
        print(f"  values: {', '.join(vals) or 'none'}")
        print(f"  specific: {level}")
        print(f"  typed: {'yes' if is_typed else 'no'}")
        for line in doc.split("\n"):
            print(f"  | {line}".rstrip())
        print()


def main(argv):
    if len(argv) < 3:
        print(__doc__.split("\n")[2], file=sys.stderr)
        return 2
    root, counts = argv[1], [0, 0, 0]
    for path in argv[2:]:
        full = os.path.join(root, path)
        files = [path]
        if os.path.isdir(full):
            files = sorted(os.path.relpath(os.path.join(d, f), root)
                           for d, _, fs in os.walk(full) for f in fs
                           if "__pycache__" not in d)
        for rel in files:
            if rel.endswith(".py"):
                report(root, rel, counts)
            else:
                print(f"skip: {rel}: docstrings.py reads Python only")
    print(f"functions {counts[0]}, documented {counts[1]}, typed {counts[2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

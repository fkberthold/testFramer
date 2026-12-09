"""Put one mutmut mutant into the function its id names (testFramer-own.209).

usage: mutapply.py apply MUTANTS_FILE ORIG_FILE MUTANT [OUT]
       mutapply.py check ORIG_FILE NEW_FILE MUTANT

mutmut 3.8.1's `mutmut apply` takes the first function or method with the
mutant's name in any class. Run 11's kill check put Message.__init__'s
mutants into Timing.__init__, so 15 of 66 broke data_model.py at import,
and Message.from_json's into ChatStore.from_json, so the other 51 changed
the wrong method and read as survived.

apply reads the mutant from mutmut's generated file (mutants/<path>) and
puts it in place of the function its id names in ORIG_FILE: xǁClassǁname
is a method of a top-level class, x_name a top-level function. It writes
OUT, default ORIG_FILE, and keeps the function's decorators. It exits 1
with the reason when it can't find either function.

check exits 0 when NEW_FILE differs from ORIG_FILE only inside the
mutant's function. It exits 1 with the reason when code outside it
changed, the file doesn't parse, or the function is unchanged, and 3 when
MUTANT isn't a mutmut id, so there's nothing to check.

Only the standard library, so any python3 runs it.
"""
import ast
import re
import sys

ID = re.compile(r"^x(?:ǁ([^ǁ]+)ǁ|_)(.+)__mutmut_\d+$")


def parse_id(mid):
    """(class or None, function name, generated name) for a mutmut id, else None."""
    gen = mid.rpartition(".")[2]
    m = ID.match(gen)
    return (m.group(1), m.group(2), gen) if m else None


def qual(cls, name):
    return f"{cls}.{name}" if cls else name


def find(tree, cls, name):
    """The function name in top-level class cls, or at top level when cls is None."""
    body = tree.body
    if cls is not None:
        c = next((n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == cls), None)
        if c is None:
            return None
        body = c.body
    return next((n for n in body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name == name), None)


def first_named(tree, name):
    """The function mutmut 3.8.1's apply picks: the first with the name at top level or in a class."""
    for n in tree.body:
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name == name:
            return n
        if isinstance(n, ast.ClassDef):
            for m in n.body:
                if isinstance(m, (ast.FunctionDef, ast.AsyncFunctionDef)) and m.name == name:
                    return m
    return None


def lines(src):
    out = src.splitlines(keepends=True)
    if out and not out[-1].endswith("\n"):
        out[-1] += "\n"
    return out


def splice(orig, mutants, mid):
    """ORIG with the mutant from MUTANTS in place of its function. Raises LookupError."""
    p = parse_id(mid)
    if p is None:
        raise LookupError(f"{mid} isn't a mutmut id")
    cls, name, gen = p
    target = find(ast.parse(orig), cls, name)
    if target is None:
        raise LookupError(f"no {qual(cls, name)} in the source")
    mf = find(ast.parse(mutants), cls, gen)
    if mf is None:
        raise LookupError(f"no {gen} in mutmut's file")
    ol, ml = lines(orig), lines(mutants)
    seg = ml[mf.lineno - 1:mf.end_lineno]
    seg[0] = seg[0].replace(gen, name, 1)
    d = target.col_offset - mf.col_offset
    if d > 0:
        seg = [" " * d + s if s.strip() else s for s in seg]
    elif d < 0:
        seg = [s[-d:] if not s[:-d].strip() else s for s in seg]
    return "".join(ol[:target.lineno - 1] + seg + ol[target.end_lineno:])


def check(orig, new, mid):
    """(0, "placed"), or (1, why) when NEW isn't ORIG with only the mutant's function changed, or (3, why)."""
    p = parse_id(mid)
    if p is None:
        return 3, f"{mid} isn't a mutmut id"
    cls, name, _ = p
    q = qual(cls, name)
    try:
        nt = ast.parse(new)
    except SyntaxError as e:
        return 1, f"the applied file has a syntax error at line {e.lineno}"
    a, b = find(ast.parse(orig), cls, name), find(nt, cls, name)
    if a is None or b is None:
        return 1, f"{q} is missing from the {'source' if a is None else 'applied file'}"
    ol, nl = lines(orig), lines(new)
    fa, fb = ol[a.lineno - 1:a.end_lineno], nl[b.lineno - 1:b.end_lineno]
    if nl[:b.lineno - 1] + fa + nl[b.end_lineno:] != ol:
        return 1, f"the apply changed code outside {q}"
    if fa == fb:
        return 1, f"{q} is unchanged, so the mutant never went in"
    return 0, "placed"


def main(argv):
    if len(argv) in (5, 6) and argv[1] == "apply":
        with open(argv[2], encoding="utf-8") as f:
            mutants = f.read()
        with open(argv[3], encoding="utf-8") as f:
            orig = f.read()
        try:
            out = splice(orig, mutants, argv[4])
        except (LookupError, SyntaxError) as e:
            print(f"mutapply: can't apply {argv[4]}: {e}", file=sys.stderr)
            return 1
        with open(argv[5] if len(argv) == 6 else argv[3], "w", encoding="utf-8") as f:
            f.write(out)
        return 0
    if len(argv) == 5 and argv[1] == "check":
        with open(argv[2], encoding="utf-8") as f:
            orig = f.read()
        with open(argv[3], encoding="utf-8") as f:
            new = f.read()
        rc, why = check(orig, new, argv[4])
        print(why)
        return rc
    print("\n".join(__doc__.split("\n")[2:4]), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))

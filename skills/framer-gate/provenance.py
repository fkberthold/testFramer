"""Read the provenance block in each harness test, and hold new tests to it.

usage: provenance.py check --repo ROOT --branch B [--base main] [--framer DIR] [--notes FILE]
       provenance.py list ROOT [PATH ...]
       provenance.py stakes --framer DIR FILE ...
       provenance.py new --repo ROOT --branch B [--base main]

Each test says why it exists in four lines, in its docstring or in the
comment block right above it (or first inside it):

    Driver: stake 1, doc-3
    Proves: five coffees on a 1000 cent balance get 402
    Oracle: doc-3
    Kind: spec

check reads the test files the branch changed against the base, finds the
tests the base lacks, and prints one line per problem: a missing field, a
Kind other than spec or characterization, a Driver of no known form, an
entry, stake or pick the .framer files don't hold, or no assertion (the
floor). A Driver of "pick intent-<entry>" names Frank's answer to an intent
pick, which backs Kind spec on a char oracle once he answered it.

A test that holds a doc against a known bug uses pytest's strict marker,
@pytest.mark.xfail(strict=True, reason="doc-3 real bug: ..."). check flags
a bare pytest.xfail() call, a marker without strict=True, and a reason with
no entry id or no "real bug". Either of the first two passes quietly once
the bug is fixed (testFramer-own.114).

With --framer, check also reads the worker's brief, briefs/<id>.md for
branch bead/<id>. Each line tagged [frank] needs a [frank] line behind it:
in picks.md (a pick Frank answered, named by key or entry, or the same
words) or in --notes, a file of the bead's notes. With no --notes, the
brief's tags are named on a "skip:" line.

check also prints an "xfail:" line for each new test with a strict xfail
marker, which pins a real bug, and a "char:" line with the Driver for each
new characterization test. Neither fails the check. The gate's route.sh
reads them (testFramer-own.120).

With --framer, each new Kind spec test also gets a "backed:", "unbacked:"
or "unclear:" line (testFramer-own.121). check takes the literal values its
assertions hold (the expected side of a compare, an assert call's
arguments, a status line) and looks for them in the Claim of each Oracle
entry, and in the quoted words of its Message: line. A number matches the
same value in any format, as 1,048,576, 1_048_576 or 1024**2, and a string
matches when the Claim holds it or it holds a phrase the Claim quotes. A
test is backed when any entry it cites backs it (testFramer-own.163). It's
unbacked when a cited entry has an Open: line, or when a Claim names a
value no assertion matches and no other entry backs it. It's unclear when
the assertions hold no value, or the Claims name none. A Hypothesis
property, which relates a call to its own input, backs an entry whose
Claim states it (see _props), or the entries it cites when they state it
together. A Claim that states a rule in words backs a test whose every
asserted value is one it put in itself: a literal it hands a call, or that
literal with parts cut out (testFramer-own.186). None of the three fails
the check. route.sh stops the auto merge on unbacked and unclear.

An Oracle may also cite "docstring <path>:<line>", the docstring of a SUT
function a contract-first test was written from (testFramer-own.124). The
line is the def or any line of the docstring, read from the branch. A
Python docstring is read with ast, and in another language the comment
block on or above the line counts. It backs Kind spec, its text is held to
the assertions the way a Claim is, and one that names no docstring there
is a problem.

An Oracle may cite a standard definition too, as "definition sample
skewness (Fisher-Pearson adjusted G1), independent calc", with a
"Reference:" line naming its source (testFramer-6ew.6). A definition with
no Reference line is a problem. Each assertion's two sides are read with
ast, following locals and helper functions in the file. The side with no
SUT call is the expected one. It backs the test when it computes, by a
formula or a reference library. It prints "fromsut:" when it calls the
SUT's package (the top folders and modules of sut/), a harness module that
imports it, or a call the target function makes for its value: one its
Driver's probes or the other side name, other than building blocks such as
sum, mean or sqrt, or the call it returns. A literal under a definition is
"unclear:". route.sh stops on fromsut. A Python test only.
Three more things back a spec test (testFramer-own.140). An intent pick
Frank answered, named in the Driver, backs a value its chosen If line or
its Evidence names, whatever the entry says. A test with no literal value
that calls a function from a file under harness/ on the base branch that
writes a manifest is backed by that fixture. An entry's Message: line also
backs exit 2 and "error:" when a parser.error prints it, and the level of
a logging call, as [WARNING]. A string bound at module level, as MSG =
"...", counts as its value.

A test whose only values are strings copied from the SUT's code, which no
doc, expectation or pick names, gets a "wording:" line and fails the check
(testFramer-own.139). A char entry backs it only when tagged [frank] or
[agreed]. Tests are documentation, and one that pins wording misleads.
Exit 0 with "ok: <n> new tests ...", 1 on any problem, 2 when it couldn't run.

stakes prints a "provenance:" line for each line of the files that calls a
stake Frank's, as "your stake" or "your merge stake", or tags a stake line
[frank], while DIR/stakes.md holds no line he typed (testFramer-own.168).
Recon's areas are its guesses, tagged [claude]. Exit 1 when it printed any.
With --framer, check runs it on the worker's brief too.

list prints a TSV, one row per test under the paths (default: all tracked
test files): file, line, test, driver, proves, oracle, kind, asserts.

new prints file TAB test for each test the branch adds, the ones check
counts. The kill check reads it to credit a new JS test with its kills.

Python is read with ast, so a class method is Class::test and an assertion
is an assert statement, pytest.raises or warns, a call named assert* or
expect*, or a call to a function in the same file that asserts. Go, JS and
TS, Java, Kotlin, C#, Scala and bats are read per test by pattern. A JS or
TS test is an it() or test() call at any depth. Its block is a // or /* */
comment, and a call to a name the file imports from node:assert is an
assertion (testFramer-6w8.26). A .hurl file is one test: its block is the
comment block before the first request, and each HTTP status line and
[Asserts] line is an assertion. A test file in any other language, or one
that holds no test it can read, is named on a "skip:" line and never fails.
A test file is one named like a test (a JS or TS one as *.test.*, *-test.*,
*_test.*, *.spec.*, *-spec.*, *_spec.* or test-*), a .hurl, .feature,
.robot or .txtar file, or a file under harness/<layer>/ that a run script
in its folder names outside a comment (testFramer-own.129) or by a glob
that gives its extension, as *-check.mjs. A config file such as pytest.ini
or requirements.txt isn't one (.186).
A support file, as conftest.py, __init__.py or a helpers file, that holds
no test is passed over with no line (.140).

A Java, Kotlin, C# or Scala file under harness/ that holds a test it can
read is a test file whatever its name, such as an FsCheck CoreProperties.cs.
So is a Jest file under __tests__/ and a Java *IT failsafe test. A property
that returns bool counts each return, or its => body, as an assertion. A
promptfoo config is one test per item of its tests: list, with the comment
block above the item, its description: as the name and each assert type as
an assertion. A promptfoo config that loads its tests from a file, and a run
script that calls Schemathesis, get a "skip:" line with the reason, which
routes the bead live. A pytest case that calls case.call_and_validate() or
case.validate_response() asserts (testFramer-own.131).
"""
import ast
import fnmatch
import os
import re
import subprocess
import sys

FIELDS = ("Driver", "Proves", "Oracle", "Kind")
KINDS = ("spec", "characterization")
ENTRY_RE = re.compile(r"\b(dict|doc|inv|char)-[a-z0-9-]*[0-9]\b")
DRIVER_RE = re.compile(
    r"^(stake [0-9]+|(doc|inv|dict)-[a-z0-9-]*[0-9]|dict|hole \S+|survivor \S+|probe \S+|hotspot \S+|"
    r"pick intent-(dict|doc|inv|char)-[a-z0-9-]*[0-9])$")
PICK_RE = re.compile(r"\bpick (intent-[^\s,]+)")
DOCSTRING_RE = re.compile(r"\bdocstring\s+([^\s,:]+):([0-9]+)(?:-[0-9]+)?")
# A cited standard definition, as "definition sample skewness (Fisher-Pearson
# adjusted G1), independent calc" (testFramer-6ew.6).
DEFINITION_RE = re.compile(r"\bdefinition\s+([^,;]*[^,;\s])")

# Test files by name, then per language: a test's first line, and what
# counts as an assertion inside it.
TEST_FILE = re.compile(
    r"(^|/)(test_[^/]*\.py|[^/]*_test\.py|[^/]*_test\.go|[^/]*[-_.](test|spec)\.[cm]?[jt]sx?|test-[^/]*\.[cm]?[jt]sx?|"
    r"[^/]*(Tests?|IT|ITCase)\.(java|kt|cs)|__tests__/(?:[^/]+/)*[^/]*\.[cm]?[jt]sx?|promptfooconfig[^/]*\.ya?ml|[^/]*(Spec|Test|Suite)\.scala|[^/]*\.bats|[^/]*_test\.[a-z]+|test_[^/]*\.[a-z]+|"
    r"[^/]*\.(hurl|feature|robot|txtar))$")
LANGS = {
    ".go": (r"^func ((Test|Fuzz)\w*)\(\w+ \*testing\.[TF]\)",
            r"\bt\.(Error|Errorf|Fatal|Fatalf|Fail|FailNow)\b|\b(assert|require)\.\w+\(|\bcmp\.Diff\b"),
    # A JS test's name ends at the quote mark it opened with, so "doesn't
    # drop" reads whole. Each assertion form of node:assert, Jest, Vitest,
    # chai, AVA and tap counts, and a node:assert name the file imports
    # (see JS_ASSERT_IMPORT).
    ".js": (r"^\s*(?:await\s+)?(?:it|test)(?:\.\w+)?\s*\(\s*(?P<q>['\"`])(?P<n>.+?)(?<!\\)(?P=q)",
            r"\bexpect\s*\(|\bassert\b|\.should\b|\bt\.(is|not|deepEqual|notDeepEqual|like|true|false|truthy|falsy|"
            r"regex|notRegex|throws|throwsAsync|notThrows|notThrowsAsync|snapshot|ok|notOk|equal|same|strictSame|"
            r"match|rejects|resolves|fail)\b"),
    ".java": (r"^\s*@(?:Test|ParameterizedTest|Property)\b()",
              r"\bassert\w*\s*\(|\bassert\s|\bverify\s*\(|\bAssertions\."),
    ".cs": (r"^\s*\[(?:Fact|Theory|Test|TestMethod|TestCase|Property)\b()",
            r"\bAssert\.|\.Should\(\)|\bVerify\(|\.ToProperty\(\)|\bProp\.ForAll\b"),
    ".scala": (r"^\s*(?:test|property)\s*\(\s*\"(.+?)\"|^\s*\"(.+?)\"\s+(?:in|should|must)\s*\{",
               r"\bassert\w*\s*\(|\bshould\b|\bmust\b|shouldBe|\bexpect\s*\("),
    ".bats": (r"^@test\s+[\"'](.+?)[\"']",
              r"^\s*(!\s*)?\[\[?\s|\bassert\w*|\brefute\w*|\bgrep\s+-q|\btest\s+-"),
}
JS_EXT = (".js", ".ts", ".tsx", ".jsx", ".mjs", ".cjs", ".mts", ".cts")
for _e in JS_EXT[1:]:
    LANGS[_e] = LANGS[".js"]
LANGS[".kt"] = LANGS[".java"]
COMMENT = re.compile(r"^\s*(//+|#+|\*+/?|/\*+|--)\s?")
# The names a JS file binds from node:assert or assert/strict, as
# import { strictEqual } from 'node:assert/strict' or
# const { deepEqual: eq } = require('assert'). A call to one asserts.
_ASSERT_MOD = r"""['"](?:node:)?assert(?:/strict)?['"]"""
JS_ASSERT_IMPORT = (re.compile(r"\bimport\s*\{([^}]*)\}\s*from\s*" + _ASSERT_MOD),
                    re.compile(r"\b(?:const|let|var)\s*\{([^}]*)\}\s*=\s*require\s*\(\s*" + _ASSERT_MOD))
JS_ASSERT_DEFAULT = (re.compile(r"\bimport\s+(?:\*\s+as\s+)?(\w+)\s+from\s*" + _ASSERT_MOD),
                     re.compile(r"\b(?:const|let|var)\s+(\w+)\s*=\s*require\s*\(\s*" + _ASSERT_MOD))
# A property that returns bool asserts with each return, or its => body.
BOOL_DECL = re.compile(r"\b(bool|boolean|Boolean|Property)\s+\w+\s*\(")
# Languages whose test runner reads any file in the test project, so a file
# under harness/ is a test file when it holds a test.
BY_CONTENT = (".java", ".kt", ".cs", ".scala")
# Files a test layer loads that hold no test: pytest's conftest.py, a
# package's __init__.py, bats and shell helpers (testFramer-own.140).
SUPPORT = re.compile(r"(^|/)(conftest\.py|__init__\.py|setup_suite\.bash|test_helper\.bash|[^/]*helpers?\.[a-z]+)$")
# Files a run script names that configure the runner or pin its packages,
# as pytest.ini or requirements.txt. They hold no test (testFramer-own.186).
CONFIG = re.compile(r"(^|/)([^/]*\.(ini|cfg|toml|txt|lock|conf|properties|env)|package(-lock)?\.json|"
                    r"tsconfig[^/]*\.json|\.[^/]*rc(\.json)?)$")
SCHEMATHESIS = re.compile(r"\bschemathesis\b|(^|[\s;&|(])st\s+run\b", re.M)


class Skip(Exception):
    """A test file the check can't read, with the reason for the skip: line."""


def lang(path):
    if path.endswith((".py", ".hurl")):
        return os.path.splitext(path)[1]
    if path.endswith((".yaml", ".yml")):
        return ".yaml"
    ext = os.path.splitext(path)[1]
    return ext if ext in LANGS else None


def fields(text):
    """The four fields, and a Reference line, from a docstring or comment
    lines, first value wins."""
    got = {}
    for line in text.split("\n"):
        line = re.sub(r"\s*\*+/\s*$", "", COMMENT.sub("", line)).strip()
        m = re.match(r"^(Driver|Proves|Oracle|Kind|Reference):\s*(.*)$", line)
        if m and m.group(1) not in got:
            got[m.group(1)] = m.group(2).strip()
    return got


# ---- Python ----

def _asserts(node, helpers):
    n = 0
    for sub in ast.walk(node):
        if isinstance(sub, ast.Assert):
            n += 1
        elif isinstance(sub, ast.Call):
            f = sub.func
            name = f.id if isinstance(f, ast.Name) else f.attr if isinstance(f, ast.Attribute) else ""
            owner = f.value.id if isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) else ""
            if name.lower().startswith(("assert", "expect")) or (owner == "pytest" and name in ("raises", "warns", "fail")) \
                    or name in ("call_and_validate", "validate_response"):
                n += 1
            elif isinstance(f, ast.Name) and name in helpers:
                n += 1
    return n


def _lits(node, consts=None, env=None):
    """The literal values in an expected-side expression. A name bound to a
    string at module level, as MSG = "...", counts as its string. So does a
    local the test binds to literal data, or an item of it, as rows[0][1]
    (testFramer-own.186)."""
    consts = consts or {}
    env = env or {}
    if isinstance(node, ast.Constant):
        return [node.value]
    if isinstance(node, ast.Name) and node.id in consts:
        return [consts[node.id]]
    if isinstance(node, ast.Name) and node.id in env:
        bound = env[node.id]
        if isinstance(bound, tuple):  # a for loop's name, each item of a literal list
            return [v for e in bound[1].elts for v in _lits(e, consts)]
        try:
            return _flat(_eval(node, env, consts))
        except ValueError:
            return []
    if isinstance(node, ast.Subscript):
        try:
            return _flat(_eval(node, env, consts))
        except ValueError:
            # A literal table indexed by the test's input, as
            # {"KB": 1024, "MB": 1048576}[unit], expects one of its values
            # (testFramer-y7l, run 12's size parsing test).
            return _lits(node.value, consts, env) if isinstance(node.value, (ast.Dict, ast.List, ast.Tuple)) else []
    if isinstance(node, ast.BinOp):
        # n * 1024 expects a multiple of 1024.
        return _lits(node.left, consts, env) + _lits(node.right, consts, env)
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub) and isinstance(node.operand, ast.Constant):
        return [-node.operand.value] if isinstance(node.operand.value, (int, float)) else []
    if isinstance(node, (ast.List, ast.Tuple, ast.Set)):
        return [v for e in node.elts for v in _lits(e, consts)]
    if isinstance(node, ast.Dict):
        return [v for e in node.keys + node.values if e is not None for v in _lits(e, consts)]
    if isinstance(node, ast.JoinedStr):
        return [v.value for v in node.values if isinstance(v, ast.Constant)]
    return []


def _test_lits(node, consts=None, env=None):
    """The literals an assert statement's test compares against."""
    if isinstance(node, ast.Compare):
        return [v for o in [node.left] + node.comparators for v in _lits(o, consts, env)]
    if isinstance(node, ast.BoolOp):
        return [v for o in node.values for v in _test_lits(o, consts, env)]
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.Not):
        return _test_lits(node.operand, consts, env)
    if isinstance(node, ast.Call):
        return [v for a in node.args for v in _lits(a, consts, env)]
    return []


def _bindings(node):
    """{name: expr} for each local a test binds once: x = e, a, b = e (as
    e[0], e[1]), and for x in [literal list] (as ("each", list))."""
    out, seen = {}, set()
    for sub in ast.walk(node):
        pairs = []
        if isinstance(sub, ast.Assign) and len(sub.targets) == 1:
            t = sub.targets[0]
            if isinstance(t, ast.Name):
                pairs.append((t.id, sub.value))
            elif isinstance(t, (ast.Tuple, ast.List)):
                pairs += [(e.id, ast.Subscript(value=sub.value, slice=ast.Constant(i), ctx=ast.Load()))
                          for i, e in enumerate(t.elts) if isinstance(e, ast.Name)]
        elif isinstance(sub, (ast.For, ast.comprehension)) and isinstance(sub.target, ast.Name) and \
                isinstance(sub.iter, (ast.List, ast.Tuple, ast.Set)):
            pairs.append((sub.target.id, ("each", sub.iter)))
        for name, expr in pairs:
            if name in seen:
                out.pop(name, None)  # bound twice, so no one value
            else:
                out[name] = expr
            seen.add(name)
    return out


def _eval(node, env, consts, depth=0):
    """The literal value of an expression built from constants and locals
    bound to literal data, or ValueError."""
    if depth > 20:
        raise ValueError(node)
    if isinstance(node, ast.Constant):
        return node.value
    if isinstance(node, ast.Name):
        if node.id in consts:
            return consts[node.id]
        if node.id in env and not isinstance(env[node.id], tuple):
            return _eval(env[node.id], env, consts, depth + 1)
        raise ValueError(node)
    if isinstance(node, (ast.List, ast.Tuple)):
        return [_eval(e, env, consts, depth + 1) for e in node.elts]
    if isinstance(node, ast.Dict) and None not in node.keys:
        return {_eval(k, env, consts, depth + 1): _eval(v, env, consts, depth + 1) for k, v in zip(node.keys, node.values)}
    if isinstance(node, ast.Subscript):
        try:
            return _eval(node.value, env, consts, depth + 1)[_eval(node.slice, env, consts, depth + 1)]
        except (KeyError, IndexError, TypeError) as e:
            raise ValueError(node) from e
    raise ValueError(node)


def _flat(v):
    if isinstance(v, dict):
        return [x for k, w in v.items() for x in _flat(k) + _flat(w)]
    if isinstance(v, (list, tuple)):
        return [x for w in v for x in _flat(w)]
    return [v]


def _inputs(node, env, consts, helpers):
    """The literals a test hands the code it runs: every constant in a call
    outside its assertions, following locals to what they're bound to
    (testFramer-own.186). A value the test asserts that it also put in is
    one it built from its own input."""
    # A literal a compare filters on, as next(l for l in out if "x" in l),
    # is one the test looks for, not one it put in.
    skip = {id(n) for a in ast.walk(node) if isinstance(a, (ast.Assert, ast.Compare)) or
            isinstance(a, ast.Call) and (_call_name(a.func).lower().startswith(("assert", "expect")) or
                                         _call_name(a.func) in helpers)
            for n in ast.walk(a)}
    inside = set(skip)
    out, todo, seen = [], [], set()
    for sub in ast.walk(node):
        if isinstance(sub, ast.Call) and id(sub) not in inside:
            todo.append(sub)
            inside |= {id(n) for n in ast.walk(sub)}
    while todo:
        for n in ast.walk(todo.pop()):
            if id(n) in skip:
                continue
            if isinstance(n, ast.Constant) and isinstance(n.value, (str, bytes, int, float)):
                out.append(n.value)
            elif isinstance(n, ast.Name) and n.id in consts:
                out.append(consts[n.id])
            elif isinstance(n, ast.Name) and n.id in env and n.id not in seen:
                seen.add(n.id)
                bound = env[n.id]
                todo.append(bound[1] if isinstance(bound, tuple) else bound)
    return out


def _pieces(v, s):
    """True when v is s with parts cut out: its characters come from s in
    order, in runs that average 3 or more."""
    i, pos, n = 0, 0, 0
    while i < len(v):
        k = 0
        while i + k < len(v) and s.find(v[i:i + k + 1], pos) >= 0:
            k += 1
        if not k:
            return False
        pos = s.find(v[i:i + k], pos) + k
        i += k
        n += 1
    return n * 3 <= len(v)


def _from_input(v, ins):
    """True when the test put the value in itself: the same number, or a
    string inside one of its input strings, or one with parts cut out."""
    if isinstance(v, bytes):
        v = v.decode("utf-8", "replace")
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return any(isinstance(i, (int, float)) and not isinstance(i, bool) and i == v for i in ins)
    if not isinstance(v, str):
        return False
    strs = [i.decode("utf-8", "replace") if isinstance(i, bytes) else i for i in ins if isinstance(i, (str, bytes))]
    if len(v) < 2:
        return v in strs
    return any(v in s or (len(v) >= 8 and _pieces(v, s)) for s in strs)


def _call_name(f):
    return f.id if isinstance(f, ast.Name) else f.attr if isinstance(f, ast.Attribute) else ""


def _parametrized(node):
    """{argument: [literal values]} from each @pytest.mark.parametrize on the test."""
    out = {}
    for d in node.decorator_list:
        if not (isinstance(d, ast.Call) and _call_name(d.func) == "parametrize" and len(d.args) >= 2):
            continue
        names = d.args[0]
        if isinstance(names, ast.Constant) and isinstance(names.value, str):
            names = [n.strip() for n in names.value.split(",") if n.strip()]
        elif isinstance(names, (ast.List, ast.Tuple)):
            names = [e.value for e in names.elts if isinstance(e, ast.Constant) and isinstance(e.value, str)]
        else:
            continue
        rows = d.args[1].elts if isinstance(d.args[1], (ast.List, ast.Tuple)) else []
        for row in rows:
            cells = row.elts if len(names) > 1 and isinstance(row, (ast.List, ast.Tuple)) else [row]
            for n, c in zip(names, cells):
                out.setdefault(n, []).extend(_lits(c))
    return out


def _read_params(node):
    """Names an assertion of the test reads."""
    return {n.id for a in ast.walk(node) if isinstance(a, ast.Assert) for n in ast.walk(a.test) if isinstance(n, ast.Name)}


def _values(node, helpers, consts=None, env=None):
    """Literal values a test's assertions hold, for the oracle check. A
    parametrize argument an assertion reads, as == kept, holds its rows'
    values (testFramer-y7l, run 12's date filter test)."""
    out = []
    env = env or {}
    params, read = _parametrized(node), _read_params(node)
    out += [v for n, vs in params.items() if n in read for v in vs]
    for sub in ast.walk(node):
        if isinstance(sub, ast.Assert):
            out += _test_lits(sub.test, consts, env)
            # A compare inside a call, as in any(... in r.getMessage() for r in ...),
            # or under a not, as in not [r for r in records if "--x" in r.getMessage()].
            if not isinstance(sub.test, ast.Compare):
                out += [v for c in ast.walk(sub.test) if isinstance(c, ast.Compare)
                        for o in [c.left] + c.comparators for v in _lits(o, consts)]
            # And one in the local an assertion reads, as in hits = [r for r in
            # records if "--x" in r.getMessage()], then assert len(hits) == 1 (.186).
            todo, seen = [sub.test], set()
            while todo:
                for n in ast.walk(todo.pop()):
                    if isinstance(n, ast.Name) and n.id in env and n.id not in seen and \
                            not isinstance(env[n.id], tuple):
                        seen.add(n.id)
                        todo.append(env[n.id])
                        out += [v for c in ast.walk(env[n.id]) if isinstance(c, ast.Compare)
                                for o in [c.left] + c.comparators for v in _lits(o, consts)]
        elif isinstance(sub, ast.Call):
            f, name = sub.func, _call_name(sub.func)
            owner = f.value.id if isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) else ""
            args = list(sub.args) + [k.value for k in sub.keywords]
            chained = (isinstance(f, ast.Attribute) and isinstance(f.value, ast.Call) and
                       _call_name(f.value.func).lower().startswith(("assert", "expect")))
            if owner == "pytest" and name in ("raises", "warns"):
                out += [_call_name(a) or (a.id if isinstance(a, ast.Name) else "") for a in sub.args[:1]]
                out += [v for k in sub.keywords if k.arg == "match" for v in _lits(k.value, consts)]
            elif name.lower().startswith(("assert", "expect")) or chained or (isinstance(f, ast.Name) and name in helpers):
                out += [v for a in args for v in _lits(a, consts)]
    return out


# What a property's assertion has to find in a Claim, by the call or the
# character it uses (testFramer-own.163). A call in neither table, other than
# an imported function, makes the assertion one no Claim can state.
WORDS = {
    "str": ("string", "text"), "int": ("integer", "whole number"), "float": ("float", "decimal", "number"),
    "bytes": ("byte",), "encode": ("byte", "encod"), "decode": ("byte", "decod"),
    "isalnum": ("alphanumeric", "alnum"), "isalpha": ("letter", "alphabetic"), "isdigit": ("digit",),
    "isnumeric": ("digit", "numeric"), "isspace": ("whitespace", "space"), "islower": ("lower",),
    "isupper": ("upper",), "lower": ("lower", "case"), "upper": ("upper", "case"),
    "strip": ("strip", "trim", "whitespace"), "len": ("length", "size", "count"), "sorted": ("sort", "order"),
    "startswith": ("start", "begin", "prefix"), "endswith": ("end", "suffix"), "abs": ("absolute",),
}
NEUTRAL = {"all", "any", "list", "tuple"}
CHARS = {"-": ("hyphen", "dash"), "_": ("underscore",), ".": ("dot", "period"), "/": ("slash",),
         "\\": ("backslash",), " ": ("space",), ",": ("comma",), ":": ("colon",), "@": ("at sign",)}


def _given(node):
    """True when a Hypothesis @given decorator feeds the test its input."""
    return any(_call_name(d.func if isinstance(d, ast.Call) else d) == "given" for d in node.decorator_list)


def _src(node):
    """An assertion as the brief would quote it, one line."""
    s = ast.unparse(node)
    return re.sub(r"^(\w+)\(\((.* for .*)\)\)$", r"\1(\2)", s)


def _props(node, imports):
    """What each assertion of a property test needs a Claim to state, as
    [{"src": text, "needs": [alternatives, ...]}]. A property relates a call
    to its own generated input, so it holds no literal value to match. Each
    need is a tuple of words, any of which the Claim has to hold: the name of
    the imported function it calls, then a word for each conversion,
    predicate and character it uses (testFramer-own.163)."""
    if not _given(node):
        return []
    a = node.args
    params = {x.arg for x in a.posonlyargs + a.args + a.kwonlyargs} - {"self"}
    local = {}
    for sub in ast.walk(node):
        if isinstance(sub, ast.Assign) and len(sub.targets) == 1 and isinstance(sub.targets[0], ast.Name):
            local[sub.targets[0].id] = sub.value
    out = []
    for sub in ast.walk(node):
        if not isinstance(sub, ast.Assert):
            continue
        exprs, seen, i = [sub.test], set(), 0
        while i < len(exprs):
            for n in ast.walk(exprs[i]):
                if isinstance(n, ast.Name) and n.id in local and n.id not in seen:
                    seen.add(n.id)
                    exprs.append(local[n.id])
            i += 1
        nodes = [n for e in exprs for n in ast.walk(e)]
        if not any(isinstance(n, ast.Name) and n.id in params for n in nodes):
            continue
        needs, sut, ok = [], False, True
        for n in nodes:
            if isinstance(n, ast.Call):
                name = _call_name(n.func)
                if isinstance(n.func, ast.Name) and name in imports:
                    needs.append((name.lower(),))
                    sut = True
                elif name in WORDS:
                    needs.append(WORDS[name])
                elif name not in NEUTRAL:
                    ok = False
            elif isinstance(n, ast.Constant) and isinstance(n.value, str) and n.value:
                if all(c in CHARS for c in n.value):
                    needs += [CHARS[c] for c in dict.fromkeys(n.value)]
                else:
                    needs.append((_norm(n.value),))
            elif isinstance(n, ast.Constant) and isinstance(n.value, (int, float)) and not _trivial(n.value):
                needs.append((n.value,))
        if ok and sut:
            out.append({"src": _src(sub.test), "needs": list(dict.fromkeys(needs))})
    return out


def _states(prop, text):
    """True when the text holds a word for each thing the assertion needs."""
    low = _norm(text)
    for need in prop["needs"]:
        if not any(_match(w, text) if not isinstance(w, str) else
                   re.search(r"(?<![a-z0-9])" + re.escape(w), low) for w in need):
            return False
    return True


def _is_pytest(f, name):
    """f is pytest.<name> or pytest.mark.<name>."""
    return (isinstance(f, ast.Attribute) and f.attr == name and
            (isinstance(f.value, ast.Name) and f.value.id == "pytest" or
             isinstance(f.value, ast.Attribute) and f.value.attr == "mark"))


def _xfail(node):
    """Problems with how a test marks an expected failure."""
    out = []
    for sub in ast.walk(node):
        if isinstance(sub, ast.Call) and _is_pytest(sub.func, "xfail") and not (
                isinstance(sub.func.value, ast.Attribute)):
            out.append('bare pytest.xfail() call, which passes once the bug is fixed. '
                       'Use @pytest.mark.xfail(strict=True, reason="<entry> real bug")')
            break
    for d in node.decorator_list:
        call = d if isinstance(d, ast.Call) else None
        f = call.func if call else d
        if not (_is_pytest(f, "xfail") and isinstance(f.value, ast.Attribute)):
            continue
        kw = {k.arg: k.value for k in (call.keywords if call else [])}
        strict = kw.get("strict")
        if not (isinstance(strict, ast.Constant) and strict.value is True):
            out.append("xfail marker isn't strict=True, so it passes once the bug is fixed")
        reason = kw.get("reason")
        text = reason.value if isinstance(reason, ast.Constant) and isinstance(reason.value, str) else ""
        if not (ENTRY_RE.search(text) and "real bug" in text.lower()):
            out.append('xfail reason doesn\'t cite an entry and "real bug"')
    return out


def _strict(node):
    """True when the test carries @pytest.mark.xfail(strict=True)."""
    for d in node.decorator_list:
        if isinstance(d, ast.Call) and _is_pytest(d.func, "xfail") and isinstance(d.func.value, ast.Attribute):
            for k in d.keywords:
                if k.arg == "strict" and isinstance(k.value, ast.Constant) and k.value.value is True:
                    return True
    return False


def python_tests(src):
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return None
    funcs = [n for n in tree.body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))]
    # A function in the file that isn't a test and asserts is a helper.
    helpers = {f.name for f in funcs if not f.name.startswith("test") and _asserts(f, set())}
    consts = {n.targets[0].id: n.value.value for n in tree.body
              if isinstance(n, ast.Assign) and len(n.targets) == 1 and isinstance(n.targets[0], ast.Name)
              and isinstance(n.value, ast.Constant) and isinstance(n.value.value, str)}
    imports = {a.asname or a.name: n.module for n in tree.body
               if isinstance(n, ast.ImportFrom) and n.module and not n.level for a in n.names}
    defs = {f.name: f for f in funcs}
    every = _imports(tree)

    def uses(fn, seen):
        """(module, name) for each imported function fn calls, itself or
        through a function in the file. A parameter shadows an import."""
        a = fn.args
        params = {x.arg for x in a.posonlyargs + a.args + a.kwonlyargs}
        out = set()
        for sub in ast.walk(fn):
            if not (isinstance(sub, ast.Call) and isinstance(sub.func, ast.Name)) or sub.func.id in params:
                continue
            nm = sub.func.id
            if nm in imports:
                out.add((imports[nm], nm))
            elif nm in defs and nm not in seen:
                out |= uses(defs[nm], seen | {nm})
        return out
    def helper_inputs(fn, seen=frozenset()):
        """The literals a function in the file hands the code, when the test
        calls it, as _export(...) building the messages run 12's date test
        filters."""
        out = []
        for sub in ast.walk(fn):
            if isinstance(sub, ast.Call) and isinstance(sub.func, ast.Name) and sub.func.id in defs \
                    and not sub.func.id.startswith("test") and sub.func.id not in seen:
                h = defs[sub.func.id]
                out += _inputs(h, _bindings(h), consts, helpers) + helper_inputs(h, seen | {sub.func.id})
        return out
    found = []
    for node in tree.body:
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith("test"):
            found.append((node.name, node))
        elif isinstance(node, ast.ClassDef) and node.name.startswith("Test"):
            for sub in node.body:
                if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef)) and sub.name.startswith("test"):
                    found.append((f"{node.name}::{sub.name}", sub))
    lines = src.split("\n")
    out = []
    for name, node in found:
        doc = ast.get_docstring(node) or ""
        # A comment block right above the def (or its decorators) also counts.
        top = min([node.lineno] + [d.lineno for d in node.decorator_list]) - 2
        above = []
        while top >= 0 and lines[top].strip().startswith("#"):
            above.insert(0, lines[top])
            top -= 1
        got = fields("\n".join(above))
        got.update(fields(doc))
        env = _bindings(node)
        out.append({"test": name, "line": node.lineno, "fields": got, "asserts": _asserts(node, helpers),
                    "xfail": _xfail(node), "pins": _strict(node), "values": _values(node, helpers, consts, env),
                    "inputs": _inputs(node, env, consts, helpers) + helper_inputs(node) +
                    [v for n, vs in _parametrized(node).items() if n not in _read_params(node) for v in vs],
                    "uses": sorted(uses(node, {node.name})), "props": _props(node, imports),
                    "py": (node, every, defs)})
    return out


# ---- other languages, by pattern ----

STRING = re.compile(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'|`([^`]*)`')
NUMBER = re.compile(r"(?<![\w.$-])-?[0-9]+(?:\.[0-9]+)?(?![\w.])")


def line_values(line):
    """Quoted strings and numbers on an assertion line, less shell variables
    and format verbs."""
    out = []
    for m in STRING.finditer(line):
        v = next((g for g in m.groups() if g is not None), "")
        v = re.sub(r"\$\{?\w+\}?|%[-+ #0-9.]*[a-zA-Z]|\*", " ", v).strip()
        if v:
            out.append(v)
    for m in NUMBER.finditer(STRING.sub(" ", line)):
        t = m.group(0)
        out.append(float(t) if "." in t else int(t))
    return out

def comment_lines(lines):
    """Per line, (in a comment, inside a /* */ block). A block's lines count
    whether or not they start with a * (testFramer-6w8.26)."""
    out, inside = [], False
    for l in lines:
        s = l.strip()
        if inside:
            out.append((True, True))
            inside = "*/" not in s
        elif s.startswith("/*"):
            out.append((True, True))
            inside = "*/" not in s[2:]
        else:
            out.append((bool(COMMENT.match(l)), False))
    return out


def js_asserts(src):
    """A pattern for calls to the names the file binds from node:assert,
    beyond the word assert, or None."""
    names = set()
    for rx in JS_ASSERT_IMPORT:
        for m in rx.finditer(src):
            for part in m.group(1).split(","):
                local = re.split(r"\s+as\s+|:", part.strip())[-1].strip()
                if re.match(r"^[A-Za-z_$][\w$]*$", local):
                    names.add(local)
    for rx in JS_ASSERT_DEFAULT:
        names |= {m.group(1) for m in rx.finditer(src)}
    names.discard("assert")
    if not names:
        return None
    alt = "|".join(sorted(re.escape(n) for n in names))
    return re.compile(r"(?<![\w$.])(?:" + alt + r")\s*(?:\(|\.\w)")


def pattern_tests(src, ext):
    start_re, assert_re = (re.compile(p) for p in LANGS[ext])
    lines = src.split("\n")
    cmt = comment_lines(lines)
    extra = js_asserts(src) if ext in JS_EXT else None
    starts = [i for i, l in enumerate(lines) if not cmt[i][1] and start_re.search(l)]
    # An attribute right under another start, as NUnit's [Property] under
    # [Test], belongs to the same test.
    starts = [i for k, i in enumerate(starts) if k == 0 or not all(
        re.match(r"^\s*([\[@]|$)", lines[j]) or cmt[j][0] for j in range(starts[k - 1], i))]
    out = []
    for k, i in enumerate(starts):
        m = start_re.search(lines[i])
        name = m.group("n") if "n" in m.groupdict() else next((g for g in m.groups() if g), "")
        end = starts[k + 1] if k + 1 < len(starts) else len(lines)
        decl = i
        if not name:
            # An annotation: the name is the next method's.
            for j in range(i + 1, min(i + 6, end)):
                mm = re.search(r"\b(?:void|fun|def|Task|bool|boolean|Boolean|Property|async\s+\w+)\s+(\w+)\s*\(", lines[j])
                if mm:
                    name, decl = mm.group(1), j
                    break
            name = name or f"test at line {i + 1}"
        # The comment block above the first line, then the first one inside.
        # A blank line inside a /* */ block doesn't end it.
        above, j = [], i - 1
        while j >= 0 and cmt[j][0] and (lines[j].strip() or cmt[j][1]):
            above.insert(0, lines[j])
            j -= 1
        inside, j = [], decl + 1
        while j < end and cmt[j][0] and (lines[j].strip() or cmt[j][1]):
            inside.append(lines[j])
            j += 1
        got = fields("\n".join(above))
        for key, v in fields("\n".join(inside)).items():
            got.setdefault(key, v)
        body = [lines[j] for j in range(decl + 1, end) if not cmt[j][0]]
        # A JS test on one line, as it('x', () => expect(f()).toBe(1)),
        # asserts after its name.
        if ext in JS_EXT and decl == i:
            body.insert(0, lines[i][m.end():])
        hits = [l for l in body if assert_re.search(l) or (extra and extra.search(l))]
        if BOOL_DECL.search(lines[decl]):
            hits += [l for l in body if re.search(r"\breturn\b", l) and l not in hits]
            if "=>" in lines[decl]:
                hits.append(lines[decl + 1] if decl + 1 < end else lines[decl])
        out.append({"test": name, "line": i + 1, "fields": got, "asserts": len(hits),
                    "values": [v for l in hits for v in line_values(l)]})
    return out


# ---- Hurl: one test per file ----

HURL_REQ = re.compile(r"^(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|CONNECT|TRACE|QUERY)\s+\S")
HURL_STATUS = re.compile(r"^HTTP(?:/[0-9.]+)?\s+([0-9]{3})\b")
HURL_QUERY = re.compile(r'^\w+(?:\s+"(?:[^"\\]|\\.)*")?\s*')


def hurl_tests(src, path):
    """A .hurl file as one test. The block is the comment lines before the
    first request. Each status line with a code, and each [Asserts] line, is
    an assertion. [Captures] lines aren't."""
    lines = src.split("\n")
    first = next((i for i, l in enumerate(lines) if HURL_REQ.match(l)), None)
    if first is None:
        return []
    got = fields("\n".join(l for l in lines[:first] if l.lstrip().startswith("#")))
    n, values, section = 0, [], ""
    for l in lines[first:]:
        t = l.strip()
        m = HURL_STATUS.match(t)
        if HURL_REQ.match(t) or m:
            section = ""
            if m:
                n += 1
                values.append(int(m.group(1)))
        elif re.match(r"^\[\w+\]$", t):
            section = t
        elif section == "[Asserts]" and t and not t.startswith("#"):
            n += 1
            values += line_values(HURL_QUERY.sub("", t, count=1))
    return [{"test": os.path.basename(path), "line": first + 1, "fields": got, "asserts": n, "values": values}]


# ---- promptfoo: one test per item of tests: ----

YAML_KEY = re.compile(r"^(\s*)(?:-\s+)?([A-Za-z_][\w-]*):\s*(.*)$")


def promptfoo_tests(src, path):
    """Each item of a promptfoo config's top-level tests: list as a test.
    Its block is the comment lines above the item, its name the item's
    description:, and each assert type an assertion."""
    lines = src.split("\n")
    top = {m.group(2): i for i, l in enumerate(lines) for m in [YAML_KEY.match(l)] if m and not m.group(1)}
    if not ("promptfoo" in os.path.basename(path) or "prompts" in top or "providers" in top):
        raise Skip("no provenance check for this language")
    if "tests" not in top:
        return []
    at = top["tests"]
    inline = YAML_KEY.match(lines[at]).group(3).split(" #")[0].strip()
    if inline:
        raise Skip(f"promptfoo loads its tests from {inline}, so read them live")
    end = next((i for i in range(at + 1, len(lines)) if lines[i].strip() and not lines[i][0].isspace()
                and not lines[i].startswith("#")), len(lines))
    items = [i for i in range(at + 1, end) if re.match(r"^\s*-\s", lines[i])]
    if not items:
        return []
    ind = min(len(lines[i]) - len(lines[i].lstrip()) for i in items)
    items = [i for i in items if len(lines[i]) - len(lines[i].lstrip()) == ind]
    out = []
    for k, i in enumerate(items):
        stop = items[k + 1] if k + 1 < len(items) else end
        above, j = [], i - 1
        while j > at and lines[j].lstrip().startswith("#"):
            above.insert(0, lines[j])
            j -= 1
        name, n, values, ain = f"test at line {i + 1}", 0, [], None
        for l in lines[i:stop]:
            if l.lstrip().startswith("#"):
                continue
            m = YAML_KEY.match(l)
            depth = len(l) - len(l.lstrip())
            if ain is not None and l.strip() and depth <= ain and not l.lstrip().startswith("-"):
                ain = None
            if m and m.group(2) == "description" and depth <= ind + 2 and name.startswith("test at line"):
                name = m.group(3).strip().strip("'\"") or name
            if m and m.group(2) == "assert":
                ain = len(m.group(1)) + (2 if l.lstrip().startswith("-") else 0)
                n += len(re.findall(r"\btype:", m.group(3)))
                values += line_values(m.group(3))
            elif ain is not None and re.match(r"^\s*-\s+type:", l):
                n += 1
            elif ain is not None and m and m.group(2) == "value" and m.group(3).strip():
                v = m.group(3).strip()
                values += line_values(v) or ([v] if v[0] not in "{[|>" else [])
        out.append({"test": name, "line": i + 1, "fields": fields("\n".join(above)), "asserts": n, "values": values})
    return out


def tests_in(path, src):
    e = lang(path)
    if e is None:
        return None
    if e == ".hurl":
        return hurl_tests(src, path)
    if e == ".yaml":
        return promptfoo_tests(src, path)
    return python_tests(src) if e == ".py" else pattern_tests(src, e)


# ---- the .framer files a block can cite ----

def entries(fdir):
    try:
        with open(os.path.join(fdir, "expectations.md"), encoding="utf-8") as f:
            return set(re.findall(r"^###\s+(\S+)", f.read(), re.M))
    except OSError:
        return None


def claims(fdir):
    """{entry id: (Claim text, has an Open: line)} from expectations.md. The
    quoted words of a Message: line join the Claim."""
    try:
        with open(os.path.join(fdir, "expectations.md"), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return {}
    out = {}
    for sect in re.split(r"^(?=###\s)", text, flags=re.M):
        m = re.match(r"^###\s+(\S+)", sect)
        if not m:
            continue
        claim, opened, on = [], False, False
        for line in sect.split("\n")[1:]:
            lab = re.match(r"^([A-Z][A-Za-z]*):\s*(.*)$", line)
            if lab:
                on = lab.group(1) == "Claim"
                opened = opened or lab.group(1) == "Open"
                if on:
                    claim.append(lab.group(2))
                elif lab.group(1) == "Message":
                    claim += ['"' + q + '"' for q in _quoted(lab.group(2))]
            elif on and line.strip():
                claim.append(line.strip())
        out[m.group(1)] = (" ".join(claim), opened)
    return out


def _norm(text):
    return " ".join(text.replace("`", "").lower().split())


def _quoted(text):
    return [next(g for g in m.groups() if g is not None) for m in STRING.finditer(text)]


# A number in a Claim as a person writes it: 1048576, 1,048,576, 1_048_576,
# 2.50, 1.2e6 or 1024**2 (testFramer-own.163).
CLAIM_NUMBER = re.compile(
    r"(?<![\w.])(-?[0-9]+)\s*(?:\*\*|\^)\s*([0-9]+)(?![\w]|\.[0-9])|"
    r"(?<![\w.])(-?[0-9]{1,3}(?:[,_][0-9]{3})+(?:\.[0-9]+)?|-?[0-9]+(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)(?![\w]|\.[0-9])")


def _claim_numbers(text):
    """(value, as written) for each number in the text."""
    for m in CLAIM_NUMBER.finditer(text):
        try:
            if m.group(1):
                b = int(m.group(2))
                if b <= 64:
                    yield int(m.group(1)) ** b, m.group(0)
            else:
                yield float(m.group(3).replace(",", "").replace("_", "")), m.group(3)
        except (ValueError, OverflowError):
            continue


def _match(v, claim):
    """What in the Claim v matches, or None. A number matches the same value
    in any format, and a string that is a number does too."""
    text = _norm(claim)
    if isinstance(v, str) and re.fullmatch(r"-?[0-9]+(?:\.[0-9]+)?", v.strip()):
        hit = _match(float(v), claim) if v.strip() not in text else None
        if hit:
            return hit
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        for val, written in _claim_numbers(text):
            if val == v:
                return written
        return None
    n = _norm(str(v))
    if len(n) >= 3 and n in text:
        return str(v)
    if 0 < len(n) < 3 and re.search(r"(?<!\w)" + re.escape(n) + r"(?!\w)", text):
        return str(v)
    for q in _quoted(claim):
        if len(_norm(q)) >= 3 and _norm(q) in n:
            return q
    return None


def _concrete(claim):
    """True when the Claim names a number or quotes a phrase."""
    return bool(_quoted(claim) or NUMBER.search(STRING.sub(" ", claim)))


def _core(v):
    """A string value less case, spacing and the brackets and colon around it."""
    return _norm(str(v)).strip("[]:() ")


def _trivial(v):
    """True, None, 0, 1, -1 and blank strings say too little to match."""
    return isinstance(v, bool) or v is None or not str(v).strip() or v in (0, 1, -1)


def backing(t, texts, implied=None):
    """("backed" | "unbacked" | "unclear", why) for a Kind spec test, or None
    when there's nothing to judge (testFramer-own.121). A docstring the
    Oracle cites counts as an entry whose Claim is its text (.124).

    Three more things back a test (.140). The If and Evidence lines of an
    intent pick Frank answered, which the Driver names, back it whatever the
    entry says, since his answer states the intent. A test with no literal
    value that draws its values from a fixture manifest on the base branch
    is backed by it. And implied holds what an entry's Message: line backs
    beyond its words: exit 2 and "error:" for a parser.error, the level of a
    logging call.

    A test is backed when any entry it cites backs it, since a second
    citation, such as the docstring an entry came from, often names no value
    (testFramer-own.163). An Open: line on any of them still stops it. A
    property assertion backs an entry whose Claim, with the If line of a pick
    the Driver names, states it (see _props)."""
    f = t["fields"]
    if f.get("Kind", "").strip() != "spec":
        return None
    implied = implied or {}
    # A cited definition computed apart from the SUT backs the test, and one
    # computed by the SUT stops it whatever the entries say (testFramer-6ew.6).
    d = t.get("definition")
    if d and d[0] != "unclear":
        return d
    docs = t.get("docstrings", {})
    texts = dict(texts, **{k: (v, False) for k, v in docs.items() if v is not None})
    ids = list(dict.fromkeys(m.group(0) for m in ENTRY_RE.finditer(f.get("Oracle", ""))))
    ids += list(docs)
    if not ids:
        return d or ("unclear", "Oracle names no entry")
    if any(e not in texts for e in ids):
        return None  # problems() already names the missing entry or docstring
    vals = list(dict.fromkeys(v for v in t.get("values", []) if not _trivial(v)))
    for key, (word, text) in t.get("picks", {}).items():
        hits = list(dict.fromkeys(h for h in (_match(v, text) for v in vals) if h))
        if hits:
            return ("backed", f"pick {key} ({word}) names {', '.join(hits[:5])}")
    if not vals and t.get("fixture"):
        return ("backed", f"values come from {t['fixture']}, a merged capability's data")
    shown = ", ".join(str(v) for v in vals[:5])
    picked = " ".join(text for _, text in t.get("picks", {}).values())
    backed, unbacked, unclear, opens = [], [], [], []
    for e in ids:
        claim, opened = texts[e]
        hits = [h for h in (_match(v, claim) for v in vals) if h]
        why = []
        for ints, strs, src in implied.get(e, []):
            got = [str(v) for v in vals if (v in ints if isinstance(v, int) else _core(v) in strs)]
            if got:
                hits += got
                why.append(src)
        hits = list(dict.fromkeys(hits))
        stated = [p["src"] for p in t.get("props", []) if _states(p, claim + " " + picked)]
        if opened:
            opens.append(f"{e} has an Open: line, so it can't back a test")
        elif hits:
            backed.append(f"{e} names {', '.join(hits[:5])}" + (f" ({', '.join(why)})" if why else ""))
        elif stated:
            backed.append(f"{e} states {stated[0]}")
        elif not vals:
            unclear.append(f"the assertions hold no value to compare with {e}")
        elif _concrete(claim):
            unbacked.append(f"asserts {shown}, which {e} doesn't name")
        elif all(_from_input(v, t.get("inputs", [])) for v in vals):
            backed.append(f"{e} states a rule, and the test holds its own input to it ({shown})")
        else:
            unclear.append(f"{e} names no value, so its words can't be held to {shown}")
    if opens:
        return ("unbacked", ". ".join(opens))
    if backed:
        return ("backed", ", ".join(backed))
    # The entries a test cites can state a property together, as an entry
    # that names the function and its docstring that says "string" (.186).
    every = " ".join(texts[e][0] for e in ids) + " " + picked
    stated = [p["src"] for p in t.get("props", []) if _states(p, every)]
    if len(ids) > 1 and stated:
        return ("backed", f"{' and '.join(ids)} state {stated[0]}")
    if unbacked:
        return ("unbacked", ". ".join(unbacked))
    return ("unclear", ". ".join(([d[1]] if d else []) + unclear))


def wording(t, backers, implied_strs, copied):
    """Why a test only pins wording, or None (testFramer-own.139). It does
    when every value its assertions hold is a string copied from the SUT's
    code that no doc, expectation or pick names. Tests are documentation,
    and a test that breaks on a harmless rewording misleads its reader."""
    if t.get("fixture"):
        return None
    vals = list(dict.fromkeys(v for v in t.get("values", []) if not _trivial(v)))
    strs = [v for v in vals if isinstance(v, str) and len(_core(v)) >= 3]
    # A key or flag name alone is structure. Wording is a phrase.
    if not any(" " in _core(v) for v in strs) or any(not isinstance(v, str) for v in vals):
        return None
    where = []
    for v in strs:
        if _core(v) in implied_strs or any(_match(v, b) for b in backers):
            return None
        at = copied(v)
        if not at:
            return None
        where.append(at)
    shown = ", ".join(repr(v) for v in strs[:3])
    return (f"pins wording: asserts only {shown}, copied from {', '.join(dict.fromkeys(where[:3]))}, "
            "and no doc, expectation or pick names it. Assert what a user or caller would notice")


def _doc_at(src, path, line):
    """The docstring that covers a line of a SUT file, or None."""
    if path.endswith(".py"):
        try:
            tree = ast.parse(src)
        except SyntaxError:
            return None
        best = None
        for n in ast.walk(tree):
            if not isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Module)):
                continue
            doc = ast.get_docstring(n)
            if not doc:
                continue
            body = n.body[0]
            top = body.lineno if isinstance(n, ast.Module) else min(
                [n.lineno] + [d.lineno for d in n.decorator_list])
            if top <= line <= body.end_lineno and (best is None or top >= best[0]):
                best = (top, doc)
        return best[1] if best else None
    lines = src.split("\n")
    i = line - 1
    if not 0 <= i < len(lines):
        return None
    if not (COMMENT.match(lines[i]) and lines[i].strip()):
        i -= 1
    if i < 0 or not (COMMENT.match(lines[i]) and lines[i].strip()):
        return None
    lo = hi = i
    while lo > 0 and COMMENT.match(lines[lo - 1]) and lines[lo - 1].strip():
        lo -= 1
    while hi + 1 < len(lines) and COMMENT.match(lines[hi + 1]) and lines[hi + 1].strip():
        hi += 1
    text = " ".join(COMMENT.sub("", l).strip() for l in lines[lo:hi + 1]).strip()
    return text or None


def docstrings(oracle, repo, br):
    """{"docstring <path>:<line>": text or None} for each docstring the
    Oracle cites, read from the branch, or the work tree when the branch
    lacks the file."""
    out = {}
    for m in DOCSTRING_RE.finditer(oracle or ""):
        path, line = m.group(1), int(m.group(2))
        cite = f"docstring {path}:{m.group(2)}"
        r = git(repo, "show", f"{br}:{path}")
        src = r.stdout if r.returncode == 0 else None
        if src is None:
            try:
                with open(os.path.join(repo, path), encoding="utf-8") as f:
                    src = f.read()
            except OSError:
                src = None
        out[cite] = _doc_at(src, path, line) if src is not None else None
    return out


def stake_count(fdir):
    try:
        with open(os.path.join(fdir, "stakes.md"), encoding="utf-8") as f:
            return sum(1 for l in f if l.strip() and not l.lstrip().startswith("#"))
    except OSError:
        return None


def picks(fdir):
    """{key: pick word} from picks.md, "" for an open pick, or None with no file."""
    try:
        with open(os.path.join(fdir, "picks.md"), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return None
    out, key = {}, None
    for line in text.split("\n"):
        if line.startswith("## "):
            key = line[3:].strip()
            out[key] = ""
        elif key and line.startswith("Pick:"):
            out[key] = (line[5:].split() or [""])[0]
    return out


def pick_texts(fdir):
    """{key: (pick word, the If line of that word plus the Evidence lines)}
    for each intent pick Frank answered with a word other than ask."""
    try:
        with open(os.path.join(fdir, "picks.md"), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return {}
    out = {}
    for sect in re.split(r"^(?=## )", text, flags=re.M):
        m = re.match(r"^## (\S+)", sect)
        pk = re.search(r"^Pick:\s*(\S+)", sect, re.M)
        if not (m and pk and m.group(1).startswith("intent-")) or pk.group(1) == "ask":
            continue
        word = pk.group(1)
        keep = [l for l in sect.split("\n") if l.startswith((f"If {word}:", "Evidence:"))]
        if keep:
            out[m.group(1)] = (word, " ".join(keep))
    return out


def sections(fdir):
    """{entry id: its section text} from expectations.md."""
    try:
        with open(os.path.join(fdir, "expectations.md"), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return {}
    return {m.group(1): sect for sect in re.split(r"^(?=###\s)", text, flags=re.M)
            for m in [re.match(r"^###\s+(\S+)", sect)] if m}


MESSAGE_RE = re.compile(r"^Message:\s*([^\s:]+):([0-9]+)(?:-([0-9]+))?\s+([^\"'`]*)", re.M)


def implied(sects, repo, br):
    """{entry id: [(ints, strs, why)]}: what an entry's Message: line backs
    beyond its quoted words (testFramer-own.140). A message argparse's
    parser.error prints exits 2 with "error:", and a logging call's level
    shows on its line, as [WARNING]."""
    out = {}
    for e, sect in sects.items():
        for m in MESSAGE_RE.finditer(sect):
            path, a, b, chan = m.group(1), int(m.group(2)), int(m.group(3) or m.group(2)), m.group(4).lower()
            lv = re.search(r"\blogg(?:ing|er)[ .](warning|warn|error|info|debug|critical|exception)\b", chan)
            if lv:
                level = {"warn": "warning", "exception": "error"}.get(lv.group(1), lv.group(1))
                out.setdefault(e, []).append((set(), {level}, f"logging {level} at {path}:{a}"))
                continue
            r = git(repo, "show", f"{br}:{path}")
            src = r.stdout.split("\n") if r.returncode == 0 else []
            for i in range(max(a - 4, 0), min(b, len(src))):
                if re.search(r"\.error\s*\(", src[i]) and "parser" in src[i]:
                    out.setdefault(e, []).append(({2}, {"error"}, f"parser.error at {path}:{i + 1}"))
                    break
    return out


CODE_EXT = (".py", ".go", ".js", ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".java", ".kt", ".cs", ".scala",
            ".rb", ".rs", ".php", ".c", ".h", ".cc", ".cpp", ".swift", ".ex", ".exs", ".sh")


def code_strings(repo, br):
    """(normalized fragment, path:line) for each string literal in the SUT's
    code on the branch, split at format placeholders. The SUT is sut/, or
    everything outside the rig's folders when there's none. Tests don't
    count as code."""
    names = git(repo, "ls-tree", "-r", "--name-only", br, "--", "sut").stdout.split("\n")
    if not any(names):
        names = [n for n in git(repo, "ls-tree", "-r", "--name-only", br).stdout.split("\n")
                 if not n.startswith(("harness/", ".framer/", ".claude/", ".beads/"))]
    names = [n for n in names if n.endswith(CODE_EXT) and not TEST_FILE.search(n)
             and not re.search(r"(^|/)(tests?|__tests__|spec)/", n)]
    if not names:
        return []
    r = subprocess.run(["git", "-C", repo, "cat-file", "--batch"], input="".join(f"{br}:{n}\n" for n in names).encode(),
                       capture_output=True)
    data, out, i = r.stdout, [], 0
    for n in names:
        head_end = data.index(b"\n", i)
        parts = data[i:head_end].split()
        i = head_end + 1
        if len(parts) < 3 or parts[1] != b"blob":
            continue
        size = int(parts[2])
        text = data[i:i + size].decode("utf-8", "replace")
        i += size + 1
        for ln, line in enumerate(text.split("\n"), 1):
            for m in STRING.finditer(line):
                lit = next((g for g in m.groups() if g is not None), "")
                for piece in re.split(r"\{[^}]*\}|%[-+ #0-9.]*[a-zA-Z]|\\n", lit):
                    c = _core(piece)
                    if len(c) >= 3:
                        out.append((c, f"{n}:{ln}"))
    return out


def copier(repo, br):
    """A function that names where the SUT's code holds a value, or None."""
    frags = None

    def where(v):
        nonlocal frags
        if frags is None:
            frags = code_strings(repo, br)
        c = _core(v)
        for f, at in frags:
            if c in f or (f in c and len(f) >= max(6, 0.4 * len(c))):
                return at
        return None
    return where


def fixture_of(t, repo, base):
    """The base branch file under harness/ that defines a function the test
    calls and writes a manifest, or None (testFramer-own.140). A capability
    merged before the test owns it, so the test can't have shaped it."""
    for mod, name in t.get("uses", []):
        tails = ("/" + mod.replace(".", "/") + ".py", "/" + mod.replace(".", "/") + "/__init__.py")
        for p in git(repo, "ls-tree", "-r", "--name-only", base, "--", "harness").stdout.split("\n"):
            if not ("/" + p).endswith(tails):
                continue
            src = git(repo, "show", f"{base}:{p}").stdout
            # A builder in a merged support capability counts like one that
            # writes a manifest: the test compares the output with the data it
            # built. Run 12's android_db package held no manifest and its
            # export test stopped as oracle unclear (testFramer-y7l).
            if re.search(r"^\s*def " + re.escape(name) + r"\b", src, re.M) and \
                    ("manifest" in src.lower() or p.startswith("harness/support/")):
                return p
    return None


# ---- a cited definition, computed apart from the SUT (testFramer-6ew.6) ----

# Building blocks a textbook formula is written in. The SUT calling one too
# doesn't make the test's calculation the SUT's, unless the SUT returns it.
BLOCKS = {
    "abs", "add", "all", "any", "append", "array", "asarray", "astype", "copy", "count", "cumprod", "cumsum",
    "DataFrame", "diff", "div", "dropna", "enumerate", "exp", "expm1", "fillna", "filter", "float", "index", "int",
    "isnan", "len", "list", "log", "log1p", "map", "max", "mean", "median", "min", "mul", "pow", "power", "prod",
    "range", "reshape", "round", "Series", "shift", "sorted", "sqrt", "square", "std", "sub", "sum", "to_numpy",
    "truediv", "tuple", "values", "var", "where", "zip",
}


def _imports(tree, pkg=None):
    """{local name: dotted path} for every import in a module, a relative one
    resolved against pkg, the module's own package."""
    out = {}
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            for a in n.names:
                out[a.asname or a.name.split(".")[0]] = a.name if a.asname else a.name.split(".")[0]
        elif isinstance(n, ast.ImportFrom):
            mod = n.module or ""
            if n.level:
                if not pkg:
                    continue
                parts = pkg.split(".")
                mod = ".".join(parts[:len(parts) - n.level + 1] + ([mod] if mod else []))
            if mod:
                for a in n.names:
                    out[a.asname or a.name] = f"{mod}.{a.name}"
    return out


def _dotted(node):
    """The root of a.b.c and its attribute names."""
    attrs = []
    while isinstance(node, ast.Attribute):
        attrs.insert(0, node.attr)
        node = node.value
    return node, attrs


def _callee(call, imports, env=()):
    """(how, name) for the function a call runs: module and its dotted path,
    or method and its attribute name."""
    root, attrs = _dotted(call.func)
    if isinstance(root, ast.Name) and root.id in imports and root.id not in env:
        return ("module", ".".join([imports[root.id]] + attrs))
    if isinstance(call.func, ast.Attribute):
        return ("method", call.func.attr)
    return ("builtin", _call_name(call.func))


def _refs(expr, env, imports, defs):
    """What an expression calls or names, following the locals it reads and
    the functions in its file it calls: [(how, name, shown)]. how is module
    (name is a dotted import path), method (a call on a value, by its
    attribute), local (a function in the file) or builtin."""
    out, seen = [], set()

    def visit(n, en):
        if isinstance(n, ast.Attribute):
            root, attrs = _dotted(n)
            if isinstance(root, ast.Name) and root.id in imports and root.id not in en:
                out.append(("module", ".".join([imports[root.id]] + attrs), ast.unparse(n)))
                return
            visit(n.value, en)
            return
        if isinstance(n, ast.Name):
            if not isinstance(n.ctx, ast.Load):
                return
            if n.id in en:
                if (n.id, id(en)) not in seen:
                    seen.add((n.id, id(en)))
                    b = en[n.id]
                    visit(b[1] if isinstance(b, tuple) else b, en)
            elif n.id in imports:
                out.append(("module", imports[n.id], n.id))
            return
        if isinstance(n, ast.Call):
            f = n.func
            if isinstance(f, ast.Attribute) and _callee(n, imports, en)[0] == "method":
                out.append(("method", f.attr, f".{f.attr}()"))
            elif isinstance(f, ast.Name) and f.id in defs and f.id not in en:
                out.append(("local", f.id, f.id))
                if ("def", f.id) not in seen:
                    seen.add(("def", f.id))
                    h = defs[f.id]
                    hen = _bindings(h)
                    for stmt in h.body:
                        visit(stmt, hen)
            elif isinstance(f, ast.Name) and f.id not in imports and f.id not in en:
                out.append(("builtin", f.id, f.id))
        for c in ast.iter_child_nodes(n):
            visit(c, en)
    visit(expr, env)
    return out


def _pairs(node):
    """The two sides each assertion compares: a == b, abs(a - b) < tol,
    isclose(a, b) and assert_allclose(a, b)."""
    out = []
    for sub in ast.walk(node):
        if isinstance(sub, ast.Assert):
            t = sub.test
            if isinstance(t, ast.Compare) and len(t.comparators) == 1:
                l, r = t.left, t.comparators[0]
                if isinstance(l, ast.Call) and _call_name(l.func) == "abs" and l.args and \
                        isinstance(l.args[0], ast.BinOp) and isinstance(l.args[0].op, ast.Sub):
                    out.append((l.args[0].left, l.args[0].right))
                else:
                    out.append((l, r))
            elif isinstance(t, ast.Call) and len(t.args) >= 2:
                out.append((t.args[0], t.args[1]))
        elif isinstance(sub, ast.Call) and _call_name(sub.func).lower().startswith(("assert", "expect")) \
                and len(sub.args) >= 2:
            out.append((sub.args[0], sub.args[1]))
    return out


def _computed(expr, env):
    """True when the expression, following its locals, calls or does
    arithmetic, so the test works the value out rather than typing it."""
    if isinstance(expr, ast.Call) and _call_name(expr.func) == "approx" and expr.args:
        expr = expr.args[0]
    todo, seen = [expr], set()
    while todo:
        for n in ast.walk(todo.pop()):
            if isinstance(n, (ast.Call, ast.BinOp)):
                return True
            if isinstance(n, ast.Name) and n.id in env and n.id not in seen:
                seen.add(n.id)
                b = env[n.id]
                todo.append(b[1] if isinstance(b, tuple) else b)
    return False


def sut_roots(repo, br):
    """The import names of the SUT's Python packages and modules on the
    branch: each folder or .py file at the top of sut/ or sut/src/."""
    out = set()
    for p in git(repo, "ls-tree", "-r", "--name-only", br, "--", "sut").stdout.split("\n"):
        parts = p.split("/")[1:]
        if parts[:1] == ["src"]:
            parts = parts[1:]
        if not p.endswith(".py") or not parts or TEST_FILE.search(p) or \
                re.search(r"(^|/)(tests?|docs?|examples?)/", "/".join(parts)):
            continue
        out.add(parts[0] if len(parts) > 1 else parts[0][:-3])
    return out - {"setup", "conftest", "noxfile"}


class Independence:
    """Judges a test whose Oracle cites a standard definition (testFramer-6ew.6).
    Its expected value has to come from a calculation in the test: the
    textbook formula, or a reference library that implements the definition.
    Never the SUT, never a harness module that imports it, and never the
    library call the SUT itself makes for that value."""

    def __init__(self, repo, br):
        self.repo, self.br = repo, br
        self.roots = sut_roots(repo, br)
        self._harness, self._taint, self._fns = None, {}, {}

    def tainted(self, dotted):
        """True when a dotted path lives in a harness module that imports the SUT."""
        if self._harness is None:
            self._harness = git(self.repo, "ls-tree", "-r", "--name-only", self.br, "--", "harness").stdout.split()
        parts = dotted.split(".")
        for k in range(len(parts), 0, -1):
            tails = ("/" + "/".join(parts[:k]) + ".py", "/" + "/".join(parts[:k]) + "/__init__.py")
            for p in self._harness:
                if not ("/" + p).endswith(tails):
                    continue
                if p not in self._taint:
                    try:
                        mods = _imports(ast.parse(git(self.repo, "show", f"{self.br}:{p}").stdout)).values()
                    except SyntaxError:
                        mods = []
                    self._taint[p] = any(m.split(".")[0] in self.roots for m in mods)
                if self._taint[p]:
                    return True
        return False

    def sut(self, ref):
        """Why a ref is the SUT, or None."""
        how, name, _ = ref
        if how != "module":
            return None
        if name.split(".")[0] in self.roots:
            return f"calls {name}, the SUT"
        if self.tainted(name):
            return f"calls {name}, which imports the SUT"
        return None

    def target(self, path, fn):
        """[(how, final name, top module, where)] for the calls a SUT function
        makes for its value: each call not a building block, and each call it
        returns, building block or not."""
        if (path, fn) not in self._fns:
            self._fns[(path, fn)] = self._calls(path, fn)
        return self._fns[(path, fn)]

    def _calls(self, path, fn):
        try:
            tree = ast.parse(git(self.repo, "show", f"{self.br}:{path}").stdout)
        except SyntaxError:
            return []
        fdef = next((n for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))
                     and n.name == fn.split(".")[-1]), None)
        if fdef is None:
            return []
        mod = re.sub(r"^sut/(src/)?", "", path)[:-3].replace("/", ".")
        pkg = mod[:-len(".__init__")] if mod.endswith(".__init__") else mod.rpartition(".")[0]
        imports = _imports(tree, pkg)
        top = {n.name: n for n in tree.body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))}
        where, env, out = f"{path} {fn}", _bindings(fdef), []
        for stmt in fdef.body:
            for how, name, _ in _refs(stmt, env, imports, top):
                if how in ("module", "method") and name.split(".")[-1] not in BLOCKS:
                    out.append((how, name.split(".")[-1], name.split(".")[0] if how == "module" else "", where))
        for r in ast.walk(fdef):
            if isinstance(r, ast.Return) and isinstance(r.value, ast.Call):
                how, name = _callee(r.value, imports, env)
                if how in ("module", "method"):
                    out.append((how, name.split(".")[-1], name.split(".")[0] if how == "module" else "", where))
        return list(dict.fromkeys(out))

    def targets(self, t, actual):
        """The SUT functions the test holds: those its Driver's probes name,
        and those its compared side calls."""
        out = set()
        for m in re.finditer(r"\bprobe (\S+?\.\w+):([\w.]+):", t["fields"].get("Driver", "")):
            out.add((m.group(1), m.group(2)))
        for how, name, _ in actual:
            parts = name.split(".")
            if how != "module" or parts[0] not in self.roots:
                continue
            for k in range(len(parts) - 1, 0, -1):
                stem = "/".join(parts[:k])
                hit = [p for base in ("sut/", "sut/src/") for p in (f"{base}{stem}.py", f"{base}{stem}/__init__.py")
                       if git(self.repo, "cat-file", "-e", f"{self.br}:{p}").returncode == 0]
                if hit:
                    out.add((hit[0], parts[-1]))
                    break
        return sorted(out)

    def shared(self, ref, calls):
        """Why a test's ref repeats the call the SUT makes for its value, or None."""
        how, name, shown = ref
        if how not in ("module", "method"):
            return None
        final, top = name.split(".")[-1], name.split(".")[0]
        for c_how, c_final, c_top, where in calls:
            if c_final == final and c_how == how and (how == "method" or c_top == top):
                return (f"calls {shown if how == 'method' else name}, which {where} calls for its value, "
                        "so it isn't independent")
        return None

    def judge(self, t):
        """("backed" | "fromsut" | "unclear", why), or None when the Oracle
        cites no definition."""
        f = t["fields"]
        m = DEFINITION_RE.search(f.get("Oracle", ""))
        if not m:
            return None
        name = m.group(1)
        if "py" not in t:
            return ("unclear", f"definition {name}, but the independence check reads Python tests only")
        node, imports, defs = t["py"]
        env = _bindings(node)
        bad, good, typed = [], [], []
        for a, b in _pairs(node):
            ra, rb = _refs(a, env, imports, defs), _refs(b, env, imports, defs)
            sa, sb = [w for w in map(self.sut, ra) if w], [w for w in map(self.sut, rb) if w]
            if not sa and not sb:
                continue
            # The side with no SUT call is the expected one. With a SUT call
            # on both, the right side is, as in assert actual == expected.
            exp, refs, act = (b, rb, ra) if sa else (a, ra, rb)
            shown = ast.unparse(exp)
            if sa and sb:
                bad.append(f"the expected side, {shown}, {sb[0]}")
                continue
            calls = [c for p, fn in self.targets(t, act) for c in self.target(p, fn)]
            lib = [w for w in (self.shared(r, calls) for r in refs) if w]
            if lib:
                bad.append(f"the expected side, {shown}, {lib[0]}")
            elif _computed(exp, env):
                by = [n for how, n, _ in refs if how == "local" or how in ("module", "method")
                      and n.split(".")[-1] not in BLOCKS and not n.startswith("pytest")]
                good.append(", ".join(dict.fromkeys(by)) or "its own arithmetic")
            else:
                typed.append(shown)
        ref = f.get("Reference", "").strip()
        if bad:
            return ("fromsut", bad[0])
        if good:
            return ("backed", f"definition {name}, computed in the test by {good[0]}, never by the SUT"
                    + (f" (Reference: {ref})" if ref else ""))
        if typed:
            return ("unclear", f"definition {name}, but the expected value is a literal ({typed[0]}), and the "
                    "script can't tell it from a copied SUT output. Compute it in the test, by the formula or a "
                    "reference library")
        return ("unclear", f"definition {name}, but no assertion compares the SUT's value with one computed in the test")


def kind_from(fields, pins, answers):
    """(kind, where the expected value comes from) as the evidence supports them (testFramer-1mq.14).

    A test's Kind line is the worker's word. The evidence is its Oracle, its
    answered picks and whether it's a strict xfail. A strict xfail asserts
    today's code is wrong, so its expected value can't be today's behavior.
    In run demo-qs-1, test_greeks_constant said characterization on char-2
    and asserted the opposite of char-2, and test_cagr_single cited char-3
    for a value the user's answer to intent-char-3 set. answers is picks()
    or None when picks.md isn't known, and then a named pick counts as set."""
    declared = (fields.get("Kind") or "").strip()
    oracle, drv = fields.get("Oracle") or "", fields.get("Driver") or ""
    cites = [m.group(0) for m in ENTRY_RE.finditer(oracle)]
    docs = [c for c in cites if not c.startswith("char-")]
    docs += [m.group(0) for m in DOCSTRING_RE.finditer(oracle)]
    docs += ["definition " + m.group(1) for m in DEFINITION_RE.finditer(oracle)]
    chars = [c for c in cites if c.startswith("char-")]
    picked = [(k, (answers or {}).get(k)) for k in PICK_RE.findall(drv)]
    picked = [(k, a) for k, a in picked if answers is None or a not in (None, "", "ask")]
    stakes = re.findall(r"\bstake [0-9]+\b", drv)
    # An answer to the pick about an entry the Oracle cites settles that entry,
    # ahead of a docstring line cited beside it. Run demo-qs-2's escape test
    # cited char-2 and html()'s docstring opening, which says nothing of
    # escaping, and TRACE named the docstring while the page named the answer.
    settled = [(k, a) for k, a in picked if k.startswith("intent-") and k[len("intent-"):] in cites]
    if settled:
        return "spec", "; ".join(f"the user's answer to {k}" + (f": {a.rstrip('.')}" if a else "") for k, a in settled)
    if docs:
        return "spec", ", ".join(dict.fromkeys(docs))
    if picked:
        return "spec", "; ".join(f"the user's answer to {k}" + (f": {a.rstrip('.')}" if a else "") for k, a in picked)
    if chars and pins:
        base = (stakes[0] + ", a behavior the user said matters") if stakes else "the test's own reasoning"
        return "spec", (f"{base}. {', '.join(chars)} records what the code does today, which the test says is wrong")
    if chars:
        return "characterization", f"{', '.join(chars)}, what the code does today"
    return declared, oracle


def settled_by(t, answers):
    """The intent picks Frank answered current for every char entry the
    Oracle cites, joined, or "" (testFramer-y7l). Then today's behavior is
    the intent, so a test written as characterization is spec in fact. In
    run 12 the e2e runner's pattern test kept Kind characterization on char-2
    after Frank answered current, and the gate stopped it live."""
    chars = [m.group(0) for m in ENTRY_RE.finditer(t["fields"].get("Oracle", "")) if m.group(0).startswith("char-")]
    if not chars or not answers or re.search(r"\b(dict|doc|inv)-", t["fields"].get("Oracle", "")):
        return ""
    keys = [f"intent-{c}" for c in chars]
    return ", ".join(keys) if all(answers.get(k) == "current" for k in keys) else ""


def problems(t, known, stakes, answers=None):
    f, name, out = t["fields"], t["test"], []
    for k in FIELDS:
        if not f.get(k):
            out.append(f"no {k} line")
    kind = f.get("Kind", "")
    if kind and kind not in KINDS:
        out.append(f"Kind is '{kind}', not spec or characterization")
    drv = f.get("Driver", "")
    for item in [d.strip() for d in drv.split(",") if d.strip()]:
        if not DRIVER_RE.match(item):
            out.append(f"Driver '{item}' isn't a stake, entry, hole, survivor, probe, hotspot, dict or pick intent-<entry>")
        m = re.match(r"^stake ([0-9]+)$", item)
        if m and stakes is not None and int(m.group(1)) > stakes:
            out.append(f"Driver names stake {m.group(1)}, and stakes.md has {stakes}")
    if known is not None:
        for key in ("Driver", "Oracle"):
            for m in ENTRY_RE.finditer(f.get(key, "")):
                if m.group(0) not in known:
                    out.append(f"{key} cites {m.group(0)}, which expectations.md doesn't hold")
    # A settled intent pick is Frank stating the intent, so it backs a spec
    # test whose oracle is a char entry (testFramer-own.112).
    answered = False
    for key in PICK_RE.findall(drv):
        got = None if answers is None else answers.get(key)
        if answers is None or got is None:
            out.append(f"Driver names pick {key}, which picks.md doesn't hold")
        elif got == "":
            out.append(f"Driver names pick {key}, which Frank hasn't answered")
        elif got == "ask":
            out.append(f"Driver names pick {key}, answered ask, so no test pins it")
        else:
            answered = True
    for cite, text in t.get("docstrings", {}).items():
        if text is None:
            out.append(f"Oracle cites {cite}, which holds no docstring there")
    if kind == "spec" and f.get("Oracle") and not re.search(r"\b(dict|doc|inv)-", f["Oracle"]) \
            and not DOCSTRING_RE.search(f["Oracle"]) and not DEFINITION_RE.search(f["Oracle"]) and not answered:
        out.append("Kind spec, but Oracle cites no dict, doc or inv entry and Driver names no answered intent pick, "
                   "and cites no definition")
    if kind == "characterization" and t.get("pins"):
        out.append("Kind characterization, but a strict xfail asserts today's code is wrong, so its expected value "
                   "isn't today's behavior. Say Kind spec and cite the doc, definition or answered pick it comes from")
    d = DEFINITION_RE.search(f.get("Oracle", ""))
    if d and not f.get("Reference"):
        out.append(f"Oracle cites definition {d.group(1)}, but no Reference: line names where it's defined")
    out += t.get("xfail", [])
    res = [("provenance", p) for p in dict.fromkeys(out)]
    if t["asserts"] == 0:
        res.append(("assertion", "no assertion"))
    return res


def _claim(line):
    """A line's words, less its [frank] tag and any "Field:" label."""
    line = re.sub(r"^\s*(-\s+)?[A-Z][A-Za-z ]*:\s*", "", line.replace("[frank]", ""))
    return " ".join(re.findall(r"[a-z0-9-]+", line.lower()))


def frank_tags(brief, fdir, notes):
    """Numbered brief lines tagged [frank] that no [frank] line backs."""
    try:
        with open(brief, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return []
    tagged = [(i + 1, l) for i, l in enumerate(lines) if "[frank]" in l]
    if not tagged:
        return []
    backing, keys = [], set()
    try:
        with open(os.path.join(fdir, "picks.md"), encoding="utf-8") as f:
            for sect in re.split(r"^(?=## )", f.read(), flags=re.M):
                if "[frank]" in sect:
                    keys.update(re.findall(r"\bintent-[^\s,]+", sect))
                    keys.update(m.group(0) for m in ENTRY_RE.finditer(sect))
                backing += [l for l in sect.split("\n") if "[frank]" in l]
    except OSError:
        pass
    try:
        with open(notes, encoding="utf-8") as f:
            backing += [l for l in f.read().split("\n") if "[frank]" in l]
    except OSError:
        pass
    claims = [c for c in (_claim(b) for b in backing) if c]
    bad = []
    for n, l in tagged:
        named = set(re.findall(r"\bintent-[^\s,]+", l)) | {m.group(0) for m in ENTRY_RE.finditer(l)}
        c = _claim(l)
        if named & keys or (c and any(c in b or b in c for b in claims)):
            continue
        bad.append(n)
    return bad


YOUR_STAKE = re.compile(r"\byour\s+(?:[\w-]+\s+){0,3}?stakes?\b", re.I)
STAKE_WORD = re.compile(r"\bstakes?\b", re.I)


def frank_stakes(fdir):
    """The lines Frank typed in stakes.md, less comments and blanks."""
    try:
        with open(os.path.join(fdir, "stakes.md"), encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip() and not l.lstrip().startswith("#")]
    except OSError:
        return []


def stake_claims(path, fdir):
    """(line number, problem) for each line that calls a stake Frank's while
    stakes.md holds none from him (testFramer-own.168)."""
    if frank_stakes(fdir):
        return []
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return []
    out = []
    for i, l in enumerate(lines, 1):
        m = YOUR_STAKE.search(l)
        if m:
            out.append((i, f'says "{m.group(0)}", and stakes.md holds no line Frank typed. '
                           "Name recon's area as [claude]"))
        elif "[frank]" in l and STAKE_WORD.search(l):
            out.append((i, "tags a stake [frank], and stakes.md holds no line Frank typed"))
    return out


def cmd_stakes(argv):
    if len(argv) < 3 or argv[0] != "--framer":
        print(__doc__.split("\n")[4], file=sys.stderr)
        return 2
    bad = [f"provenance: {p}:{n}: {msg}" for p in argv[2:] for n, msg in stake_claims(p, argv[1])]
    for l in bad:
        print(l)
    return 1 if bad else 0


def git(repo, *args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True)


def _globs(body):
    """The last path part of each glob in a run script, with one {a,b}
    group spread, as "**/*.test.{js,mjs}" gives *.test.js and *.test.mjs."""
    out = []
    for tok in re.findall(r"[^\s'\"=;|&()<>]*\*[^\s'\"=;|&()<>]*", body):
        m = re.search(r"\{([^{}]*)\}", tok)
        alts = [tok[:m.start()] + a + tok[m.end():] for a in m.group(1).split(",")] if m else [tok]
        out += [a.rsplit("/", 1)[-1] for a in alts]
    return out


def run_names(repo, br, path):
    """True when a run script in a folder under harness/ that holds path
    names the file, or a glob that matches its name and gives its extension,
    as *.js or *-check.mjs (testFramer-own.129, 6w8.26)."""
    base, ext = os.path.basename(path), os.path.splitext(path)[1]
    if base in ("run", "README.md") or not path.startswith("harness/"):
        return False
    d = os.path.dirname(path)
    while d.startswith("harness/"):
        r = git(repo, "show", f"{br}:{d}/run")
        # A comment can name a file it doesn't run, as "loaded by conftest.py",
        # and test_*.py isn't a glob of every .py file (testFramer-own.140).
        body = "\n".join(l for l in r.stdout.split("\n") if not l.lstrip().startswith("#"))
        if r.returncode == 0 and (re.search(r"(?<![\w.-])" + re.escape(base) + r"(?![\w.-])", body) or
                                  ext and any(g.endswith(ext) and fnmatch.fnmatchcase(base, g) for g in _globs(body))):
            return True
        d = os.path.dirname(d)
    return False


def by_content(path, src):
    """True when a file under harness/ in a BY_CONTENT language holds a test."""
    return path.startswith("harness/") and lang(path) in BY_CONTENT and bool(pattern_tests(src, lang(path)))


def is_test_file(repo, br, path, src):
    """True when check reads path on branch br as a test file."""
    return bool(TEST_FILE.search(path)) or (not CONFIG.search(path) and run_names(repo, br, path)) \
        or by_content(path, src)


def cmd_new(argv):
    """Print file TAB test for each test the branch adds, the tests check
    counts. The kill check reads it to credit a JS test with its kills, since
    node:test's JUnit names no file (testFramer-6w8.26)."""
    opts = {"--base": "main"}
    it = iter(argv)
    for a in it:
        if a not in ("--repo", "--branch", "--base"):
            print(__doc__.split("\n")[5], file=sys.stderr)
            return 2
        opts[a] = next(it, "")
    repo, br, base = opts.get("--repo"), opts.get("--branch"), opts["--base"]
    if not repo or not br or git(repo, "rev-parse", "-q", "--verify", f"{br}^{{commit}}").returncode:
        print(__doc__.split("\n")[5], file=sys.stderr)
        return 2
    for path in git(repo, "diff", "--name-only", "--diff-filter=AMR", f"{base}...{br}").stdout.split():
        new = git(repo, "show", f"{br}:{path}")
        if new.returncode or os.path.basename(path) == "run" or not is_test_file(repo, br, path, new.stdout):
            continue
        old = git(repo, "show", f"{base}:{path}")
        try:
            now = tests_in(path, new.stdout) or []
            before = {t["test"] for t in (tests_in(path, old.stdout) or [])} if old.returncode == 0 else set()
        except Skip:
            continue
        for t in now:
            if t["test"] not in before:
                print(f"{path}\t{t['test']}")
    return 0


def cmd_check(argv):
    opts = {"--base": "main", "--framer": "", "--notes": ""}
    it = iter(argv)
    for a in it:
        if a in ("--repo", "--branch", "--base", "--framer", "--notes"):
            opts[a] = next(it, "")
        else:
            print(__doc__.split("\n")[2], file=sys.stderr)
            return 2
    repo, br, base = opts.get("--repo"), opts.get("--branch"), opts["--base"]
    if not repo or not br:
        print(__doc__.split("\n")[2], file=sys.stderr)
        return 2
    if git(repo, "rev-parse", "-q", "--verify", f"{br}^{{commit}}").returncode:
        print(f"provenance.py: no branch {br}", file=sys.stderr)
        return 2
    known = entries(opts["--framer"]) if opts["--framer"] else None
    stakes = stake_count(opts["--framer"]) if opts["--framer"] else None
    answers = picks(opts["--framer"]) if opts["--framer"] else None
    texts = claims(opts["--framer"]) if opts["--framer"] else None
    sects = sections(opts["--framer"]) if opts["--framer"] else {}
    ptexts = pick_texts(opts["--framer"]) if opts["--framer"] else {}
    implies = implied(sects, repo, br)
    # What can back a string a test asserts: an entry that isn't a char
    # entry, or a char entry Frank stated or agreed, with no Open: line.
    backers = [texts[e][0] for e in (texts or {}) if not texts[e][1] and
               (not e.startswith("char-") or re.search(r"\[(frank|agreed)\]", sects.get(e, "")))]
    implied_strs = {s for v in implies.values() for _, strs, _ in v for s in strs}
    copied = copier(repo, br)
    indep = Independence(repo, br)
    changed = git(repo, "diff", "--name-only", "--diff-filter=AMR", f"{base}...{br}").stdout.split()
    lines, info, n = [], [], 0
    for path in changed:
        if path.startswith("harness/") and os.path.basename(path) == "run":
            r = git(repo, "show", f"{br}:{path}")
            if r.returncode == 0 and SCHEMATHESIS.search(r.stdout):
                lines.append(f"skip: {path}: Schemathesis builds its tests from the schema at run time, "
                             "so read the run line live")
            continue
        new = git(repo, "show", f"{br}:{path}")
        if new.returncode:
            continue
        if not is_test_file(repo, br, path, new.stdout):
            continue
        try:
            now = tests_in(path, new.stdout)
        except Skip as e:
            lines.append(f"skip: {path}: {e}")
            continue
        if now is None:
            if lang(path) is None:
                lines.append(f"skip: {path}: no provenance check for this language")
            else:
                lines.append(f"provenance: {path}: doesn't parse")
            continue
        if not now:
            if not SUPPORT.search(path):
                lines.append(f"skip: {path}: a test file with no test it can read")
            continue
        old = git(repo, "show", f"{base}:{path}")
        try:
            before = {t["test"] for t in (tests_in(path, old.stdout) or [])} if old.returncode == 0 else set()
        except Skip:
            before = set()
        for t in now:
            if t["test"] in before:
                continue
            n += 1
            t["docstrings"] = docstrings(t["fields"].get("Oracle", ""), repo, br)
            for kind, msg in problems(t, known, stakes, answers):
                lines.append(f"{kind}: {path}:{t['line']} {t['test']}: {msg}")
            # Info lines for the gate's route (testFramer-own.120). They never fail the check.
            if t.get("pins"):
                info.append(f"xfail: {path}:{t['line']} {t['test']}: strict expected failure, pins a real bug")
            if t["fields"].get("Kind", "").strip() == "characterization":
                settled = settled_by(t, answers)
                if settled:
                    info.append(f"settled: {path}:{t['line']} {t['test']}: Kind characterization, but Frank answered "
                                f"{settled} current, so the gate holds it as spec")
                else:
                    info.append(f"char: {path}:{t['line']} {t['test']}: Driver {t['fields'].get('Driver', '').strip()}")
            t["picks"] = {k: ptexts[k] for k in PICK_RE.findall(t["fields"].get("Driver", "")) if k in ptexts}
            t["fixture"] = fixture_of(t, repo, base)
            if t["fields"].get("Kind", "").strip() == "spec":
                t["definition"] = indep.judge(t)
            got = backing(t, texts, implies) if texts is not None else None
            if got:
                info.append(f"{got[0]}: {path}:{t['line']} {t['test']}: {got[1]}")
            if texts is not None:
                own = [v for v in t["docstrings"].values() if v] + [v[1] for v in t["picks"].values()]
                why = wording(t, backers + own, implied_strs, copied)
                if why:
                    lines.append(f"wording: {path}:{t['line']} {t['test']}: {why}")
    if opts["--framer"]:
        brief = os.path.join(opts["--framer"], "briefs", br.split("/", 1)[-1] + ".md")
        shown = os.path.relpath(brief, repo)
        if not opts["--notes"]:
            if frank_tags(brief, opts["--framer"], os.devnull):
                lines.append(f"skip: {shown}: [frank] tags not checked, no --notes")
        else:
            for ln in frank_tags(brief, opts["--framer"], opts["--notes"]):
                lines.append(f"provenance: {shown}:{ln}: [frank] tag that no [frank] line in picks.md or the notes backs")
        for ln, msg in stake_claims(brief, opts["--framer"]):
            lines.append(f"provenance: {shown}:{ln}: {msg}")
    bad = [l for l in lines if not l.startswith("skip:")]
    for l in lines + info:
        print(l)
    if bad:
        return 1
    print(f"ok: {n} new tests carry provenance and an assertion")
    return 0


def cmd_list(argv):
    if not argv:
        print(__doc__.split("\n")[3], file=sys.stderr)
        return 2
    root, paths = argv[0], argv[1:]
    files = git(root, "ls-files", "--", *paths).stdout.split()
    if not files and paths:
        files = [os.path.relpath(os.path.join(d, f), root)
                 for p in paths for d, _, fs in os.walk(os.path.join(root, p)) for f in fs]
    print("\t".join(("file", "line", "test", "driver", "proves", "oracle", "kind", "asserts")))
    for path in sorted(files):
        if lang(path) is None:
            continue
        try:
            with open(os.path.join(root, path), encoding="utf-8") as f:
                src = f.read()
        except OSError:
            continue
        if not TEST_FILE.search(path) and not by_content(path, src):
            continue
        try:
            got = tests_in(path, src) or []
        except Skip:
            continue
        for t in got:
            f = t["fields"]
            row = [path, str(t["line"]), t["test"]] + [f.get(k, "").replace("\t", " ") for k in FIELDS] + [str(t["asserts"])]
            print("\t".join(row))
    return 0


def main(argv):
    if len(argv) < 2 or argv[1] not in ("check", "list", "stakes", "new"):
        print("\n".join(__doc__.split("\n")[2:6]), file=sys.stderr)
        return 2
    return {"check": cmd_check, "list": cmd_list, "stakes": cmd_stakes, "new": cmd_new}[argv[1]](argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))

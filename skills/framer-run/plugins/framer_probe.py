"""The runtime half of checked decisions (checked.py, testFramer-6ew.1).

checked.py rewrites each risk module in a copy of the SUT so every probed
decision calls in here. With no probe active each call hands back the value
it got, so the copy runs as the SUT does. FRAMER_PROBE=<target>:<mode>
turns one probe on:

  0 or 1     force a branch test or a boolean operand false or true
  none       skip the function's body and return None
  const      skip the body and return FRAMER_PROBE_CONST (a Python literal)
  zero       run the body, then return a zero of the same type

It's also a pytest plugin (-p framer_probe). With FRAMER_PROBE_REC=<file>
it records, per test, which way each decision went and which functions
ran, and writes them with each test's outcome and time. With
FRAMER_PROBE_OUT=<file> it writes only the outcomes. A child process that
imports the copy appends its own record to FRAMER_PROBE_REC.d/<pid>.json,
keyed by the test that started it (FRAMER_PROBE_TEST).
"""
import ast
import atexit
import json
import os
import time

T = -1          # the active target
FORCE = None    # True or False for a branch or an operand
MODE = None     # "none", "const" or "zero" for a function
V = None        # what f() makes a skipped body return
REC = None      # the current test's hits while recording
TEST = None
HITS = {}       # test -> set of hits. A hit is target * 2 + way (1 true or called, 0 false).


def _activate(spec):
    global T, FORCE, MODE, V
    T, FORCE, MODE, V = -1, None, None, None
    if not spec:
        return
    t, _, m = spec.partition(":")
    T = int(t)
    if m in ("0", "1"):
        FORCE = m == "1"
    else:
        MODE = m
        if m == "const":
            V = ast.literal_eval(os.environ.get("FRAMER_PROBE_CONST", "0.0"))


def b(i, v):
    """A branch test: if, elif, while or a ternary."""
    if REC is not None:
        try:
            REC.add(i * 2 + (1 if v else 0))
        except Exception:  # noqa: BLE001 - a value with no truth; Python raises on the test itself
            pass
    if i == T and FORCE is not None:
        return FORCE
    return v


c = b  # an operand of and or or records and forces the same way


def f(i):
    """At a function's top: True when this probe skips the body."""
    if REC is not None:
        REC.add(i * 2 + 1)
    return i == T and MODE in ("none", "const")


def z(i, v):
    """A function's return value, or its zero under the zero probe."""
    if i == T and MODE == "zero":
        return zero_like(v)
    return v


def zero_like(x):
    """A zero of x's type: 0.0, 0, False, '', an empty container, or an array or frame of zeros."""
    if x is None or isinstance(x, bool):
        return None if x is None else False
    if isinstance(x, (int, float, complex)):
        return type(x)(0)
    if isinstance(x, (str, bytes)):
        return type(x)()
    mod = type(x).__module__.split(".")[0]
    if mod == "numpy":
        try:
            import numpy
            return numpy.zeros_like(x) if getattr(x, "shape", ()) != () else type(x)(0)
        except Exception:  # noqa: BLE001
            pass
    if mod == "pandas":
        try:
            return x * 0
        except Exception:  # noqa: BLE001
            try:
                return x.iloc[0:0]
            except Exception:  # noqa: BLE001
                pass
    if isinstance(x, (list, tuple, dict, set, frozenset)):
        try:
            return type(x)()
        except TypeError:
            return type(x).__mro__[1]() if len(type(x).__mro__) > 1 else None
    try:
        return type(x)()
    except Exception:  # noqa: BLE001
        return None


_activate(os.environ.get("FRAMER_PROBE"))


# --- a child process started by a test ---

def _child_flush():
    d = os.environ.get("FRAMER_PROBE_REC")
    if not d or not HITS:
        return
    try:
        os.makedirs(d + ".d", exist_ok=True)
        with open(os.path.join(d + ".d", "%d.json" % os.getpid()), "w", encoding="utf-8") as fh:
            json.dump({t: sorted(h) for t, h in HITS.items()}, fh)
    except OSError:
        pass


if os.environ.get("FRAMER_PROBE_REC") and os.environ.get("FRAMER_PROBE_TEST"):
    TEST = os.environ["FRAMER_PROBE_TEST"]
    REC = HITS.setdefault(TEST, set())
    atexit.register(_child_flush)


# --- the pytest plugin ---

_OUT = {}
_KEY = {}   # pytest's node id -> the test's file as an absolute path, then ::name[param]


def _key(item):
    rest = item.nodeid.split("::", 1)[1] if "::" in item.nodeid else ""
    k = str(item.path) + ("::" + rest if rest else "")
    _KEY[item.nodeid] = k
    return k


def _start(nodeid):
    global REC, TEST
    TEST = nodeid
    os.environ["FRAMER_PROBE_TEST"] = nodeid
    if os.environ.get("FRAMER_PROBE_REC"):
        REC = HITS.setdefault(nodeid, set())


def _stop():
    global REC, TEST
    REC, TEST = None, None
    os.environ.pop("FRAMER_PROBE_TEST", None)


_SESSION = []


def pytest_runtest_protocol(item, nextitem):
    _SESSION[:] = [item.session]
    k = _key(item)
    _start(k)
    _OUT[k] = {"outcome": "pass", "how": "", "secs": 0.0, "_t": time.monotonic()}


def pytest_runtest_logfinish(nodeid, location):
    o = _OUT.get(_KEY.get(nodeid, nodeid))
    if o is not None and "_t" in o:
        o["secs"] = round(time.monotonic() - o.pop("_t"), 4)
    _stop()


RAISES = {"raises", "assertRaises", "assertRaisesRegex", "assertRaisesRegexp"}
_SPANS = {}   # test file -> [(first, last)] lines inside a raises check


def _raises_spans(path):
    """The line spans of each raises check in a test file: a with block's body, or a call's own lines."""
    if path in _SPANS:
        return _SPANS[path]
    spans = []
    try:
        with open(path, encoding="utf-8") as fh:
            tree = ast.parse(fh.read())
    except (OSError, SyntaxError, ValueError):
        tree = None

    def is_raises(node):
        fn = node.func if isinstance(node, ast.Call) else None
        name = fn.attr if isinstance(fn, ast.Attribute) else fn.id if isinstance(fn, ast.Name) else None
        return name in RAISES

    for node in ast.walk(tree) if tree else ():
        if isinstance(node, (ast.With, ast.AsyncWith)) and any(is_raises(it.context_expr) for it in node.items):
            if node.body:
                spans.append((node.body[0].lineno, max(getattr(s, "end_lineno", s.lineno) for s in node.body)))
        elif isinstance(node, ast.Call) and is_raises(node) and node.args[1:]:
            spans.append((node.lineno, getattr(node, "end_lineno", node.lineno)))
    _SPANS[path] = spans
    return spans


def _in_raises(item, tb):
    """Did the exception pass through a test file line inside a raises check?"""
    path = str(getattr(item, "path", "") or "")
    while tb is not None:
        if tb.tb_frame.f_code.co_filename == path:
            if any(lo <= tb.tb_lineno <= hi for lo, hi in _raises_spans(path)):
                return True
        tb = tb.tb_next
    return False


def _last_file(tb):
    while tb is not None and tb.tb_next is not None:
        tb = tb.tb_next
    return tb.tb_frame.f_code.co_filename if tb is not None else ""


def _sut_code(path, sut):
    """Is path the SUT's own code: under the copy and no test file (the SUT's tests run from the copy too)?"""
    if not sut or not path.startswith(sut.rstrip("/") + "/"):
        return False
    rel = path[len(sut.rstrip("/")) + 1:]
    base = os.path.basename(rel)
    parts = rel.split("/")[:-1]
    return not (base.startswith("test_") or base.endswith("_test.py") or base == "conftest.py"
                or any(p in ("tests", "test", "testing") for p in parts))


def _doctest_how(exc):
    """A doctest's failure: doctest when an example's output differs, crash:<type> for an exception it didn't expect.

    doctest reports an expected exception that didn't come, or came as
    another type, as differing output. So that's a check too.
    """
    name = type(exc).__name__
    if name == "MultipleDoctestFailures":
        hows = [_doctest_how(f) for f in getattr(exc, "failures", ())]
        return next((h for h in hows if h == "doctest"), hows[0] if hows else "crash:" + name)
    if name == "DocTestFailure":
        return "doctest"
    if name == "UnexpectedException":
        et = (getattr(exc, "exc_info", None) or (None,))[0]
        return "crash:" + getattr(et, "__name__", name)
    return None


def catch_how(item, excinfo):
    """How a test failed: assert, raises or doctest (a deliberate check), else timeout or crash:<type>.

    assert is an AssertionError from the test or a testing library (numpy and
    pandas testing asserts raise it, and so do pytest's rewritten asserts), or
    pytest's Failed, which pytest.fail and a pytest.raises that saw nothing
    raise. raises is another exception escaping a raises check: the check saw
    the wrong one. An AssertionError the SUT's own code raised is a crash, and
    so is pytest-timeout's Failed.
    """
    tb = excinfo.tb
    sut = os.environ.get("FRAMER_PROBE_SUT")
    dt = _doctest_how(excinfo.value)
    if dt:
        return dt
    if excinfo.errisinstance(AssertionError):
        if _sut_code(_last_file(tb), sut):
            return "crash:AssertionError"
        return "assert"
    if excinfo.typename == "Failed":
        return "timeout" if str(excinfo.value).startswith("Timeout") else "assert"
    if _in_raises(item, tb):
        return "raises:" + excinfo.typename
    return "crash:" + excinfo.typename


def pytest_runtest_makereport(item, call):
    # Read in logreport, where xfail has been applied. Remember the exception kind here.
    if call.excinfo is not None and call.when in ("setup", "call", "teardown"):
        o = _OUT.setdefault(_KEY.get(item.nodeid, item.nodeid), {"outcome": "pass", "how": "", "secs": 0.0})
        if not o["how"]:
            try:
                o["how"] = catch_how(item, call.excinfo)
            except Exception as e:  # noqa: BLE001 - a classifier bug must never lose the outcome
                o["how"] = "crash:" + call.excinfo.typename + " (unclassified: %s)" % type(e).__name__


def deliberate(how):
    """A catch that a test's own check made: an assert, a raises check, a doctest's output, or a strict xfail that passed."""
    return how in ("assert", "doctest", "xpass", "xpass-strict") or how.startswith("raises:")


def pytest_runtest_logreport(report):
    o = _OUT.setdefault(_KEY.get(report.nodeid, report.nodeid), {"outcome": "pass", "how": "", "secs": 0.0})
    xf = hasattr(report, "wasxfail")
    if report.skipped:
        if xf:
            o["outcome"] = "xfail"
        elif o["outcome"] == "pass":
            o["outcome"] = "skip"
    elif report.failed:
        o["outcome"] = "fail"
        if xf and not o["how"]:
            o["how"] = "xpass-strict"
    elif report.passed and xf and report.when == "call":
        o["outcome"] = "xpass"
        o["how"] = o["how"] or "xpass"
    # FRAMER_PROBE_STOP=deliberate ends the run at the first deliberate catch, as -x would at any.
    # Only checked.py's probe runs set it, and each test there passed or was xfail with no probe on.
    if (os.environ.get("FRAMER_PROBE_STOP") == "deliberate" and _SESSION and o["outcome"] in ("fail", "xpass")
            and deliberate(o["how"])):
        _SESSION[0].shouldstop = "framer_probe: a deliberate check failed"


def pytest_collectreport(report):
    if report.failed:
        _OUT[report.nodeid or "<collect>"] = {"outcome": "error", "how": "collect", "secs": 0.0}


def pytest_sessionfinish(session, exitstatus):
    out = os.environ.get("FRAMER_PROBE_OUT")
    rec = os.environ.get("FRAMER_PROBE_REC")
    for o in _OUT.values():
        o.pop("_t", None)
    doc = {"outcomes": _OUT, "exit": int(exitstatus)}
    if rec:
        doc["hits"] = {t: sorted(h) for t, h in HITS.items() if h}
    path = rec or out
    if path:
        with open(path + ".tmp", "w", encoding="utf-8") as fh:
            json.dump(doc, fh)
        os.replace(path + ".tmp", path)

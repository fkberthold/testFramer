#!/usr/bin/env bash
# Let mutmut 3 see mutants that the SUT's tests reach only through a
# subprocess, such as a CLI run by name or with `python -m`.
# usage: mutsub.sh [--always] <tree> <work>
#
# <work> is the mutation copy, such as <tree>/.framer/logs/mutation/work.
# mutmut 3.8.1 puts <work>/mutants on its own sys.path (setup_source_paths),
# never on PYTHONPATH, so a console script imports the original source. It
# also records which test reaches which function in its own memory
# (record_trampoline_hit), so a child's hits are lost, its functions read
# `no tests`, and their mutants never run. With only CLI tests it stops
# with "could not find any test case for any mutant" (testFramer-own.107).
#
# It runs `subcov.sh detect` first and exits 1 with `SUBPROCESS: none` when
# no test starts a process. --always skips that check, for wrap's run on
# the harness, whose tests detect doesn't read. Otherwise it writes a sitecustomize.py and a
# pytest plugin under <tree>/.framer/logs/mutation/mutsub/ and the env that
# loads them to <tree>/.framer/logs/mutation/mutsub.env. Load it with
# `set -a; . mutsub.env; set +a` before every mutmut command. It removes
# <work>/mutants/mutmut-stats.json, since mutmut reuses a test map it
# cached without the hook. It never writes under sut/ or into a venv.
#   sitecustomize, in each child: under a mutant, puts <work>/mutants (and
#   its src/ or source/) first on sys.path, and the parent's mutmut last when
#   the child's python lacks it. In mutmut's stats pass, writes each
#   trampoline hit to hits.txt. Then it runs the next sitecustomize on the
#   path, such as Nix's. Under `python -m pkg` it gives pkg/__main__.py's
#   functions their real module name in the trampoline and in hits.txt.
#   Python runs that file as module __main__, so mutmut's switch, keyed on
#   pkg.__main__, never fired and its stats read `no tests`
#   (testFramer-own.173).
#   framer_mutsub, in mutmut: hands hits.txt to mutmut before its own
#   teardown hook files the hits under the test. Under a mutant it puts the
#   hook first on every child's PYTHONPATH and passes the hook's variables
#   on. A harness's own sitecustomize put first, or an env that set
#   PYTHONPATH outright, as devbox's does, hid the hook (testFramer-own.175).
#   It covers children started through subprocess, not os.system.
set -euo pipefail

usage() {
  echo "usage: mutsub.sh [--always] <tree> <work>" >&2
  exit 2
}
always=0
[[ ${1:-} == --always ]] && { always=1; shift; }
[[ $# -eq 2 ]] || usage
tree=$1 work=$2
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if (( always )); then
  echo "SUBPROCESS: not checked, --always"
else
  bash "$here/subcov.sh" detect "$tree" || exit 1
fi

out=$tree/.framer/logs/mutation
if [[ -f $work/mutants/mutmut-stats.json ]]; then
  rm -f "$work/mutants/mutmut-stats.json"
  echo "STATS: removed $work/mutants/mutmut-stats.json"
fi
hook=$out/mutsub
mkdir -p "$hook"
: > "$hook/hits.txt"
# hits.txt is a hand-off the plugin empties after each test. child-hits.txt
# keeps every name it handed over, so a lane file can count child hits
# (testFramer-own.118).
: > "$hook/child-hits.txt"

cat > "$hook/sitecustomize.py" <<'EOF'
# Written by the rig's mutsub.sh (testFramer-own.107). Runs at the start of
# every python that has this directory on PYTHONPATH.
import os
import sys


def _framer_mutsub():
    mut = os.environ.get("MUTANT_UNDER_TEST", "")
    if not mut:
        return
    base = os.environ.get("FRAMER_MUTANTS", "")
    if base:
        # mutmut's own order: source/, then src/, then the copy's root.
        for sub in (".", "src", "source"):
            p = os.path.normpath(os.path.join(base, sub))
            if os.path.isdir(p):
                sys.path.insert(0, p)
    import importlib.util
    mm = os.environ.get("FRAMER_MUTSUB_MUTMUT", "")
    if mm and importlib.util.find_spec("mutmut") is None:
        sys.path.append(mm)
    hits = os.environ.get("FRAMER_MUTSUB_HITS", "")
    # sys.argv is ["-m"] while python looks for a -m module.
    run_m = sys.argv[:1] == ["-m"]
    if not run_m and (mut != "stats" or not hits):
        return
    try:
        import mutmut.mutation.trampoline as t
    except Exception:
        return
    if run_m:
        _framer_main_alias(t)
    if mut != "stats" or not hits:
        return
    seen = set()

    def record(name, caller=None):
        if name.startswith("__main__."):
            real = _framer_main_name()
            if real:
                name = real + name[len("__main__"):]
        if name in seen:
            return
        seen.add(name)
        with open(hits, "a") as f:
            f.write(name + "\n")

    t.record_trampoline_hit = record


def _framer_main_name():
    # python -m pkg runs pkg/__main__.py as module __main__, and its spec
    # keeps the real name, pkg.__main__.
    spec = getattr(sys.modules.get("__main__"), "__spec__", None)
    name = getattr(spec, "name", None)
    return name if name and name != "__main__" else None


def _framer_main_alias(t):
    # mutmut's trampoline fires a mutant only when the module in its id,
    # such as pkg.__main__, equals the function's __module__, which is
    # __main__ under python -m (testFramer-own.173). The decorated function
    # takes the real name, and the wrapper keeps __main__.
    wrap = getattr(t, "wrap_in_trampoline", None)
    if wrap is None or getattr(wrap, "_framer", False):
        return

    def wrap_in_trampoline(mutants_dict, *a, **kw):
        inner = wrap(mutants_dict, *a, **kw)

        def deco(f):
            real = _framer_main_name() if f.__module__ == "__main__" else None
            if not real:
                return inner(f)
            f.__module__ = real
            w = inner(f)
            try:
                w.__module__ = "__main__"
            except (AttributeError, TypeError):
                pass
            return w
        return deco

    wrap_in_trampoline._framer = True
    t.wrap_in_trampoline = wrap_in_trampoline


def _framer_next_sitecustomize():
    # This file shadows any sitecustomize later on the path, so run that one.
    import importlib
    here = os.path.dirname(os.path.abspath(__file__))
    mod = sys.modules.pop("sitecustomize", None)
    saved = list(sys.path)
    sys.path[:] = [p for p in sys.path if os.path.abspath(p or ".") != here]
    try:
        importlib.import_module("sitecustomize")
    except ImportError:
        pass
    finally:
        sys.path[:] = saved
        if mod is not None:
            sys.modules["sitecustomize"] = mod


try:
    _framer_mutsub()
finally:
    _framer_next_sitecustomize()
EOF

cat > "$hook/framer_mutsub.py" <<'EOF'
# Written by the rig's mutsub.sh (testFramer-own.107). A pytest plugin that
# PYTEST_PLUGINS loads. It acts only inside a mutmut run.
import os
import sys

try:
    from pytest import hookimpl
except ImportError:
    def hookimpl(**kw):
        return lambda f: f


_HOOK = os.path.dirname(os.path.abspath(__file__))
_CARRY = ("FRAMER_MUTANTS", "FRAMER_MUTSUB_HITS", "FRAMER_MUTSUB_MUTMUT")


def _mutant():
    m = os.environ.get("MUTANT_UNDER_TEST", "")
    if m:
        return m
    try:
        from mutmut.mutation.trampoline import get_mutant_under_test
        return get_mutant_under_test() or ""
    except Exception:
        return ""


def child_env(env):
    """The env a test's child gets under a mutant: the hook first on
    PYTHONPATH, and the hook's variables when the test's env dropped them.
    A harness sitecustomize put first, or an env that set PYTHONPATH
    outright as devbox's does, hid the hook (testFramer-own.175)."""
    mut = _mutant()
    if not mut:
        return env
    new = dict(os.environ if env is None else env)
    rest = [p for p in new.get("PYTHONPATH", "").split(os.pathsep) if p and os.path.abspath(p) != _HOOK]
    new["PYTHONPATH"] = os.pathsep.join([_HOOK] + rest)
    new.setdefault("MUTANT_UNDER_TEST", mut)
    for k in _CARRY:
        if k not in new and os.environ.get(k):
            new[k] = os.environ[k]
    return new


def _patch_popen():
    import subprocess
    init = subprocess.Popen.__init__
    if getattr(init, "_framer", False):
        return

    def __init__(self, *a, **kw):
        # env is Popen's 11th positional parameter, after args.
        if len(a) > 10:
            a = a[:10] + (child_env(a[10]),) + a[11:]
        else:
            kw["env"] = child_env(kw.get("env"))
        init(self, *a, **kw)

    __init__._framer = True
    subprocess.Popen.__init__ = __init__


def pytest_configure(config):
    if "mutmut" not in sys.modules:
        return
    import mutmut
    os.environ.setdefault("FRAMER_MUTSUB_MUTMUT", os.path.dirname(os.path.dirname(os.path.abspath(mutmut.__file__))))
    _patch_popen()


@hookimpl(tryfirst=True)
def pytest_runtest_teardown(item, nextitem):
    hits = os.environ.get("FRAMER_MUTSUB_HITS", "")
    if "mutmut" not in sys.modules or not hits or not os.path.isfile(hits):
        return
    from mutmut.state import state
    with open(hits, "r+") as f:
        names = [line.strip() for line in f if line.strip()]
        f.seek(0)
        f.truncate()
    state()._stats.update(names)
    if names:
        with open(os.path.join(os.path.dirname(hits), "child-hits.txt"), "a") as f:
            f.write("".join(n + "\n" for n in names))
EOF

cat > "$out/mutsub.env" <<EOF
PYTHONPATH=$hook\${PYTHONPATH:+:\$PYTHONPATH}
PYTEST_PLUGINS=framer_mutsub\${PYTEST_PLUGINS:+,\$PYTEST_PLUGINS}
FRAMER_MUTANTS=$work/mutants
FRAMER_MUTSUB_HITS=$hook/hits.txt
EOF
# At wrap the tool runs the harness from <work>/mutants, which has no sut/
# and only .py files. FRAMER_SUT names the copy root there, as harness/run
# names a tree's sut/, so a test finds the SUT's data files (.118). The
# HARNESS_ variables stand in for harness/run's, which mutmut never sets. On
# a host smoke a test that read HARNESS_RUN_ID failed the clean run.
if (( always )); then
  mkdir -p "$out/after-results"
  cat >> "$out/mutsub.env" <<EOF
FRAMER_SUT=$work
HARNESS_TREE=$work
HARNESS_DIR=$work/harness
HARNESS_RESULTS=$out/after-results
HARNESS_RUN_ID=mutation-after
EOF
fi
echo "HOOK: $hook"
echo "ENV: $out/mutsub.env"
echo "USE: set -a; . $out/mutsub.env; set +a, then the mutation command"

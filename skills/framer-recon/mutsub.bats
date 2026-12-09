#!/usr/bin/env bats
# mutsub.sh lets mutmut 3 see mutants that a SUT's tests reach only through a
# subprocess, such as a CLI run by name. mutmut puts mutants/ on its own
# sys.path, never on PYTHONPATH, so a child imports the original source. It
# also records "which test hits which function" in memory, so a child's hits
# are lost and its functions read `no tests` (testFramer-own.107).

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  MUTSUB="$REPO/skills/framer-recon/mutsub.sh"
  W="$BATS_TEST_TMPDIR/work"
  mkdir -p "$W/sut/tests" "$W/sut/pk" "$W/.framer/logs/mutation/work/mutants/pk"
  git -C "$W" init -q
  printf '[project]\nname = "pk"\n\n[project.scripts]\npk = "pk.__main__:main"\n' > "$W/sut/pyproject.toml"
  : > "$W/sut/pk/__init__.py"
  printf 'def test_add():\n    assert 1 + 1 == 2\n' > "$W/sut/tests/test_unit.py"
  git -C "$W" add -A
  WORK="$W/.framer/logs/mutation/work"
  # The original package sits on PYTHONPATH after the hook, the way an
  # editable install's .pth puts the source root after it.
  ORIG="$BATS_TEST_TMPDIR/orig"
  mkdir -p "$ORIG/pk"
  echo 'WHERE = "orig"' > "$ORIG/pk/__init__.py"
  echo 'WHERE = "mutants"' > "$WORK/mutants/pk/__init__.py"
}

add_cli_test() {
  printf 'import subprocess\n\ndef test_cli():\n    subprocess.run(["pk"])\n' > "$W/sut/tests/test_cli.py"
  git -C "$W" add -A
}

# child <env assignments...> -- <python code>: runs a fresh python the way a
# test's subprocess would, with mutsub.env loaded.
child() {
  local assigns=()
  while [[ $1 != -- ]]; do assigns+=("$1"); shift; done
  shift
  (
    set -a
    # shellcheck source=/dev/null
    . "$W/.framer/logs/mutation/mutsub.env"
    set +a
    export PYTHONPATH="$PYTHONPATH:$ORIG"
    cd "$BATS_TEST_TMPDIR"
    env "${assigns[@]}" python3 -c "$1"
  )
}

@test "no argument prints usage and exits 2" {
  run bash "$MUTSUB"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

@test "no test starts a process: prints none, exits 1, writes nothing" {
  run bash "$MUTSUB" "$W" "$WORK"
  [ "$status" -eq 1 ]
  [[ $output == *'SUBPROCESS: none'* ]]
  [ ! -e "$W/.framer/logs/mutation/mutsub.env" ]
  [ ! -e "$W/.framer/logs/mutation/mutsub" ]
}

@test "a subprocess test: reuses subcov detect and writes the hook and env" {
  add_cli_test
  run bash "$MUTSUB" "$W" "$WORK"
  [ "$status" -eq 0 ]
  [[ $output == *'SUBPROCESS: sut/tests/test_cli.py:4:'* ]]
  [[ $output == *"ENV: $W/.framer/logs/mutation/mutsub.env"* ]]
  H="$W/.framer/logs/mutation/mutsub"
  [ -f "$H/sitecustomize.py" ]
  [ -f "$H/framer_mutsub.py" ]
  E="$W/.framer/logs/mutation/mutsub.env"
  grep -qxF "PYTHONPATH=$H\${PYTHONPATH:+:\$PYTHONPATH}" "$E"
  grep -qxF "PYTEST_PLUGINS=framer_mutsub\${PYTEST_PLUGINS:+,\$PYTEST_PLUGINS}" "$E"
  grep -qxF "FRAMER_MUTANTS=$WORK/mutants" "$E"
  grep -qxF "FRAMER_MUTSUB_HITS=$H/hits.txt" "$E"
  # Nothing under sut/ changed.
  [ -z "$(git -C "$W" status --short --untracked-files=all sut/ | grep -v '^A ')" ]
}

@test "outside a mutmut run a child imports the original" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  run child -- 'import pk; print(pk.WHERE)'
  [ "$status" -eq 0 ]
  [ "$output" = orig ]
}

@test "under a mutant a child imports the mutants copy first" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  run child MUTANT_UNDER_TEST=pk.x_f__mutmut_1 -- 'import pk; print(pk.WHERE)'
  [ "$status" -eq 0 ]
  [ "$output" = mutants ]
}

@test "a src layout puts mutants/src first" {
  add_cli_test
  mkdir -p "$WORK/mutants/src/pk"
  echo 'WHERE = "mutants-src"' > "$WORK/mutants/src/pk/__init__.py"
  bash "$MUTSUB" "$W" "$WORK"
  run child MUTANT_UNDER_TEST=stats -- 'import pk; print(pk.WHERE)'
  [ "$status" -eq 0 ]
  [ "$output" = mutants-src ]
}

@test "the next sitecustomize on the path still runs" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  mkdir -p "$BATS_TEST_TMPDIR/other"
  echo 'import builtins; builtins.OTHER_RAN = True' > "$BATS_TEST_TMPDIR/other/sitecustomize.py"
  ORIG="$ORIG:$BATS_TEST_TMPDIR/other"
  run child MUTANT_UNDER_TEST=stats -- 'import builtins; print(getattr(builtins, "OTHER_RAN", False))'
  [ "$status" -eq 0 ]
  [ "$output" = True ]
}

# A stand-in for the two mutmut modules the hook touches.
fake_mutmut() {
  local m="$BATS_TEST_TMPDIR/fakemm/mutmut"
  mkdir -p "$m/mutation"
  : > "$m/__init__.py"
  : > "$m/mutation/__init__.py"
  # The two parts of mutmut 3.8.1's trampoline the hook depends on: stats
  # records "<orig __module__>.<name>", and a mutant fires only when the
  # module in its id equals the decorated function's __module__.
  cat > "$m/mutation/trampoline.py" <<'PY'
import os


def record_trampoline_hit(name, caller=None):
    raise SystemExit("in-memory record ran in the child")


def wrap_in_trampoline(d, is_classmethod=False):
    def deco(f):
        def t(*a, **k):
            m = os.environ.get("MUTANT_UNDER_TEST", "")
            orig = d["_mutmut_orig"]
            if m == "stats":
                record_trampoline_hit(orig.__module__ + "." + orig.__name__.partition("__mutmut_")[0])
                return orig(*a, **k)
            mod, _, name = m.rpartition(".")
            if mod != f.__module__ or name not in d:
                return orig(*a, **k)
            return d[name](*a, **k)
        t.__module__ = f.__module__
        return t
    return deco
PY
  printf 'class S:\n    _stats = set()\n_s = S()\ndef state():\n    return _s\n' > "$m/state.py"
  printf 'def hookimpl(**kw):\n    def mark(f):\n        f.marks = kw\n        return f\n    return mark\n' > "$m/../pytest.py"
  ORIG="$ORIG:$BATS_TEST_TMPDIR/fakemm"
}

@test "stats mode: a child writes its trampoline hits to the hits file" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  run child MUTANT_UNDER_TEST=stats -- 'import mutmut.mutation.trampoline as t
t.record_trampoline_hit("pk.x_main")
t.record_trampoline_hit("pk.x_main")
t.record_trampoline_hit("pk.x_top")'
  [ "$status" -eq 0 ]
  run cat "$W/.framer/logs/mutation/mutsub/hits.txt"
  [ "${lines[0]}" = pk.x_main ]
  [ "${lines[1]}" = pk.x_top ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "a mutant run records no hits" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  run child MUTANT_UNDER_TEST=pk.x_main__mutmut_1 -- 'import mutmut.mutation.trampoline as t
print(t.record_trampoline_hit.__module__)'
  [ "$output" = mutmut.mutation.trampoline ]
  [ ! -s "$W/.framer/logs/mutation/mutsub/hits.txt" ]
}

@test "the plugin hands a child's hits to mutmut before its teardown hook" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  printf 'pk.x_main\npk.x_top\n' > "$W/.framer/logs/mutation/mutsub/hits.txt"
  run child MUTANT_UNDER_TEST=stats -- 'import mutmut.state, framer_mutsub as p
p.pytest_runtest_teardown(None, None)
print(sorted(mutmut.state.state()._stats))
print(p.pytest_runtest_teardown.marks)'
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "['pk.x_main', 'pk.x_top']" ]
  [ "${lines[1]}" = "{'tryfirst': True}" ]
  [ ! -s "$W/.framer/logs/mutation/mutsub/hits.txt" ]
}

# testFramer-own.118. The plugin empties hits.txt after each test, so its
# 0 lines at the end said nothing. Run 7's lane file read it as "0 child
# hits" and its LINE said "blind". child-hits.txt keeps every name.
@test "the plugin keeps every child hit in child-hits.txt, and a new setup empties it" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  H="$W/.framer/logs/mutation/mutsub"
  printf 'pk.x_main\npk.x_top\n' > "$H/hits.txt"
  child MUTANT_UNDER_TEST=stats -- 'import framer_mutsub as p
p.pytest_runtest_teardown(None, None)'
  printf 'pk.x_main\n' > "$H/hits.txt"
  child MUTANT_UNDER_TEST=stats -- 'import framer_mutsub as p
p.pytest_runtest_teardown(None, None)'
  [ "$(cat "$H/child-hits.txt")" = $'pk.x_main\npk.x_top\npk.x_main' ]
  bash "$MUTSUB" "$W" "$WORK"
  [ ! -s "$H/child-hits.txt" ]
}

@test "the plugin does nothing outside mutmut" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  printf 'pk.x_main\n' > "$W/.framer/logs/mutation/mutsub/hits.txt"
  run child -- 'import framer_mutsub as p
p.pytest_configure(None)
p.pytest_runtest_teardown(None, None)
print("ok")'
  [ "$status" -eq 0 ]
  [ "$output" = ok ]
  [ -s "$W/.framer/logs/mutation/mutsub/hits.txt" ]
}

@test "a child without mutmut gets the parent's mutmut on its path" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  mkdir -p "$BATS_TEST_TMPDIR/mmsite/mutmut"
  : > "$BATS_TEST_TMPDIR/mmsite/mutmut/__init__.py"
  run child MUTANT_UNDER_TEST=pk.x_f__mutmut_1 FRAMER_MUTSUB_MUTMUT="$BATS_TEST_TMPDIR/mmsite" -- 'import mutmut; print(mutmut.__file__)'
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/mmsite/mutmut/__init__.py" ]
}

@test "--always writes the hook with no subprocess test, for the harness at wrap" {
  run bash "$MUTSUB" --always "$W" "$WORK"
  [ "$status" -eq 0 ]
  [[ $output == *'SUBPROCESS: not checked, --always'* ]]
  [ -f "$W/.framer/logs/mutation/mutsub.env" ]
  run child MUTANT_UNDER_TEST=pk.x_f__mutmut_1 -- 'import pk; print(pk.WHERE)'
  [ "$output" = mutants ]
}

# testFramer-own.118. mutmut runs the harness from <work>/mutants, which holds
# only .py files and no sut/. A test that found a template through
# parents[2]/sut failed the clean run there. --always names the copy root
# as FRAMER_SUT, the variable harness/run sets in a tree.
@test "--always sets FRAMER_SUT to the copy root, and the suite run doesn't" {
  bash "$MUTSUB" --always "$W" "$WORK"
  grep -qxF "FRAMER_SUT=$WORK" "$W/.framer/logs/mutation/mutsub.env"
  # Tests read harness/run's variables too, and mutmut doesn't go through it.
  grep -qxF "HARNESS_RUN_ID=mutation-after" "$W/.framer/logs/mutation/mutsub.env"
  grep -qxF "HARNESS_RESULTS=$W/.framer/logs/mutation/after-results" "$W/.framer/logs/mutation/mutsub.env"
  grep -qxF "HARNESS_TREE=$WORK" "$W/.framer/logs/mutation/mutsub.env"
  grep -qxF "HARNESS_DIR=$WORK/harness" "$W/.framer/logs/mutation/mutsub.env"
  [ -d "$W/.framer/logs/mutation/after-results" ]
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  ! grep -q '^FRAMER_SUT=' "$W/.framer/logs/mutation/mutsub.env"
}

@test "a stats file mutmut cached without the hook is removed" {
  add_cli_test
  echo '{}' > "$WORK/mutants/mutmut-stats.json"
  run bash "$MUTSUB" "$W" "$WORK"
  [ "$status" -eq 0 ]
  [ ! -e "$WORK/mutants/mutmut-stats.json" ]
  [[ $output == *"STATS: removed $WORK/mutants/mutmut-stats.json"* ]]
}

@test "the mutation agent loads mutsub before mutmut in both phases" {
  A="$REPO/agents/framer-recon-mutation.md"
  grep -q 'framer-recon/mutsub.sh" "$ROOT"' "$A"
  grep -q 'mutsub.sh --always' "$A"
  # Step 7's detached call loads the env before suite-lock starts mutmut.
  grep -q '\. "$L/mutsub.env"; set +a; }; } && setsid nohup' "$A"
  grep -q 'blind to subprocess tests' "$A"
}

# A mutated pk/__main__.py in the mutants copy, laid out as mutmut 3.8.1
# writes one, with a main() whose mutant 1 prints "mutant".
mutated_main() {
  cat > "$WORK/mutants/pk/__main__.py" <<'PY'
from mutmut.mutation.trampoline import wrap_in_trampoline as _mutmut_mutated
mutants_x_main__mutmut = {}


@_mutmut_mutated(mutants_x_main__mutmut)
def main():
    pass


def x_main__mutmut_orig():
    print("orig")


def x_main__mutmut_1():
    print("mutant")


mutants_x_main__mutmut["_mutmut_orig"] = x_main__mutmut_orig
mutants_x_main__mutmut["x_main__mutmut_1"] = x_main__mutmut_1

if __name__ == "__main__":
    main()
PY
}

# childpy <env assignments...> -- <python args...>: child with python3's own
# arguments, such as -m pk.
childpy() {
  local assigns=()
  while [[ $1 != -- ]]; do assigns+=("$1"); shift; done
  shift
  (
    set -a
    # shellcheck source=/dev/null
    . "$W/.framer/logs/mutation/mutsub.env"
    set +a
    export PYTHONPATH="$PYTHONPATH:$ORIG"
    cd "$BATS_TEST_TMPDIR"
    env "${assigns[@]}" python3 "$@"
  )
}

# testFramer-own.173. python -m pk runs pk/__main__.py as module __main__,
# so the trampoline compared __main__ to pk.__main__ and never fired. Run
# 9's kill matrix saw 0 kills from its 3 `python -m` tests until it mapped
# the name.
@test "python -m pk under a mutant of pk.__main__ runs the mutant" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  mutated_main
  run childpy MUTANT_UNDER_TEST=pk.__main__.x_main__mutmut_1 -- -m pk
  [ "$status" -eq 0 ]
  [ "$output" = mutant ]
  run childpy MUTANT_UNDER_TEST=pk.other.x_main__mutmut_1 -- -m pk
  [ "$output" = orig ]
}

@test "python -m pk in the stats pass records pk.__main__, not __main__" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  mutated_main
  run childpy MUTANT_UNDER_TEST=stats -- -m pk
  [ "$status" -eq 0 ]
  [ "$output" = orig ]
  [ "$(cat "$W/.framer/logs/mutation/mutsub/hits.txt")" = pk.__main__.x_main ]
}

@test "the console script path, an import of pk.__main__, runs the mutant" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  mutated_main
  run childpy MUTANT_UNDER_TEST=pk.__main__.x_main__mutmut_1 -- -c 'from pk.__main__ import main; main()'
  [ "$status" -eq 0 ]
  [ "$output" = mutant ]
}

# inproc <env assignments...> -- <python code>: code run in a process that
# stands in for mutmut's, with the fake mutmut imported and the plugin set
# up. Its subprocess calls build their own env.
inproc() {
  local assigns=()
  while [[ $1 != -- ]]; do assigns+=("$1"); shift; done
  shift
  childpy "${assigns[@]}" -- -c 'import mutmut, framer_mutsub as p
p.pytest_configure(None)
import os, subprocess, sys
'"$1"
}

# testFramer-own.175. Run 9's invoke helper put its own sitecustomize
# (nonet/, which blocks HTTP) first on the child's PYTHONPATH, which hid the
# hook's. devbox's env sets PYTHONPATH outright. Either way the child
# imported the original and every mutant it reached read as a survivor.
@test "a harness sitecustomize first on a child's PYTHONPATH doesn't hide the hook" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  mutated_main
  mkdir -p "$BATS_TEST_TMPDIR/nonet"
  echo 'import builtins; builtins.NONET = True' > "$BATS_TEST_TMPDIR/nonet/sitecustomize.py"
  run inproc MUTANT_UNDER_TEST=pk.__main__.x_main__mutmut_1 NONET="$BATS_TEST_TMPDIR/nonet" -- 'env = dict(os.environ)
env["PYTHONPATH"] = os.environ["NONET"] + ":" + env["PYTHONPATH"]
r = subprocess.run([sys.executable, "-m", "pk"], env=env, capture_output=True, text=True)
print(r.stdout.strip() or r.stderr)
r = subprocess.run([sys.executable, "-c", "import builtins; print(builtins.NONET)"], env=env, capture_output=True, text=True)
print(r.stdout.strip() or r.stderr)'
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = mutant ]
  [ "${lines[1]}" = True ]
}

@test "a child env whose PYTHONPATH was replaced still gets the hook" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  mutated_main
  run inproc MUTANT_UNDER_TEST=pk.__main__.x_main__mutmut_1 -- 'env = {"PATH": os.environ["PATH"], "PYTHONPATH": os.environ["PYTHONPATH"].split(":")[-1]}
r = subprocess.run([sys.executable, "-m", "pk"], env=env, capture_output=True, text=True)
print(r.stdout.strip() or r.stderr)'
  [ "$status" -eq 0 ]
  [ "$output" = mutant ]
}

@test "outside a mutant the plugin leaves a child's env alone" {
  add_cli_test
  bash "$MUTSUB" "$W" "$WORK"
  fake_mutmut
  run inproc MUTANT_UNDER_TEST= -- 'r = subprocess.run([sys.executable, "-c", "import os; print(os.environ.get(\"PYTHONPATH\"))"], env={"PATH": os.environ["PATH"], "PYTHONPATH": "/x"}, capture_output=True, text=True)
print(r.stdout.strip())'
  [ "$status" -eq 0 ]
  [ "$output" = /x ]
}

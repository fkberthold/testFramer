#!/usr/bin/env bats
# importcov.sh gives a Python SUT with no tests a real coverage baseline:
# the lines its modules run on import (testFramer-qkr). A fake python stands
# in for coverage, so these check which modules it imports and what it
# writes. The VM proof ran real coverage on bond_pricing.

setup() {
  S="$BATS_TEST_DIRNAME/importcov.sh"
  R="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$R/sut/pkg/sub" "$R/sut/pkg/tests" "$R/sut/docs" "$R/bin"
  printf 'from . import core\n' > "$R/sut/pkg/__init__.py"
  printf 'RATE = 2\n\n\ndef price(x):\n    return x * RATE\n' > "$R/sut/pkg/core.py"
  : > "$R/sut/pkg/sub/__init__.py"
  printf 'import not_installed_anywhere\n' > "$R/sut/pkg/sub/extra.py"
  printf 'raise SystemExit("cli ran")\n' > "$R/sut/pkg/__main__.py"
  printf 'def test_x():\n    pass\n' > "$R/sut/pkg/tests/test_core.py"
  : > "$R/sut/docs/__init__.py"
  printf 'from setuptools import setup\nsetup()\n' > "$R/sut/setup.py"
  # The fake python: `-m coverage run` runs importall.py with python3 and
  # notes its options, `-m coverage json` writes a fixed report.
  cat > "$R/bin/fakepy" <<'EOF'
#!/usr/bin/env bash
[[ $1 == -m && $2 == coverage ]] || exit 9
echo "$PWD | ${*:3}" >> "$FAKE_LOG"
if [[ $3 == run ]]; then
  shift 3
  while [[ $1 == -* ]]; do shift; done
  python3 "$@" || exit
  : > "$COVERAGE_FILE"
elif [[ $3 == json ]]; then
  cat > "${@: -1}" <<'J'
{"files": {"pkg/core.py": {"summary": {"covered_lines": 3, "num_statements": 4, "covered_branches": 0, "num_branches": 0}, "missing_lines": [5]},
  "pkg/__init__.py": {"summary": {"covered_lines": 1, "num_statements": 1}, "missing_lines": []}},
 "totals": {"covered_lines": 4, "num_statements": 5, "covered_branches": 1, "num_branches": 4}}
J
fi
EOF
  chmod +x "$R/bin/fakepy"
  export FAKE_LOG="$BATS_TEST_TMPDIR/fake.log"
}

@test "imports each package module from sut/, less tests, docs, setup.py and __main__" {
  run bash "$S" "$R" -- "$R/bin/fakepy"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "IMPORTCOV: 4 of 5 lines (80.0%), 1 of 4 branches (25.0%), 3 modules imported, 1 failed, from pkg" ]]
  [[ $output == *"FAILED-IMPORT: pkg.sub.extra: ModuleNotFoundError"* ]]
  L="$R/.framer/logs/coverage"
  grep -qx 'IMPORTED: pkg.core' "$L/import.log"
  grep -qx 'IMPORTED: pkg.sub' "$L/import.log"
  ! grep -q 'pkg.tests\|__main__\|docs\|setup' "$L/import.log"
  # coverage runs from sut/ with branches on and the package as its source.
  grep -q "^$R/sut | run --branch --source=pkg " "$FAKE_LOG"
  [ "$(cut -f1-4 "$R/.framer/gain/before.tsv")" = $'sut/pkg/__init__.py\t1\t1\t\nsut/pkg/core.py\t3\t4\t5' ]
  [ -f "$L/coverage.json" ]
}

@test "a src layout imports from sut/src" {
  mkdir -p "$R/sut/src"
  mv "$R/sut/pkg" "$R/sut/src/pkg"
  run bash "$S" "$R" -- "$R/bin/fakepy"
  echo "$output"
  [ "$status" -eq 0 ]
  grep -q " run --branch --source=src/pkg .*importall.py src pkg pkg.core" "$FAKE_LOG"
}

@test "--pkg names the package, and top-level modules stand in when there is none" {
  run bash "$S" "$R" --pkg pkg/sub -- "$R/bin/fakepy"
  [ "$status" -eq 0 ]
  grep -q -- "--source=pkg/sub .*importall.py . pkg.sub pkg.sub.extra$" "$FAKE_LOG"
  rm "$R/sut/pkg/__init__.py" "$R/sut/docs/__init__.py"
  printf 'X = 1\n' > "$R/sut/tally.py"
  : > "$FAKE_LOG"
  run bash "$S" "$R" -- "$R/bin/fakepy"
  echo "$output"
  [ "$status" -eq 0 ]
  grep -q -- "--include=tally.py .*importall.py . tally$" "$FAKE_LOG"
}

@test "no Python under sut/, or a failed run, exits 1 with no before.tsv" {
  mkdir -p "$BATS_TEST_TMPDIR/js/sut"
  printf 'x = 1\n' > "$BATS_TEST_TMPDIR/js/sut/index.js"
  run bash "$S" "$BATS_TEST_TMPDIR/js" -- "$R/bin/fakepy"
  [ "$status" -eq 1 ]
  [[ $output == *"no Python package or module"* ]]
  run bash "$S" "$R" -- false
  [ "$status" -eq 1 ]
  [[ $output == *"the import run failed"* ]]
  [ ! -f "$R/.framer/gain/before.tsv" ]
}

@test "no module imported is a broken environment, never a baseline" {
  printf 'import not_installed_anywhere\n' > "$R/sut/pkg/__init__.py"
  run bash "$S" "$R" -- "$R/bin/fakepy"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"no module imported, so no baseline"* ]]
  [[ $output == *"FAILED-IMPORT: pkg: ModuleNotFoundError"* ]]
  [ ! -f "$R/.framer/gain/before.tsv" ]
}

@test "usage" {
  run bash "$S" "$R"
  [ "$status" -eq 2 ]
  run bash "$S" "$R" --pkg
  [ "$status" -eq 2 ]
}

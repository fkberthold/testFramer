#!/usr/bin/env bats
# subcov.sh finds SUT tests that start the SUT as its own process, and makes
# coverage follow those processes with rig-side config alone. In rehearsal 1
# the e2e test ran the CLI by name, pytest-cov measured only the test
# process, and __main__.py read 0% (testFramer-own.104).

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SUBCOV="$REPO/skills/framer-recon/subcov.sh"
  W="$BATS_TEST_TMPDIR/work"
  mkdir -p "$W/sut/tests" "$W/sut/pk" "$W/.framer"
  git -C "$W" init -q
  printf '[project]\nname = "pk"\n\n[project.scripts]\npk = "pk.__main__:main"\n' > "$W/sut/pyproject.toml"
  : > "$W/sut/pk/__init__.py"
  printf 'def test_add():\n    assert 1 + 1 == 2\n' > "$W/sut/tests/test_unit.py"
  git -C "$W" add -A
  git -C "$W" -c user.name=t -c user.email=t@t commit -qm sut
  # A stand-in for the run's python. It answers subcov.sh's one query with
  # the coverage version, site-packages and pytest-cov version it's given.
  FAKE="$BATS_TEST_TMPDIR/fakepy"
  cat > "$FAKE" <<'EOF'
#!/usr/bin/env bash
[[ -n ${FAKE_FAIL:-} ]] && { echo "ModuleNotFoundError: No module named 'coverage'" >&2; exit 1; }
printf '%s\n%s\n%s\n' "$FAKE_COV" "$FAKE_SITE" "${FAKE_PYCOV:-none}"
EOF
  chmod +x "$FAKE"
  export FAKE_SITE="$BATS_TEST_TMPDIR/site"
  mkdir -p "$FAKE_SITE"
}

add_test() {
  printf '%s\n' "$2" > "$W/sut/tests/$1"
  git -C "$W" add -A
}

@test "no argument prints usage and exits 2" {
  run bash "$SUBCOV"
  [ "$status" -eq 2 ]
  [[ $output == usage:* ]]
}

@test "detect: tests that call code in process find nothing" {
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 1 ]
  [ "$output" = "SUBPROCESS: none" ]
}

@test "detect: a subprocess call is found with its file and line" {
  add_test test_cli.py $'import subprocess\n\ndef test_cli():\n    subprocess.run(["x"])'
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 0 ]
  [[ $output == *'SUBPROCESS: sut/tests/test_cli.py:4:'*'subprocess.run'* ]]
  [[ ${lines[-1]} == 'SUBPROCESS: 1 lines in 1 files' ]]
}

@test "detect: a lone test file still gets its name on each line" {
  git -C "$W" rm -q --cached sut/tests/test_unit.py
  rm "$W/sut/tests/test_unit.py"
  add_test test_cli.py $'import subprocess\n\ndef test_cli():\n    subprocess.run(["x"])'
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 0 ]
  [[ $output == *'SUBPROCESS: sut/tests/test_cli.py:4:'* ]]
  [[ ${lines[-1]} == 'SUBPROCESS: 1 lines in 1 files' ]]
}

@test "detect: os.system and sys.executable -m are found" {
  add_test test_a.py $'import os\nos.system("pk a")'
  add_test test_b.py $'import sys\ncmd = [sys.executable, "-m", "pk"]'
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 0 ]
  [[ $output == *'test_a.py:2:'*'os.system'* ]]
  [[ $output == *'test_b.py:2:'*'sys.executable'* ]]
}

@test "detect: the console script run by name is found" {
  add_test conftest.py $'import pexpect_like\nPROG = ["pk", "--help"]'
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 0 ]
  [[ $output == *'conftest.py:2:'*'"pk"'* ]]
}

@test "detect: Go's exec.Command and Node's child_process are found" {
  printf 'package main\nfunc TestX(t *testing.T) { exec.Command("go", "build") }\n' > "$W/sut/main_test.go"
  printf 'const cp = require("child_process")\n' > "$W/sut/tests/cli.test.js"
  git -C "$W" add -A
  run bash "$SUBCOV" detect "$W"
  [ "$status" -eq 0 ]
  [[ $output == *'main_test.go:2:'* ]]
  [[ $output == *'cli.test.js:1:'* ]]
}

@test "config: coverage 7.10 or later gets patch = subprocess in a rig file" {
  FAKE_COV=7.18.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 0 ]
  cfg="$W/.framer/logs/coverage/subprocess.cfg"
  [[ $output == *"COVERAGE: 7.18.0"* ]]
  [[ $output == *"METHOD: patch"* ]]
  [[ $output == *"CONFIG: $cfg"* ]]
  [[ $output == *"--cov-config=$cfg"* ]]
  grep -qx 'patch = subprocess' "$cfg"
  [ -z "$(ls -A "$FAKE_SITE")" ]
  [ -z "$(git -C "$W" status --porcelain -- sut)" ]
}

@test "config: 7.10.0 counts, 7.9.2 doesn't" {
  FAKE_COV=7.10.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [[ $output == *"METHOD: patch"* ]]
  FAKE_COV=7.9.2 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [[ $output == *"METHOD: startup-hook"* ]]
}

@test "config: the SUT's .coveragerc settings carry into the rig file" {
  printf '[run]\nsource = pk\nbranch = true\n' > "$W/sut/.coveragerc"
  FAKE_COV=7.18.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 0 ]
  cfg="$W/.framer/logs/coverage/subprocess.cfg"
  [ "$(sed -n 1,2p "$cfg")" = $'[run]\npatch = subprocess' ]
  grep -qx 'source = pk' "$cfg"
  grep -qx 'branch = true' "$cfg"
  [ "$(cat "$W/sut/.coveragerc")" = $'[run]\nsource = pk\nbranch = true' ]
}

@test "config: setup.cfg's coverage:run section gets the patch line" {
  printf '[metadata]\nname = pk\n\n[coverage:run]\nsource = pk\n' > "$W/sut/setup.cfg"
  FAKE_COV=7.18.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  cfg="$W/.framer/logs/coverage/subprocess.cfg"
  [ "$(grep -A1 '^\[coverage:run\]' "$cfg")" = $'[coverage:run]\npatch = subprocess' ]
}

@test "config: pyproject's tool.coverage settings go to a TOML rig file" {
  printf '\n[tool.coverage.run]\nsource = ["pk"]\n' >> "$W/sut/pyproject.toml"
  FAKE_COV=7.18.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 0 ]
  cfg="$W/.framer/logs/coverage/subprocess.toml"
  [[ $output == *"CONFIG: $cfg"* ]]
  [ "$(grep -A1 '^\[tool\.coverage\.run\]' "$cfg")" = $'[tool.coverage.run]\npatch = ["subprocess"]' ]
  grep -qx 'source = \["pk"\]' "$cfg"
}

@test "config: a pyproject with no tool.coverage gets an INI rig file" {
  FAKE_COV=7.18.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [[ $output == *"subprocess.cfg"* ]]
  [ "$(cat "$W/.framer/logs/coverage/subprocess.cfg")" = $'[run]\npatch = subprocess' ]
}

@test "config: before 7.10, a startup hook and COVERAGE_PROCESS_START in test.env" {
  FAKE_COV=7.9.2 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 0 ]
  cfg="$W/.framer/logs/coverage/subprocess.cfg"
  [[ $output == *"METHOD: startup-hook"* ]]
  [ "$(cat "$FAKE_SITE/framer-subcov.pth")" = 'import coverage; coverage.process_startup()' ]
  grep -qx 'parallel = true' "$cfg"
  ! grep -q '^patch' "$cfg"
  grep -qxF "export COVERAGE_PROCESS_START=$cfg" "$W/.framer/test.env"
  [[ $output == *"coverage combine --rcfile=$cfg"* ]]
  # Twice adds the line once.
  FAKE_COV=7.9.2 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$(grep -c COVERAGE_PROCESS_START "$W/.framer/test.env")" -eq 1 ]
}

@test "config: pytest-cov before 7 follows subprocesses itself, so nothing is written" {
  FAKE_COV=7.6.1 FAKE_PYCOV=6.3.0 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 0 ]
  [[ $output == *"METHOD: pytest-cov"* ]]
  [ ! -e "$W/.framer/test.env" ]
  [ -z "$(ls -A "$FAKE_SITE")" ]
}

@test "config: no coverage in the run's python exits 1 and says so" {
  FAKE_FAIL=1 run bash "$SUBCOV" config "$W" -- "$FAKE"
  [ "$status" -eq 1 ]
  [[ $output == *"METHOD: none"* ]]
}

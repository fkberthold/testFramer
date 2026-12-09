#!/usr/bin/env bats
# doctests.sh names a Python SUT's doctests as its suite when it has no test
# files (testFramer-qkr). A SUT with tests keeps its own command, and a
# non-Python SUT gets nothing.

setup() {
  S="$BATS_TEST_DIRNAME/doctests.sh"
  R="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$R/sut/bp/sub" "$R/sut/docs" "$R/.framer/logs"
  printf '[project]\nname = "bp"\n' > "$R/sut/pyproject.toml"
  : > "$R/sut/bp/__init__.py"
  printf 'def price(x):\n    """\n    >>> price(2)\n    4\n    >>> price(0)\n    0\n    """\n    return 2 * x\n' > "$R/sut/bp/core.py"
  printf 'def none():\n    return 1\n' > "$R/sut/bp/plain.py"
  : > "$R/sut/bp/sub/__init__.py"
  printf '"""\n>>> 1 + 1\n2\n"""\n' > "$R/sut/bp/sub/extra.py"
  : > "$R/sut/docs/__init__.py"
  printf '>>> skipped\n' > "$R/sut/docs/conf.py"
  : > "$R/.framer/logs/test-files.txt"
}

@test "a Python package with doctests and no test files gets a doctest command" {
  run bash "$S" "$R"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "DOCTESTS: 3 examples in 2 modules of bp, no test files, and nothing in the project runs them" ]
  [ "${lines[1]}" = "Command: uv run --no-sync --with pytest pytest -q --doctest-modules bp (doctests.sh, the package's doctests)" ]
}

@test "a src layout and two packages, one without examples" {
  mkdir -p "$R/sut/src" "$R/sut/src/other"
  mv "$R/sut/bp" "$R/sut/src/bp"
  : > "$R/sut/src/other/__init__.py"
  run bash "$S" "$R"
  [ "$status" -eq 0 ]
  [[ ${lines[1]} == "Command: uv run --no-sync --with pytest pytest -q --doctest-modules src/bp ("* ]]
}

@test "a SUT with test files keeps its own command" {
  printf 'sut/tests/test_core.py\n' > "$R/.framer/logs/test-files.txt"
  run bash "$S" "$R"
  [ "$status" -eq 1 ]
  [ "$output" = "DOCTESTS: none, the SUT has 1 test files, so its own command stands" ]
}

@test "a non-Python SUT, and a package with no examples, get none" {
  mkdir -p "$BATS_TEST_TMPDIR/js/sut/lib" "$BATS_TEST_TMPDIR/js/.framer/logs"
  printf '{"name": "x"}\n' > "$BATS_TEST_TMPDIR/js/sut/package.json"
  printf '// >>> not python\n' > "$BATS_TEST_TMPDIR/js/sut/lib/index.js"
  : > "$BATS_TEST_TMPDIR/js/.framer/logs/test-files.txt"
  run bash "$S" "$BATS_TEST_TMPDIR/js"
  [ "$status" -eq 1 ]
  [[ $output == "DOCTESTS: none, not a Python SUT"* ]]
  printf 'def price(x):\n    return 2 * x\n' > "$R/sut/bp/core.py"
  printf 'X = 1\n' > "$R/sut/bp/sub/extra.py"
  run bash "$S" "$R"
  [ "$status" -eq 1 ]
  [ "$output" = "DOCTESTS: none, no >>> examples in the package modules" ]
}

@test "a CI file that runs doctests is named, and poetry gets poetry run" {
  mkdir -p "$R/sut/.github/workflows"
  printf 'run: pytest --doctest-modules bp\n' > "$R/sut/.github/workflows/ci.yml"
  printf '\n[tool.poetry]\nname = "bp"\n' >> "$R/sut/pyproject.toml"
  run bash "$S" "$R"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == *", no test files, run by .github/workflows/ci.yml" ]]
  [[ ${lines[1]} == "Command: poetry run pytest -q --doctest-modules bp ("* ]]
}

@test "usage, and no test file list yet" {
  run bash "$S"
  [ "$status" -eq 2 ]
  rm "$R/.framer/logs/test-files.txt"
  run bash "$S" "$R"
  [ "$status" -eq 2 ]
  [[ $output == *"Run step 1 first"* ]]
}

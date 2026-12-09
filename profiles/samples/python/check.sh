#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/python.md and print one result
# line for each, to refresh the profile's command records. The sample is a
# uv project. The pip, poetry and version checks run on copies of it in a
# temp directory that is removed on exit. Takes about three minutes warm.
# usage: profiles/samples/python/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
unexpected=0

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter is skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | grep -v -e '^Info:' -e '^[[:space:]]*$' \
    -e '^Error: error running script' -e '^Virtual environment directory' |
    grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, as the profile says to.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && devbox run -- "cd sut && $cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# copy_sample <name>: print the path of a fresh copy with no venv or output.
copy_sample() {
  local dest=$scratch/$1
  mkdir -p "$dest"
  cp "$here/devbox.json" "$here/devbox.lock" "$dest/"
  tar -C "$here" -cf - --exclude=.venv --exclude=__pycache__ --exclude=.pytest_cache \
    --exclude=.hypothesis --exclude=mutants --exclude=.coverage --exclude=coverage.json \
    --exclude=results.xml sut | tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

# Drop the dev group, so the copy has no test tools of its own.
strip_dev_group() {
  sed -i '/^\[dependency-groups\]/,/^\]/d' "$1/sut/pyproject.toml"
  rm -f "$1/sut/uv.lock"
}

set_requires_python() {
  sed -i "s/^requires-python = .*/requires-python = \"$2\"/" "$1/sut/pyproject.toml"
  rm -f "$1/sut/uv.lock"
}

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'python --version && uv --version'
at_root "$here" 0 'devbox run --pure -- "cd sut && command -v pip || echo no pip on PATH"'

echo "== uv project: the sample"
rm -rf "$here/.venv" "$here/sut/mutants" "$here/sut/.coverage"
in_sut "$here" 0 'uv sync --locked' 'Installed|Audited|Checked'
in_sut "$here" 0 'uv run pytest -q' 'passed|failed'
for layer in unit component api e2e; do
  in_sut "$here" 0 "uv run pytest -q tests/$layer" 'passed|failed'
done
in_sut "$here" 0 'uv run pytest -q --junitxml=results.xml' 'passed|failed'
in_sut "$here" 0 'uv run pytest -q --cov --cov-report=term-missing' 'TOTAL'
in_sut "$here" 0 'uv run pytest -q --cov --cov-report=term tests/e2e' 'cli.py'
in_sut "$here" 0 'uv run coverage run -m pytest -q' 'passed|failed'
in_sut "$here" 0 'uv run coverage report' 'TOTAL'
in_sut "$here" 0 'uv run coverage report --format=total'
in_sut "$here" 0 'uv run coverage json -o coverage.json'
in_sut "$here" 0 'uv run pytest -q tests/unit/test_properties.py --hypothesis-show-statistics' 'passing'
in_sut "$here" 0 'uv run pytest -q tests/unit/test_properties.py --hypothesis-seed=0' 'passed|failed'
in_sut "$here" 0 'uv run --with "hypothesis[cli]" --with black hypothesis write tally.core.split' 'def test_'
# The ghostwriter's draft is expected to fail on the sample until its
# strategies are narrowed.
in_sut "$here" 1 'd=$(mktemp -d); uv run --with "hypothesis[cli]" --with black hypothesis write tally.core.split > "$d/test_ghost.py"; rc=0; uv run pytest -q -p no:cacheprovider --import-mode=importlib "$d/test_ghost.py" || rc=$?; rm -rf "$d"; exit $rc' 'ValueError'
in_sut "$here" 0 'uv run mutmut run' '[0-9]+/[0-9]+ '
in_sut "$here" 0 'uv run mutmut results | sed "s/.*: //" | sort | uniq -c | tr -s " \n" " "'
in_sut "$here" 0 'uv run mutmut show tally.core.x_split__mutmut_3' '^\+ '

echo "== tools without editing the SUT: a copy with no dev group"
b=$(copy_sample bare)
strip_dev_group "$b"
in_sut "$b" 1 'uv sync -q && uv run python -c "import pytest"' 'Error'
# The md5 comparison proves --with leaves pyproject.toml and uv.lock alone.
in_sut "$b" 0 'before=$(md5sum pyproject.toml uv.lock); uv run --with pytest --with pytest-cov --with hypothesis pytest -q --cov=tally tests/unit; test "$before" = "$(md5sum pyproject.toml uv.lock)"' 'TOTAL|passed'
in_sut "$b" 0 'uv add -q --dev pytest pytest-cov hypothesis && uv run pytest -q tests/unit' 'passed|failed'

echo "== pip project: a copy installed from a requirements file"
p=$(copy_sample pip)
in_sut "$p" 0 'uv export -q --only-group dev --no-hashes --no-emit-project -o requirements-dev.txt'
in_sut "$p" 0 'command -v pip || echo "no pip on PATH"'
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && python -m pip install --disable-pip-version-check -e . -r requirements-dev.txt' 'Successfully'
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && python -m pytest -q' 'passed|failed'
rm -rf "$p/.venv"
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && uv pip install -e . -r requirements-dev.txt' 'Installed'
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && uv pip install pytest-timeout && python -m pytest -q --timeout=30' 'passed|failed'
rm -rf "$p/.venv"
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && python -m pip install --disable-pip-version-check --group dev -e .' 'Successfully'
in_sut "$p" 0 '. "$VENV_DIR/bin/activate" && python -m pytest -q' 'passed|failed'

echo "== poetry without DEVBOX_PYPROJECT_DIR"
x=$(copy_sample poetry-broken)
sed -i '/DEVBOX_PYPROJECT_DIR/d' "$x/devbox.json"
at_root "$x" 0 'devbox add poetry@latest'
at_root "$x" 1 'devbox run -- true'

echo "== poetry project: a copy using devbox's poetry package"
q=$(copy_sample poetry)
strip_dev_group "$q"
set_requires_python "$q" '>=3.11,<4.0'
at_root "$q" 0 'devbox add poetry@latest && devbox run -- true'
in_sut "$q" 0 'timeout 300 poetry add --group dev pytest pytest-cov hypothesis httpx' 'Writing|Installing'
in_sut "$q" 0 'poetry install' 'Installing'
in_sut "$q" 0 'poetry run pytest -q' 'passed|failed'
in_sut "$q" 0 'poetry env info --path'

echo "== poetry with an open-ended requires-python"
o=$(copy_sample poetry-open)
strip_dev_group "$o"
at_root "$o" 0 'devbox add poetry@latest'
in_sut "$o" 1 'timeout 300 poetry add --group dev mutmut' 'supported Python range'

echo "== changing devbox's Python version"
v=$(copy_sample pyver)
in_sut "$v" 0 'uv sync -q --locked && uv run python --version'
at_root "$v" 0 'devbox add python@3.14'
in_sut "$v" 1 '. "$VENV_DIR/bin/activate" && python --version && python -c "import pytest"' 'Error|Python'
at_root "$v" 0 'rm -rf .venv'
in_sut "$v" 0 'uv sync -q --locked && uv run python --version && uv run pytest -q' 'passed|failed'

echo "== a SUT that needs a Python devbox doesn't have"
n=$(copy_sample newer)
set_requires_python "$n" '>=3.14'
in_sut "$n" 2 'uv sync -q' 'hint|error'

echo "== pre-warm: install from the uv cache with the network off"
w=$(copy_sample offline)
in_sut "$w" 0 'uv sync -q --locked --offline && uv run --offline pytest -q' 'passed|failed'

echo "== $unexpected unexpected"
((unexpected == 0))

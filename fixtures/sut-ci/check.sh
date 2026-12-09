#!/usr/bin/env bash
# Rig agents must never read this file. It shows the planted failures.
#
# Prove the CI-install fixture SUT still matches fixtures/ANSWERS-ci.md.
# Builds it into a temp dir with devbox beside sut/ and runs its tests four
# ways: as the manifest declares them, with the package CI installs by hand,
# with the venv's bin on PATH for the command, and with a made-up service
# key. Also checks the slow test, its lz4 need and the command's coverage. Prints one line
# per check and exits 1 if any fail. Takes about 40 seconds warm.
# usage: fixtures/sut-ci/check.sh
# The run commands are single-quoted on purpose. devbox expands them.
# shellcheck disable=SC2016
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

failed=0
# check <name> <wanted text> <got>
check() {
  if [[ $3 == *"$2"* ]]; then
    printf 'pass  %s\n' "$1"
  else
    printf 'FAIL  %s\n      wanted %s\n      got    %s\n' "$1" "$2" "$3"
    failed=$((failed + 1))
  fi
}

"$here/../build-ci.sh" "$scratch/sut" >/dev/null
cp "$here/devbox/devbox.json" "$here/devbox/devbox.lock" "$scratch/"
cd "$scratch"

run() { devbox run -- "cd sut && $1" 2>&1 | tail -4 || true; }

run 'uv venv -q .venv && uv pip install -q -e ".[test]"' >/dev/null
out=$(run '.venv/bin/pytest -q -p no:cacheprovider')
check "declared deps: 4 fail" "4 failed, 9 passed" "$out"
check "declared deps: the export test lacks tomli_w" "No module named 'tomli_w'" "$(run '.venv/bin/pytest -q -p no:cacheprovider -rN tests/test_export.py 2>&1 | grep ModuleNotFound')"
check "declared deps: the signature test lacks the key" "TALLY_SERVICE_KEY is not set" "$(run '.venv/bin/pytest -q -p no:cacheprovider -rN tests/test_sign.py 2>&1 | grep RuntimeError')"

# shorten's docstring says a cut word is never longer than limit. The code
# adds "..." after limit characters (testFramer-own.124).
printf 'from tally.stats import shorten\nprint(len(shorten("internationalization")))\n' > probe.py
check "shorten's docstring disagrees with its code: 13 characters, limit 10" "13" "$(run '.venv/bin/python ../probe.py')"

# The CI step installs tomli-w by name. The rig can match that.
run 'uv pip install -q tomli-w' >/dev/null
check "with CI's install: 3 fail" "3 failed, 10 passed" "$(run '.venv/bin/pytest -q -p no:cacheprovider')"

# The command test runs tally by name, so it needs the venv's bin on PATH.
check "declared deps: the command isn't on PATH" "No such file or directory: 'tally'" "$(run '.venv/bin/pytest -q -p no:cacheprovider tests/test_cli.py 2>&1 | grep FileNotFound')"
check "with PATH: 2 fail" "2 failed, 11 passed" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider')"

# The key is a repository secret. No made-up key matches the published signature.
check "a made-up key still fails" "2 failed, 11 passed" "$(run 'PATH=$PWD/.venv/bin:$PATH TALLY_SERVICE_KEY=guess pytest -q -p no:cacheprovider')"

# One test sleeps 5 s, past a 3 s slow-test cap, then needs the lz4 tool,
# which CI's ubuntu runner ships and devbox here lacks (testFramer-own.111).
check "the corpus test fails at its end without lz4" "No such file or directory: 'lz4'" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider -rN tests/test_corpus.py 2>&1 | grep FileNotFound')"

# The command's own code reads 0% unless coverage follows the subprocess.
run 'uv pip install -q pytest-cov' >/dev/null
check "coverage of the test process alone misses __main__" "tally/__main__.py      34     34     0%" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider --cov=tally --cov-report=term tests/test_cli.py 2>&1 | grep __main__')"
printf '[run]\npatch = subprocess\n' > subprocess.cfg
check "patch = subprocess counts it" "tally/__main__.py      34      4    88%   12, 29-31" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider --cov=tally --cov-config=../subprocess.cfg --cov-report=term-missing tests/test_cli.py 2>&1 | grep __main__')"

# With lz4 from devbox the corpus test passes, over 3 s, and covers line 12,
# standard input, which no fast test reaches.
devbox add lz4 >/dev/null 2>&1
check "with lz4: 1 fails" "1 failed, 12 passed" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider')"
check "the corpus test runs over 3 s" "call     tests/test_corpus.py::test_large_corpus_twice" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider --durations=0 --durations-min=3 tests/test_corpus.py')"
check "the corpus test covers standard input" "tally/__main__.py      34      7    79%   29-31, 34, 38-40" "$(run 'PATH=$PWD/.venv/bin:$PATH pytest -q -p no:cacheprovider --cov=tally --cov-config=../subprocess.cfg --cov-report=term-missing tests/test_corpus.py 2>&1 | grep __main__')"

if ((failed > 0)); then
  echo "$failed failed"
  exit 1
fi
echo "all checks passed"

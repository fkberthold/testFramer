#!/usr/bin/env bash
# Rig agents must never read this file. It shows the planted bug.
#
# Prove the CLI fixture SUT still matches fixtures/ANSWERS-cli.md. Builds it
# into a temp dir with devbox beside sut/, runs its tests and go vet under
# devbox run --pure, builds the binary and invokes it to show the planted
# bug and the doc disagreement. Prints one line per check and exits 1 if any
# fail. Takes about 2 seconds warm.
# usage: fixtures/sut-cli/check.sh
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

# colsum <args>... prints stdout, then "exit N", from inside sut/.
colsum() {
  local out rc=0
  out=$(cd sut && ./colsum "$@" 2>/dev/null) || rc=$?
  printf '%s exit %s' "$out" "$rc"
}

"$here/../build-cli.sh" "$scratch/sut" >/dev/null
cp "$here/devbox/devbox.json" "$here/devbox/devbox.lock" "$scratch/"
cd "$scratch"

rc=0
out=$(devbox run --pure -- 'cd sut && go vet ./... && go test -count=1 -v ./...' 2>&1) || rc=$?
check "the SUT's own tests pass" "exit 0: 7 passed" "exit $rc: $(grep -c '^--- PASS' <<<"$out") passed"
# The binary is static, so the calls below run it outside devbox.
devbox run --pure -- 'cd sut && go build -o colsum .' >/dev/null 2>&1

check "the README example gives 42.50" "42.50 exit 0" "$(colsum -c amount testdata/sales.csv)"
check "several files add up" "40.00 exit 0" "$(colsum -c amount testdata/sales.csv testdata/refunds.csv)"
check "a bad value alone exits 1" "exit 1" "$(colsum -c amount testdata/broken.csv)"
check "a missing file alone exits 3" "exit 3" "$(colsum -c amount nope.csv)"
check "an unknown column exits 2" "exit 2" "$(colsum -c price testdata/sales.csv)"

# Planted bug: commit 4 keeps only the last file's exit code. The README says
# colsum exits with the code for the first failure.
check "planted bug: a bad file then a good one exits 0" "42.50 exit 0" \
  "$(colsum -c amount testdata/broken.csv testdata/sales.csv)"
check "planted bug: a missing file then a good one exits 0" "42.50 exit 0" \
  "$(colsum -c amount nope.csv testdata/sales.csv)"

# Planted disagreement: the README says -skip-bad exits 0. Commit 5, by a
# second author with a reason, made a skipped value exit 1.
check "planted disagreement: README says -skip-bad exits 0" "how many it skipped, and exits 0" "$(cat sut/README.md)"
check "planted disagreement: code exits 1 and prints the total" "7.75 exit 1" \
  "$(colsum -c amount -skip-bad testdata/broken.csv)"

# Documented message: README.md:38-39 says -skip-bad reports on stderr how
# many it skipped, and main.go:66 prints it (testFramer-own.126).
check "documented message: -skip-bad says on stderr how many it skipped" "colsum: skipped values: 1" \
  "$(cd sut && ./colsum -c amount -skip-bad testdata/broken.csv 2>&1 >/dev/null)"

if ((failed > 0)); then
  echo "$failed failed"
  exit 1
fi
echo "all checks passed"

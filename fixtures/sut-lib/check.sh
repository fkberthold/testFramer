#!/usr/bin/env bash
# Rig agents must never read this file. It shows the planted bug.
#
# Prove the library fixture SUT still matches fixtures/ANSWERS-lib.md. Builds
# it into a temp dir with devbox beside sut/, runs its tests and type check
# under devbox run --pure, then calls the library to show the planted bug
# and the doc disagreement. Prints one line per check and exits 1 if any
# fail. Takes about 2 seconds warm.
# usage: fixtures/sut-lib/check.sh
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

"$here/../build-lib.sh" "$scratch/sut" >/dev/null
cp "$here/devbox/devbox.json" "$here/devbox/devbox.lock" "$scratch/"
cd "$scratch"

rc=0
out=$(devbox run --pure -- 'cd sut && npm ci --silent && npm test' 2>&1) || rc=$?
check "the SUT's own tests pass" "exit 0: ℹ pass 14" "exit $rc: $(grep 'ℹ pass' <<<"$out")"
rc=0
out=$(devbox run --pure -- 'cd sut && npm run -s typecheck' 2>&1) || rc=$?
check "the type check passes" "exit 0" "exit $rc: $(tail -1 <<<"$out")"

# One labeled JSON line per call, so each check greps its own line.
cat >probe.mjs <<EOF
import { contains, normalize, subtract, total, union } from "$scratch/sut/src/index.ts";
const show = (label, f) => {
  try { console.log(label, JSON.stringify(f())); }
  catch (e) { console.log(label, "threw", e.constructor.name); }
};
const nested = [{ start: 0, end: 10 }, { start: 2, end: 3 }];
show("readme", () => total(subtract([{ start: 8, end: 18 }], normalize([{ start: 9, end: 12 }, { start: 11, end: 13 }]))));
show("nested", () => normalize(nested));
show("raw5", () => contains(nested, 5));
show("norm5", () => contains(normalize(nested), 5));
show("union", () => union([{ start: 0, end: 10 }], [{ start: 1, end: 2 }]));
show("total", () => total(nested));
show("backwards", () => normalize([{ start: 5, end: 2 }]));
EOF
probe=$(devbox run --pure -- node "$scratch/probe.mjs" 2>&1)
line() { grep "^$1 " <<<"$probe" || echo "$1 missing: $probe"; }

check "the README example gives 6" "readme 6" "$(line readme)"

# Planted bug: commit 4 merges with last.end = r.end, so a range that sits
# inside the one before it cuts that range short. The README promises
# normalize never changes which numbers a set holds.
check "planted bug: a nested range shrinks the merge" 'nested [{"start":0,"end":3}]' "$(line nested)"
check "planted bug: the input holds 5" "raw5 true" "$(line raw5)"
check "planted bug: the normalized set doesn't" "norm5 false" "$(line norm5)"
check "planted bug: union loses part of a" 'union [{"start":0,"end":2}]' "$(line union)"
check "planted bug: total counts 3, not 10" "total 3" "$(line total)"

# Planted disagreement: the README says a backwards range throws RangeError.
# Commit 5 drops it instead and changed the test to match.
check "planted disagreement: README says it throws" "throws a \`RangeError\` for one" "$(cat sut/README.md)"
check "planted disagreement: code drops it" "backwards []" "$(line backwards)"

if ((failed > 0)); then
  echo "$failed failed"
  exit 1
fi
echo "all checks passed"

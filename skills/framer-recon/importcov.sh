#!/usr/bin/env bash
# A Python SUT with no tests still gets a real coverage baseline: the lines
# that run when each of its modules is imported (testFramer-qkr).
# usage: importcov.sh <root> [--pkg <dir from sut/>]... -- <python with coverage>
#
# In run demo-bp-pc the SUT shipped no tests, the coverage lane wrote "0% by
# absence of tests" and no before.tsv, and the full-stop rule had no value.
# Importing each module runs its defs and module-level code, 18.6% of
# bond_pricing's lines.
#
# The packages are each folder under sut/ (or sut/src/) with an
# __init__.py, less tests, docs, examples, benchmarks and scripts. With
# none, the top-level .py files stand in, less setup.py, conftest.py,
# noxfile.py and test files. --pkg names them instead. Every module in them
# is imported, less __main__.py and test files. One that fails to import
# gets a FAILED-IMPORT line and the rest go on.
#
# <python> runs from sut/, such as `uv run --no-sync --with coverage python`.
# Data, report and log go in <root>/.framer/logs/coverage/ (.coverage,
# coverage.json, import.log), and cov2tsv.sh writes
# <root>/.framer/gain/before.tsv. It prints:
#   IMPORTCOV: <c> of <s> lines (<p>%), <bc> of <b> branches (<bp>%), <n> modules imported, <f> failed, from <dirs>
#   FAILED-IMPORT: <module>: <error>
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

usage() { echo "usage: importcov.sh <root> [--pkg <dir from sut/>]... -- <python with coverage>" >&2; exit 2; }
[[ $# -ge 3 ]] || usage
root=$(cd "$1" && pwd) || usage
shift
pkgs=()
while [[ $# -gt 0 && $1 != -- ]]; do
  [[ $1 == --pkg && $# -ge 2 ]] || usage
  pkgs+=("${2%/}")
  shift 2
done
[[ ${1:-} == -- && $# -ge 2 ]] || usage
shift
sut=$root/sut
[[ -d $sut ]] || { echo "importcov.sh: no sut/ under $root" >&2; exit 1; }

skip_dir='^(tests?|testing|docs?|examples?|benchmarks?|bench|scripts?|build|dist|site-packages|\..*|_+pycache_+)$'
skip_py='^(setup|conftest|noxfile|test_.*|.*_test)\.py$'

base=.
if [[ ${#pkgs[@]} -eq 0 ]]; then
  for b in src .; do
    [[ -d $sut/$b ]] || continue
    while IFS= read -r d; do
      n=$(basename "$d")
      [[ $n =~ $skip_dir ]] && continue
      [[ -f $d/__init__.py ]] && pkgs+=("${d#"$sut"/}")
    done < <(find "$sut/$b" -mindepth 1 -maxdepth 1 -type d | sort)
    if [[ ${#pkgs[@]} -gt 0 ]]; then base=$b; break; fi
  done
else
  [[ ${pkgs[0]} == src/* ]] && base=src
fi

mods=() srcs=()
if [[ ${#pkgs[@]} -gt 0 ]]; then
  for p in "${pkgs[@]}"; do
    p=${p#./}
    [[ -d $sut/$p ]] || { echo "importcov.sh: no package folder sut/$p" >&2; exit 1; }
    srcs+=("$p")
    while IFS= read -r f; do
      rel=${f#"$sut"/}
      [[ $base == src ]] && rel=${rel#src/}
      [[ $(basename "$f") =~ $skip_py || $(basename "$f") == __main__.py ]] && continue
      inner=$(dirname "${f#"$sut/$p"/}") hit=''
      IFS=/ read -ra parts <<< "$inner"
      for c in "${parts[@]}"; do [[ $c != . && $c =~ $skip_dir ]] && hit=1; done
      [[ -z $hit ]] || continue
      rel=${rel%.py}
      rel=${rel%/__init__}
      mods+=("${rel//\//.}")
    done < <(find "$sut/$p" -name '*.py' -type f | sort)
  done
else
  while IFS= read -r f; do
    n=$(basename "$f")
    [[ $n =~ $skip_py ]] && continue
    srcs+=("$n")
    mods+=("${n%.py}")
  done < <(find "$sut" -mindepth 1 -maxdepth 1 -name '*.py' -type f | sort)
fi
[[ ${#mods[@]} -gt 0 ]] || { echo "importcov.sh: no Python package or module under sut/" >&2; exit 1; }

L=$root/.framer/logs/coverage
mkdir -p "$L" "$root/.framer/gain"
rm -f "$L/.coverage" "$L/coverage.json"
inc=$(IFS=,; echo "${srcs[*]}")
if [[ ${#pkgs[@]} -gt 0 ]]; then sel=(--source="$inc"); else sel=(--include="$inc"); fi
rc=0
(cd "$sut" && COVERAGE_FILE=$L/.coverage timeout "${IMPORTCOV_SECONDS:-300}" "$@" -m coverage run --branch "${sel[@]}" "$here/importall.py" "$base" "${mods[@]}") > "$L/import.log" 2>&1 || rc=$?
if [[ $rc -ne 0 || ! -f $L/.coverage ]]; then
  echo "importcov.sh: the import run failed, exit $rc, see $L/import.log" >&2
  tail -5 "$L/import.log" >&2
  exit 1
fi
(cd "$sut" && COVERAGE_FILE=$L/.coverage "$@" -m coverage json -q -o "$L/coverage.json") >> "$L/import.log" 2>&1 ||
  { echo "importcov.sh: coverage json failed, see $L/import.log" >&2; exit 1; }
ok=$(grep -c '^IMPORTED: ' "$L/import.log" || true)
bad=$(grep -c '^FAILED-IMPORT: ' "$L/import.log" || true)
# No module imported means the environment is broken, such as a SUT whose
# dependencies never installed. That's no baseline, so no before.tsv.
if [[ $ok -eq 0 ]]; then
  echo "importcov.sh: no module imported, so no baseline. Fix the environment first:" >&2
  grep '^FAILED-IMPORT: ' "$L/import.log" >&2 || true
  exit 1
fi
bash "$here/cov2tsv.sh" "$L/coverage.json" "$root" sut > "$root/.framer/gain/before.tsv"
python3 - "$L/coverage.json" "$ok" "$bad" "$inc" <<'EOF'
import json, sys
t = json.load(open(sys.argv[1]))["totals"]
c, s = t.get("covered_lines", 0), t.get("num_statements", 0)
bc, b = t.get("covered_branches", 0), t.get("num_branches", 0)
pct = lambda a, n: "%.1f%%" % (100.0 * a / n) if n else "n/a"
print("IMPORTCOV: %d of %d lines (%s), %d of %d branches (%s), %s modules imported, %s failed, from %s"
      % (c, s, pct(c, s), bc, b, pct(bc, b), sys.argv[2], sys.argv[3], sys.argv[4].replace(",", ", ")))
EOF
grep '^FAILED-IMPORT: ' "$L/import.log" || true

#!/usr/bin/env bash
# Turn a coverage report into one TSV row per file, sorted by path:
#   path  covered  statements  missing  [branches covered  branches  missing branches]
# path is from the working repo root, missing is line ranges such as 3-5,9.
# The branch columns follow when the report measured branches. A missing
# branch is from>to for coverage.py and line.block.branch for the rest.
# usage: cov2tsv.sh <coverage.json | lcov.info | cobertura.xml | scoverage.xml> <root> [<base>]
# Reads coverage.py JSON (coverage json), lcov, Cobertura XML (sbt-scoverage,
# coverlet and others) and scoverage XML. XML goes through covxml.py to lcov
# first, and its header says how lines and branches count (testFramer-own.198).
# A relative Cobertura filename joins its report's source dir. An absolute path under
# <root> loses the root. A relative path gets <base> (default sut) in front,
# so give the directory the tool ran in, relative or absolute. Every row
# comes out from the root, as sut/..., the one form gain.sh and explore.py
# join on. In run 10 an absolute <base> kept the root in every harness row,
# and gain.md counted each file twice (testFramer-own.182). A file named
# twice after that stops with exit 1. Any other format, write the rows by
# hand in the same shape.
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "usage: cov2tsv.sh <coverage.json | lcov.info | cobertura.xml | scoverage.xml> <root> [<base>]" >&2
  exit 2
fi
report=$1 root=${2%/} base=${3:-sut}
base=${base%/}

base=${base#./}
[[ $base != "$root/"* ]] || base=${base#"$root"/}
[[ $base != "$root" ]] || base=.

fix_paths() {
  ROOT="$root" BASE="$base" awk -F'\t' -v OFS='\t' '
    function clean(p) { while (sub(/\/\.\//, "/", p)) {} gsub(/\/+/, "/", p); sub(/^\.\//, "", p); return p }
    {
      p = clean($1)
      if (index(p, ENVIRON["ROOT"] "/") == 1) p = substr(p, length(ENVIRON["ROOT"]) + 2)
      else if (p !~ /^\//) p = clean(ENVIRON["BASE"] "/" p)
      if (p in seen) { printf "cov2tsv.sh: %s appears twice in the report, as %s and %s. Fix the report or its paths.\n", p, seen[p], $1 > "/dev/stderr"; bad = 1 }
      seen[p] = $1
      $1 = p; print
    }
    END { exit bad }' | sort
}

lcov_rows() {
  awk -v OFS='\t' '
    function flush() {
      if (f != "") { if (bt) print f, c, s, m, bc, bt, bm; else print f, c, s, m }
      f = ""; c = s = bc = bt = 0; m = bm = ""; last = -9; open = 0
    }
    function close_run() { if (open) { m = m (lo == last ? "" : "-" last); open = 0 } }
    /^SF:/ { flush(); f = substr($0, 4); next }
    /^DA:/ {
      split(substr($0, 4), d, ","); s++
      if (d[2] + 0 > 0) { c++; next }
      n = d[1] + 0
      if (open && n == last + 1) { last = n; next }
      close_run(); m = m (m == "" ? "" : ",") n; lo = n; last = n; open = 1
      next
    }
    /^BRDA:/ {
      split(substr($0, 6), d, ","); bt++
      if (d[4] != "-" && d[4] + 0 > 0) bc++; else bm = bm (bm == "" ? "" : ",") d[1] "." d[2] "." d[3]
      next
    }
    /^end_of_record/ { close_run(); flush() }
    END { close_run(); flush() }'
}

first=$(grep -m1 -v '^[[:space:]]*$' "$report" || true)
if [[ $first == "{"* ]]; then
  jq -r '
    def ranges: reduce .[] as $n ([]; if length > 0 and .[-1][1] == $n - 1 then .[-1][1] = $n else . + [[$n, $n]] end)
      | map(if .[0] == .[1] then "\(.[0])" else "\(.[0])-\(.[1])" end) | join(",");
    .files | to_entries[]
    | [.key, .value.summary.covered_lines, .value.summary.num_statements, (.value.missing_lines // [] | sort | ranges)]
      + (if .value.summary.num_branches == null then []
         else [.value.summary.covered_branches, .value.summary.num_branches,
               (.value.missing_branches // [] | map("\(.[0])>\(.[1])") | join(","))] end)
    | @tsv' "$report" | fix_paths
elif [[ $first == "<"* ]]; then
  lcov=$(python3 "$(dirname "${BASH_SOURCE[0]}")/covxml.py" "$report" "$root") || exit 1
  lcov_rows <<<"$lcov" | fix_paths
elif grep -q '^SF:' "$report"; then
  lcov_rows < "$report" | fix_paths
else
  echo "cov2tsv.sh: $report isn't coverage.py JSON, lcov, Cobertura or scoverage XML. Write the TSV rows by hand." >&2
  exit 1
fi

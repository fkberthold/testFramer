#!/usr/bin/env bash
# Helpers for framer-recon-slow, which runs each test over the slow-test cap
# once in the background (testFramer-own.111).
# usage: slow-run.sh merge <before.tsv> <slow.tsv>
#        slow-run.sh budget <root>
#
# merge folds the slow run's per-file rows, as cov2tsv.sh writes them, into
# the coverage baseline in place. A line or branch counts as covered when
# either run covered it, so a missing range keeps only what both missed. A
# file only the slow run measured is added. It prints one line:
#   MERGED: +<n> lines in <m> files, <covered> of <statements> covered, was <c> of <s>
# In rehearsal 1 run 6 a deselected 158 s test dropped out of before.tsv,
# and the planner read its code as untested.
#
# budget says whether wrap has time to rerun the slow tests. It sums their
# times from recon/slow.md's RESULT lines, else recon/tests.md's SLOW lines,
# and adds 180 s for the rest of wrap. The build ends at BUILD_START plus
# BUILD_MINUTES from run.env. It prints `RUN: ...` and exits 0, prints
# `NOT RUN: not run at wrap, ...` and exits 1, or prints `NONE: no slow
# test` and exits 2.
set -euo pipefail

usage() {
  echo "usage: slow-run.sh merge <before.tsv> <slow.tsv> | budget <root>" >&2
  exit 2
}

merge() {
  local before=$1 slow=$2 tmp
  [[ -f $slow ]] || { echo "slow-run.sh: no slow run report at $slow" >&2; exit 1; }
  [[ -f $before ]] || : > "$before"
  tmp=$(mktemp "$before.XXXXXX")
  awk -F'\t' -v OFS='\t' -v SUMMARY="$tmp.sum" '
    # Expand "3-5,9" into set[3] set[4] set[5] set[9].
    function lines(r, set,   n, i, p, a, b, ab) {
      n = split(r, p, ",")
      for (i = 1; i <= n; i++) {
        if (p[i] == "") continue
        if (split(p[i], ab, "-") == 2) { a = ab[1] + 0; b = ab[2] + 0 } else { a = b = p[i] + 0 }
        for (; a <= b; a++) set[a] = 1
      }
    }
    function ranges(set,   k, n, i, j, out, lo, last, keys) {
      n = 0
      for (k in set) keys[++n] = k + 0
      # Insertion sort keeps this awk-neutral. Missing lists are short.
      for (i = 2; i <= n; i++) { k = keys[i]; for (j = i - 1; j >= 1 && keys[j] > k; j--) keys[j + 1] = keys[j]; keys[j + 1] = k }
      out = ""
      for (i = 1; i <= n; i++) {
        if (i > 1 && keys[i] == last + 1) { last = keys[i]; continue }
        if (i > 1) out = out (lo == last ? "" : "-" last) ","
        out = out keys[i]; lo = last = keys[i]
      }
      if (n > 0) out = out (lo == last ? "" : "-" last)
      return out
    }
    FILENAME == ARGV[1] { row[$1] = $0; next }
    {
      seen[$1] = 1
      if (!($1 in row)) { out[$1] = $0; gain += $2; files++; next }
      split(row[$1], o, "\t")
      delete m1; delete m2; delete both
      lines(o[4], m1); lines($4, m2)
      nm = 0
      for (k in m1) if (k in m2) { both[k] = 1; nm++ }
      st = (o[3] + 0 > $3 + 0) ? o[3] : $3
      cov = st - nm
      line = $1 OFS cov OFS st OFS ranges(both)
      if (o[6] != "") {
        if ($6 != "") {
          delete b2
          n2 = split($7, t2, ","); for (i = 1; i <= n2; i++) if (t2[i] != "") b2[t2[i]] = 1
          bm = ""; nbm = 0
          n1 = split(o[7], t1, ",")
          for (i = 1; i <= n1; i++) if (t1[i] != "" && (t1[i] in b2)) { bm = bm (bm == "" ? "" : ",") t1[i]; nbm++ }
          line = line OFS (o[6] - nbm) OFS o[6] OFS bm
        } else {
          line = line OFS o[5] OFS o[6] OFS o[7]
        }
      }
      if (cov > o[2] + 0) { gain += cov - o[2]; files++ }
      out[$1] = line
    }
    END {
      for (p in row) if (!(p in seen)) out[p] = row[p]
      for (p in row) { split(row[p], o, "\t"); c0 += o[2]; s0 += o[3] }
      for (p in out) { split(out[p], o, "\t"); c1 += o[2]; s1 += o[3]; print out[p] }
      printf "MERGED: +%d lines in %d files, %d of %d covered, was %d of %d\n", gain, files, c1, s1, c0, s0 > SUMMARY
    }' "$before" "$slow" | LC_ALL=C sort > "$tmp"
  mv "$tmp" "$before"
  cat "$tmp.sum"
  rm -f "$tmp.sum"
}

budget() {
  local fr=$1/.framer times n sum start minutes left need
  times=$(sed -n 's/^RESULT:[^|]*|[^|]*|[[:space:]]*\([0-9.]*\)s[[:space:]]*|.*/\1/p' "$fr/recon/slow.md" 2>/dev/null || true)
  [[ -n $times ]] || times=$(sed -n 's/^SLOW:[^|]*|[[:space:]]*\([0-9.]*\)s[[:space:]]*|.*/\1/p' "$fr/recon/tests.md" 2>/dev/null || true)
  [[ -n $times ]] || { echo "NONE: no slow test"; exit 2; }
  n=$(wc -l <<<"$times" | tr -d ' ')
  sum=$(awk '{ s += $1 } END { printf "%d", (s == int(s)) ? s : int(s) + 1 }' <<<"$times")
  start=$(sed -n 's/^BUILD_START=\([0-9][0-9]*\).*/\1/p' "$fr/run.env" 2>/dev/null | tail -1 || true)
  minutes=$(sed -n 's/^BUILD_MINUTES=\([0-9][0-9]*\).*/\1/p' "$fr/run.env" 2>/dev/null | tail -1 || true)
  [[ -n $start ]] || { echo "NOT RUN: not run at wrap, no BUILD_START in run.env"; exit 1; }
  left=$(( start + ${minutes:-90} * 60 - $(date +%s) ))
  need=$(( sum + 180 ))
  if (( left >= need )); then
    echo "RUN: $n slow test$([[ $n == 1 ]] || echo s), about ${sum}s, ${left}s left"
    exit 0
  fi
  echo "NOT RUN: not run at wrap, ${need}s needed, ${left}s left"
  exit 1
}

case ${1:-} in
  merge) [[ $# -eq 3 ]] || usage; merge "$2" "$3" ;;
  budget) [[ $# -eq 2 ]] || usage; budget "$2" ;;
  *) usage ;;
esac

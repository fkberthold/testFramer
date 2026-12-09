#!/usr/bin/env bash
# Rank the gaps in the risk modules, for a plan under the gaps strategy.
# usage: gaps.sh <.framer dir>        prints TSV: rank, target, kind, detail
#
# Risk modules come from the RISK: line in recon/stakes.md, in its order.
# Within each one: surviving mutants from gain/mutants-before.tsv, one target
# per line, then no-tests mutants on lines coverage didn't mark, then the
# uncovered ranges from gain/before.tsv, largest first. Files in a risk
# directory go in recon/hotspots.tsv rank, then path order. A risk module
# with no data at all is one untested target. GAPS_MAX caps the rows (default 20).
# framer-plan writes the output to .framer/gaps.tsv, and check-plan.sh holds
# each bead's Target: line against it.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: gaps.sh <.framer dir>" >&2
  exit 2
fi
F=${1%/}
risk=$(awk '/^---/ { exit } /^RISK:/ { sub(/^RISK:[[:space:]]*/, ""); print; exit }' "$F/recon/stakes.md" 2>/dev/null |
  tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' | sed '/^$/d')
if [[ -z $risk ]]; then
  echo "gaps.sh: $F/recon/stakes.md has no RISK: line naming the risk modules" >&2
  exit 1
fi
mut=$F/gain/mutants-before.tsv cov=$F/gain/before.tsv hot=$F/recon/hotspots.tsv
[[ -f $hot ]] || hot=/dev/null
[[ -f $mut ]] || mut=/dev/null
[[ -f $cov ]] || cov=/dev/null

printf '# rank\ttarget\tkind\tdetail\n'
# GAPS_MAX only stops a runaway list. The environment wins, then run.env.
[[ -n ${GAPS_MAX:-} || ! -f $1/run.env ]] || GAPS_MAX=$(sed -n 's/^GAPS_MAX=\([0-9][0-9]*\)$/\1/p' "$1/run.env" | tail -1)
RISK="$risk" MAX="${GAPS_MAX:-20}" awk -F'\t' '
  function under(f, p) { return f == p || (p ~ /\/$/ && index(f, p) == 1) }
  function riskof(f,   i) { for (i = 1; i <= nr; i++) if (under(f, rp[i])) return i; return 0 }
  function seen(f) { if (!(f in known)) { known[f] = 1; files[++nfiles] = f } }
  BEGIN { nr = split(ENVIRON["RISK"], rp, "\n") }
  FILENAME == ARGV[1] { if ($0 !~ /^#/ && NF >= 2) hot[$2] = $1 + 0; next }
  function key(f) { return sprintf("%09d %s", (f in hot) ? hot[f] : 999999999, f) }
  FILENAME == ARGV[2] {
    if ($0 ~ /^#/ || NF < 4 || !riskof($2)) next
    seen($2)
    if ($4 == "survived") {
      k = $2 SUBSEP $3
      if (!(k in sn)) { sl[$2] = sl[$2] " " $3 }
      sn[k]++; sd[k] = sd[k] (sd[k] == "" ? "" : "; ") $5
    } else if ($4 == "no-tests") {
      k = $2 SUBSEP $3
      if (!(k in nn)) { nl[$2] = nl[$2] " " $3; nd[k] = $5 }
      nn[k]++
    }
    next
  }
  {
    if ($0 ~ /^#/ || NF < 3 || !riskof($1)) next
    seen($1); miss[$1] = $4
  }
  function emit(t, kind, d) { if (rank < ENVIRON["MAX"]) print ++rank "\t" t "\t" kind "\t" d }
  function lines_of(s, arr,   n, i, out) { n = split(s, arr, " "); return n }
  function sortnum(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] + 0 > t + 0; j--) a[j + 1] = a[j]; a[j + 1] = t } }
  function inmiss(f, l,   n, i, r, b) {
    n = split(miss[f], r, ",")
    for (i = 1; i <= n; i++) { split(r[i], b, "-"); if (b[2] == "") b[2] = b[1]; if (l + 0 >= b[1] + 0 && l + 0 <= b[2] + 0) return 1 }
    return 0
  }
  END {
    # files in hotspot rank, then path order, within each risk module
    for (i = 2; i <= nfiles; i++) { t = files[i]; for (j = i - 1; j >= 1 && key(files[j]) > key(t); j--) files[j + 1] = files[j]; files[j + 1] = t }
    for (r = 1; r <= nr; r++) {
      any = 0
      for (i = 1; i <= nfiles; i++) {
        f = files[i]
        if (riskof(f) != r) continue
        any = 1
        n = lines_of(sl[f], L); sortnum(L, n)
        for (j = 1; j <= n; j++) { k = f SUBSEP L[j]; emit(f ":" L[j], "survived", (sn[k] > 1 ? sn[k] " mutants: " : "") sd[k]) }
        n = lines_of(nl[f], L); sortnum(L, n)
        for (j = 1; j <= n; j++) if (!inmiss(f, L[j])) { k = f SUBSEP L[j]; emit(f ":" L[j], "no-tests", (nn[k] > 1 ? nn[k] " mutants: " : "") nd[k]) }
        m = split(miss[f], R, ",")
        delete S
        for (j = 1; j <= m; j++) { split(R[j], b, "-"); if (b[2] == "") b[2] = b[1]; S[j] = b[2] - b[1] + 1 }
        # largest range first, ties by position
        for (j = 1; j <= m; j++) O[j] = j
        for (j = 2; j <= m; j++) { t = O[j]; for (q = j - 1; q >= 1 && S[O[q]] < S[t]; q--) O[q + 1] = O[q]; O[q + 1] = t }
        for (j = 1; j <= m; j++) emit(f ":" R[O[j]], "uncovered", S[O[j]] " line" (S[O[j]] == 1 ? "" : "s"))
      }
      if (!any) emit(rp[r], "untested", "no coverage or mutation data")
    }
  }' "$hot" "$mut" "$cov"

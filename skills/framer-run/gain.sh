#!/usr/bin/env bash
# Print the coverage gain for .framer/gain.md, written at wrap.
# usage: gain.sh <.framer dir>
#
# Reads per-file TSVs (path, covered, statements, missing) from <dir>/gain/:
#   before.tsv     the SUT's own tests, from recon. Absent means no tests: 0%.
#   harness.tsv    harness/run alone. Required.
#   combined.tsv   both runs' data combined by the coverage tool. Optional.
#                  Without it, a line counts as covered after unless both
#                  runs list it as missing, which needs the same statements.
# Risk modules come from the RISK: line in <dir>/recon/stakes.md. The
# mutation table needs mutants-before.tsv, and mutants-harness.tsv for after.
# It scores only mutants both phases ran, says how many the after phase
# didn't run, and leaves out survivors triage called likely equivalent or
# wording-only, and any mutant of argparse --help text (mutants.py compare).
# Files outside RISK get a row marked (hotspot), and a meaningful-only row
# counts the kinds that a crash alone can't kill (testFramer-own.123).
#
# Each coverage kind's three numbers hold only together: each file has one
# count of lines or branches in every run that lists it, and after is at
# least before and harness alone and at most both. Numbers that break this
# read not measured, with the three numbers and why (testFramer-6w8.29).
# Smoke run cc-smoke-3 printed branches 380 before, 688 harness alone and
# 1081 after, of 1084. --bounds prints only those kinds, as "<kind> TAB
# <why>", for watch.py. Branches come from gain/before-branches.tsv in
# place of before.tsv's columns when covunion.py wrote it.
set -euo pipefail

BOUNDS=''
if [[ ${1:-} == --bounds ]]; then BOUNDS=1; shift; fi
if [[ $# -ne 1 ]]; then
  echo "usage: gain.sh [--bounds] <.framer dir>" >&2
  exit 2
fi
F=${1%/}
g=$F/gain
[[ -f $g/harness.tsv ]] || { echo "gain.sh: $g/harness.tsv is missing. Measure harness/run alone first." >&2; exit 1; }
# Every row's path becomes one form, from the run's root, as sut/..., before
# any join. In run 10 before.tsv said sut/... and harness.tsv the absolute
# path, so gain.md counted 22 files where there were 11, doubled the
# denominator and showed the harness adding 0 lines to every risk module
# (testFramer-own.182). A file listed twice, or a path outside the root,
# stops here, since its numbers can't join.
ROOT=$(cd "$F/.." && pwd)
REAL=$(cd "$F/.." && pwd -P)
tmp=()
trap 'rm -f "${tmp[@]}"' EXIT
norm() {
  local src=$1 out=$2
  ROOT="$ROOT" REAL="$REAL" NAME="${src##*/}" awk -F'\t' -v OFS='\t' '
    function clean(p) { while (sub(/\/\.\//, "/", p)) {} gsub(/\/+/, "/", p); sub(/^\.\//, "", p); return p }
    /^#/ || NF < 3 { print; next }
    {
      p = clean($1)
      if (index(p, ENVIRON["ROOT"] "/") == 1) p = substr(p, length(ENVIRON["ROOT"]) + 2)
      else if (index(p, ENVIRON["REAL"] "/") == 1) p = substr(p, length(ENVIRON["REAL"]) + 2)
      else if (p ~ /^\//) { printf "gain.sh: %s names %s, which isn'"'"'t under %s, so it can'"'"'t join.\n", ENVIRON["NAME"], p, ENVIRON["ROOT"] > "/dev/stderr"; bad = 1; next }
      else if (p !~ /^(sut|harness)\//) p = "sut/" p
      if (p in seen) { printf "gain.sh: %s lists %s twice, as %s and %s. Fix the TSV, then run gain.sh again.\n", ENVIRON["NAME"], p, seen[p], $1 > "/dev/stderr"; bad = 1; next }
      seen[p] = $1
      $1 = p; print
    }
    END { exit bad }' "$src" > "$out" || exit 1
}
harness=$(mktemp) && tmp+=("$harness") && norm "$g/harness.tsv" "$harness"
before=/dev/null combined=/dev/null
if [[ -f $g/before.tsv ]]; then before=$(mktemp) && tmp+=("$before") && norm "$g/before.tsv" "$before"; fi
if [[ -f $g/combined.tsv ]]; then combined=$(mktemp) && tmp+=("$combined") && norm "$g/combined.tsv" "$combined"; fi
bbr=$before slots=''
if [[ -f $g/before-branches.tsv ]]; then bbr=$(mktemp) && tmp+=("$bbr") && norm "$g/before-branches.tsv" "$bbr" && slots=1; fi
# One kind's numbers, from per-file rows: "" when they hold together, else
# the three numbers and why. cnt[run, file] is the file's count of lines
# or branches in that run.
# shellcheck disable=SC2016 # backticks are markdown, not expansion
bounds_awk='
  # Never cnt[r, f] for a run with no row: awk would add it.
  function tally(r, f) { return (r, f) in cnt ? cnt[r, f] : 0 }
  function bounds(unit, B, TB, H, TH, A, TA,   f, k, v, d, r, x, nd, ns, ex, why) {
    for (f in seen) {
      k = 0; v = ""; d = 0
      for (x = 1; x <= 3; x++) {
        r = substr("bha", x, 1)
        if ((r, f) in cnt) { k++; if (v == "") v = cnt[r, f]; else if (cnt[r, f] != v) d = 1 }
      }
      if (k > 1) { ns++; if (d && (ex == "" || f < ex)) ex = f; nd += d }
    }
    if (nd) why = " The runs count different " unit " in " nd " of the " ns " files they share, as in `" ex "`."
    if (A > B + H) why = why " After is more than before plus harness alone, " (B + H) "."
    else if (A < B || A < H) why = why " After is less than " (A < B ? "before" : "harness alone") "."
    return why == "" ? "" : "before " B " of " TB ", harness alone " H " of " TH ", after " A " of " TA "." why
  }
'
# No stakes.md means no risk modules, as the watch's --bounds runs may find.
risk=$({ awk '/^---/ { exit } /^RISK:/ { sub(/^RISK:[[:space:]]*/, ""); print; exit }' "$F/recon/stakes.md" 2>/dev/null || true; } |
  tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' | sed '/^$/d')
notests=0
[[ -f $g/before.tsv ]] || notests=1

# The faults the measure watch still holds open (watch.py, testFramer-6w8.24),
# one line each, for the fault ids $1 matches. Each measure names the faults
# that broke it beside its numbers. In smoke run cc-smoke-1 wrap printed a
# bare "not measured" after the per-merge preflight failed at T+41. A
# coverage:bounds fault isn't listed, since this script says its why itself.
faults() {
  local w=$F/logs/watch/faults.tsv
  [[ -s $w ]] || return 0
  # shellcheck disable=SC2016 # backticks are markdown, not expansion
  awk -F'\t' -v re="$1" '!/^#/ && NF >= 5 && ($5 == "open" || $5 == "blocked") && $2 ~ re && $2 !~ /^coverage:bounds:/ {
    d = $4; if (d !~ /\.$/) d = d "."
    printf "Measure fault `%s` (%s): %s\n", $2, $5, d }' "$w"
}

# Harness-alone coverage is the union of the per-test covers (covunion.py).
# A test with no report leaves it, and so after, a lower bound.
missing=''
[[ ! -s $g/harness.missing ]] || missing=$(grep -v '^[[:space:]]*$' "$g/harness.missing" || true)
RISK="$risk" NOTESTS=$notests MISSING="$missing" FAULTS="$(faults '^(coverage|harness):')" BOUNDS=$BOUNDS awk -F'\t' "$bounds_awk"'
  function under(f, p) { return f == p || (p ~ /\/$/ && index(f, p) == 1) }
  function pct(a, b) { return sprintf("%.1f", b ? 100 * a / b : 0) }
  function signed(n) { return (n >= 0 ? "+" : "") n }
  BEGIN { nr = split(ENVIRON["RISK"], rp, "\n") }
  function pts(a, b, s) { return sprintf("%+.1f", s ? 100 * (a - b) / s : 0) }
  /^#/ || NF < 3 { next }
  {
    run = (FILENAME == ARGV[1] ? "b" : FILENAME == ARGV[2] ? "h" : "a")
    cov[run, $1] = $2; cnt[run, $1] = $3
    if (run != "a") { miss[run, $1] = $4; has[run, $1] = 1 } else hasa = 1
    if (run == "h") hh++
    if (!($1 in st) || $3 > st[$1]) st[$1] = $3
    if (!($1 in seen)) { seen[$1] = 1; files[++n] = $1 }
  }
  function expand(r, set,   m, i, x, j) {
    m = split(r, x, ",")
    for (i = 1; i <= m; i++) { split(x[i], y, "-"); if (y[2] == "") y[2] = y[1]; for (j = y[1] + 0; j <= y[2] + 0; j++) set[j] = 1 }
  }
  # No combined.tsv: a line is missed after only when every run that
  # measured the file missed it. A run with no row for the file missed all.
  function after(f,   mb, mh, j, c) {
    if (!has["b", f]) return cov["h", f]
    if (!has["h", f]) return cov["b", f]
    delete mb; delete mh; expand(miss["b", f], mb); expand(miss["h", f], mh)
    c = 0; for (j in mb) if (j in mh) c++
    return st[f] - c
  }
  END {
    for (i = 1; i <= n; i++) { f = files[i]; if (!hasa) cov["a", f] = after(f) }
    for (i = 1; i <= n; i++) { f = files[i]; S += st[f]; B += cov["b", f]; H += cov["h", f]; A += cov["a", f]
      TB += tally("b", f); TH += tally("h", f); TA += hasa ? tally("a", f) : st[f] }
    nm = split(ENVIRON["MISSING"], mt, "\n")
    none = !hh; lo = (nm || none) ? "at least " : ""
    bad = none ? "" : bounds("lines", B, TB, H, TH, A, TA)
    if (ENVIRON["BOUNDS"] != "") { if (bad != "") print "lines\t" bad; exit }
    print "# Coverage gain"
    print ""
    if (bad != "") {
      print "The harness'"'"'s gain isn'"'"'t measured, since the line numbers can'"'"'t all hold: " bad
      if (ENVIRON["FAULTS"] != "") { print ""; print ENVIRON["FAULTS"] }
      print ""
      print "| Run | Lines | Percent |"
      print "|---|---|---|"
      print "| Before: the SUT'"'"'s own tests | not measured | not measured |"
      print "| Harness alone | not measured | not measured |"
      print "| After: both | not measured | not measured |"
      print "| Gain | not measured | not measured |"
      if (nr == 0) exit
      print ""
      print "## Per risk module"
      print ""
      print "| Module | Before | Harness alone | After | Gain |"
      print "|---|---|---|---|---|"
      for (r = 1; r <= nr; r++) print "| `" rp[r] "` | not measured | not measured | not measured | not measured |"
      exit
    }
    # No harness row means nothing was measured, so harness alone and the
    # gain are not measured, never 0. auto-scala-1 read "at least +0" from
    # zero reports (testFramer-own.228). In smoke run cc-smoke-2 the trace
    # listed no harness test, so harness.missing was empty too, and gain.md
    # said 0 of 2006 with 18 test beads merged (testFramer-6w8.27).
    ids = ""; for (i = 1; i <= nm; i++) ids = ids (i > 1 ? ", " : "") "`" mt[i] "`"
    if (none && nm) {
      print "The harness'"'"'s gain isn'"'"'t measured: none of " nm " harness test" (nm == 1 ? " has" : "s has") " a coverage report (.framer/gain/harness.missing): " ids ". Before is " pct(B, S) "%, so after is at least that."
    } else if (none) {
      print "The harness'"'"'s gain isn'"'"'t measured: .framer/gain/harness.tsv has no row, and no harness test was traced to cover. Before is " pct(B, S) "%, so after is at least that."
    } else {
      print "The harness adds " lo (A - B) " lines, " pts(A, B, S) " points: " pct(B, S) "% before, " lo pct(A, S) "% after."
      if (nm) {
        print ""
        print "Harness alone and after are lower bounds: " nm " harness test" (nm == 1 ? " has" : "s have") " no coverage report (.framer/gain/harness.missing): " ids "."
      }
    }
    if (ENVIRON["FAULTS"] != "") { print ""; print ENVIRON["FAULTS"] }
    print ""
    print "| Run | Lines | Percent |"
    print "|---|---|---|"
    print "| Before: the SUT'"'"'s own tests | " B " of " S (ENVIRON["NOTESTS"] == 1 ? ", no tests" : "") " | " pct(B, S) "% |"
    if (none) print "| Harness alone | not measured | not measured |"
    else print "| Harness alone | " lo H " of " S " | " lo pct(H, S) "% |"
    print "| After: both | " lo A " of " S " | " lo pct(A, S) "% |"
    if (none) print "| Gain | not measured | not measured |"
    else print "| Gain | " lo signed(A - B) " lines | " lo pts(A, B, S) " points |"
    if (nr == 0) exit
    print ""
    print "## Per risk module"
    print ""
    print "| Module | Before | Harness alone | After | Gain |"
    print "|---|---|---|---|---|"
    for (r = 1; r <= nr; r++) {
      s = b = h = a = 0
      for (i = 1; i <= n; i++) if (under(files[i], rp[r])) { f = files[i]; s += st[f]; b += cov["b", f]; h += cov["h", f]; a += cov["a", f] }
      if (none) print "| `" rp[r] "` | " b " of " s ", " pct(b, s) "% | not measured | at least " a ", " pct(a, s) "% | not measured |"
      else print "| `" rp[r] "` | " b " of " s ", " pct(b, s) "% | " lo h ", " pct(h, s) "% | " lo a ", " pct(a, s) "% | " lo signed(a - b) " |"
    }
  }' "$before" "$harness" "$combined"

# Branches, from columns 5 to 7 (covered, total, missing as from>to) when
# the runs measured them. Without combined.tsv, a branch is missed after
# only when every run that measured the file missed it. Before's come from
# before-branches.tsv when covunion.py put them on harness.tsv's slots.
if [[ -z $BOUNDS ]]; then
  echo
  echo "## Branches"
  echo
fi
NOTESTS=$notests MISSING="$missing" BOUNDS=$BOUNDS SLOTS=$slots awk -F'\t' "$bounds_awk"'
  function pct(a, b) { return sprintf("%.1f", b ? 100 * a / b : 0) }
  /^#/ || NF < 3 { next }
  {
    run = (FILENAME == ARGV[1] ? "b" : FILENAME == ARGV[2] ? "h" : "a")
    if (run == "h") hrow = 1
    if (NF < 6) next
    has[run] = 1; hf[run, $1] = 1; cov[run, $1] = $5; miss[run, $1] = $7; cnt[run, $1] = $6
    if (!($1 in tot) || $6 > tot[$1]) tot[$1] = $6
    if (!($1 in seen)) { seen[$1] = 1; files[++n] = $1 }
  }
  function after(f,   mb, mh, x, i, k, c) {
    if (!hf["b", f]) return cov["h", f]
    if (!hf["h", f]) return cov["b", f]
    delete mb; k = split(miss["b", f], x, ","); for (i = 1; i <= k; i++) if (x[i] != "") mb[x[i]] = 1
    c = 0; k = split(miss["h", f], x, ","); for (i = 1; i <= k; i++) if (x[i] in mb) c++
    return tot[f] - c
  }
  END {
    lo = ENVIRON["MISSING"] != "" ? "at least " : ""
    q = ENVIRON["BOUNDS"] != ""
    if (lo && !hrow) { if (!q) print "Branches: harness alone isn'"'"'t measured, since no harness test has a coverage report."; exit }
    if (!has["h"]) { if (!q) print "No branch data: the coverage runs measured lines only."; exit }
    for (i = 1; i <= n; i++) { f = files[i]; T += tot[f]; B += cov["b", f]; H += cov["h", f]; A += (has["a"] ? cov["a", f] : after(f))
      TB += tally("b", f); TH += tally("h", f); TA += has["a"] ? tally("a", f) : tot[f] }
    nob = !has["b"] && ENVIRON["NOTESTS"] != 1
    bad = nob ? "" : bounds("branches", B, TB, H, TH, A, TA)
    if (q) { if (bad != "") print "branches\t" bad; exit }
    if (bad != "") {
      print "Branches: not measured, since the numbers can'"'"'t all hold: " bad
      print ""
      print "| Run | Branches | Percent |"
      print "|---|---|---|"
      print "| Before: the SUT'"'"'s own tests | not measured | not measured |"
      print "| Harness alone | not measured | not measured |"
      print "| After: both | not measured | not measured |"
      print "| Gain | not measured | not measured |"
      exit
    }
    if (nob) print "Branches: not measured before. Harness alone " pct(H, T) "%."
    else print "Branches: " pct(B, T) "% before, " lo pct(A, T) "% after, " lo sprintf("%+.1f", T ? 100 * (A - B) / T : 0) " points."
    print ""
    print "| Run | Branches | Percent |"
    print "|---|---|---|"
    if (nob) print "| Before: the SUT'"'"'s own tests | not measured | not measured |"
    else print "| Before: the SUT'"'"'s own tests | " B " of " T " | " pct(B, T) "% |"
    print "| Harness alone | " lo H " of " T " | " lo pct(H, T) "% |"
    if (!nob || has["a"]) print "| After: both | " lo A " of " T " | " lo pct(A, T) "% |"
    if (!nob) print "| Gain | " lo (A - B >= 0 ? "+" : "") (A - B) " branches | " lo sprintf("%+.1f", T ? 100 * (A - B) / T : 0) " points |"
    if (ENVIRON["SLOTS"] != "") { print ""; print "Node numbers a branch by its place in each run'"'"'s list, so these count slots per line, one set for all three runs (covunion.py). Where runs took different branches on one line, after counts the most one run took." }
  }' "$bbr" "$harness" "$combined"
[[ -z $BOUNDS ]] || exit 0

# The tests a mutation run left out, which lower the after score with no
# sign in the numbers. In run 10's replay one stale test failed merge 7's
# baseline, the only Android export test stayed out of every later job and
# the wrap, and android_handler read 1.7% (testFramer-own.196). mutinc.sh
# logs each job's deselects to inc/deselects.tsv. Frank's picks and the
# slow-test list reach every run through sut-env.sh.
# One line of ids, each in backticks, comma separated.
# shellcheck disable=SC2016 # backticks are markdown, not expansion
ticks() { awk 'NF { printf "%s`%s`", (n++ ? ", " : ""), $0 }'; }
left_out() {
  local d=$F/logs/mutation/inc/deselects.tsv picks='' slow='' blind='' n layers
  echo
  echo "### Tests the mutation runs left out"
  echo
  [[ ! -s $F/deselect.txt ]] || picks=$(grep -v '^[[:space:]]*$' "$F/deselect.txt" | sort -u || true)
  [[ ! -s $F/slow.txt ]] || slow=$(grep '^harness/' "$F/slow.txt" | sort -u || true)
  # Tests in a layer the mutation tool can't run, from the last preflight
  # (mutinc.sh, testFramer-own.227).
  [[ ! -s $F/logs/mutation/inc/blind.tsv ]] || blind=$(awk -F'\t' 'NF >= 3' "$F/logs/mutation/inc/blind.tsv")
  if [[ ! -s $d && -z $picks && -z $slow && -z $blind ]]; then
    echo "No harness test was left out of a mutation run."
    return 0
  fi
  if [[ -s $d ]]; then
    awk -F'\t' '
      NF < 3 { next }
      !($3 in seen) { seen[$3] = 1; ids[++n] = $3; why[$3] = $4 }
      { w = ($2 == "wrap") ? "wrap" : $1; if (!(($3, w) in got)) { got[$3, w] = 1; if (w == "wrap") wr[$3] = 1; else ks[$3] = ks[$3] (ks[$3] == "" ? "" : ", ") w; nk[$3] += (w != "wrap") } }
      END {
        print "The mutation runs left out " n " harness test" (n == 1 ? "" : "s") " after " (n == 1 ? "it" : "each") " broke a run" "\x27" "s clean baseline, so the after score ran without " (n == 1 ? "it" : "them") " and reads low."
        print ""
        print "| Test | Left out by | Reason |"
        print "|---|---|---|"
        for (i = 1; i <= n; i++) {
          t = ids[i]; by = ""
          if (nk[t]) by = (nk[t] == 1 ? "the job at merge " : "the jobs at merges ") ks[t]
          if (t in wr) by = by (by == "" ? "" : ", ") "wrap"
          r = why[t]; gsub(/\|/, "/", r)
          print "| `" t "` | " by " | " r " |"
        }
      }' "$d"
  fi
  if [[ -n $picks ]]; then
    n=$(grep -c . <<< "$picks")
    [[ ! -s $d ]] || echo
    echo "$n $([[ -s $d ]] && echo more || echo test) $([[ $n -eq 1 ]] && echo is || echo are) a deselect pick in .framer/deselect.txt: $(ticks <<< "$picks")."
  fi
  if [[ -n $slow ]]; then
    n=$(grep -c . <<< "$slow")
    echo
    echo "$n harness test$([[ $n -eq 1 ]] || echo s) over the slow-test cap ran in no mutation run: $(ticks <<< "$slow")."
  fi
  if [[ -n $blind ]]; then
    n=$(grep -c . <<< "$blind")
    layers=$(cut -f3 <<< "$blind" | sort -u)
    [[ ! -s $d && -z $picks && -z $slow ]] || echo
    echo "$n harness test$([[ $n -eq 1 ]] || echo s) ran in no mutation run, since the mutation tool can't run layer$([[ $(grep -c . <<< "$layers") -eq 1 ]] || echo s) $(paste -sd, <<< "$layers" | sed 's/,/, /g'): $(cut -f1,2 <<< "$blind" | sed 's/\t/::/' | ticks). A live mutant $([[ $n -eq 1 ]] && echo it reaches || echo one of them reaches) counts in the after score's range, not as survived."
  fi
}

# The risk modules and SUT tests recon's mutation run left out
# (testFramer-own.245, own.248), from logs/mutation/left-out.tsv: path, kind,
# reason. A module that renders output, or whose mutant generation passed its
# cap or died, has no mutant in either score, so it's not measured, never 0.
# In run demo-qs-1 reports.py's generation took the whole lane.
not_measured() {
  local lo=$F/logs/mutation/left-out.tsv mods tests
  [[ -s $lo ]] || return 0
  mods=$(awk -F'\t' '$2 == "render" || $2 == "gen" { r = $3; sub(/^not measured, /, "", r); printf "%s`%s` (%s)", (n++ ? ", " : ""), $1, r }' "$lo")
  tests=$(awk -F'\t' '$2 == "test" { print $1 }' "$lo")
  if [[ -n $mods ]]; then
    echo
    echo "Not measured by mutation, with no mutant in either score: $mods."
  fi
  if [[ -n $tests ]]; then
    echo
    echo "The SUT's own run left out the tests that exercise only rendering, so the before score ran without $(grep -c . <<< "$tests") test file$([[ $(grep -c . <<< "$tests") -eq 1 ]] || echo s): $(ticks <<< "$tests")."
  fi
}

# One line of survivor classes for the newest survivors file.
survivors_line() {
  local f=$g/survivors-after.tsv when="after the harness"
  [[ -s $f ]] || { f=$g/survivors-before.tsv when="before the harness"; }
  [[ -s $f ]] || return 0
  echo
  echo "Survivors $when: $(bash "$(dirname "${BASH_SOURCE[0]}")/../framer-recon/mutants.sh" classes "$f"), in \`gain/${f##*/}\`."
}

echo
echo "## Mutation on the risk modules"
echo
mf=$(faults '^(mutation|harness):')
[[ -z $mf ]] || printf '%s\n\n' "$mf"
if [[ ! -s $g/mutants-before.tsv ]]; then
  echo "No mutation baseline: no recon mutation run finished."
  not_measured
  exit 0
fi
# The after phase's own rows say which mutants it ran. One that it never
# reached stays out of both scores (testFramer-own.142). In run 8 it ran
# 3278 of 5781 and gain.md had counted the other 2503 as survivors.
# mutants-after.tsv alone, with no mutants-harness.tsv, is an older run's.
ran=$g/mutants-harness.tsv
[[ -s $ran ]] || ran=$g/mutants-after.tsv
surv=()
for x in survivors-before.tsv survivors-after.tsv; do [[ ! -f $g/$x ]] || surv+=("$g/$x"); done
mu=$(dirname "${BASH_SOURCE[0]}")/../framer-recon/mutants.py
# How many mutants recon made (logs/mutation/catalog.tsv) and how many its
# before run ran (mutants-before.tsv). In run demo-qs-1 the 10 minute budget
# ran 1620 of 3074, and "Over all 1607" read as the whole package. The
# wording names each count as canon.py does (testFramer-1mq.14): made, ran,
# didn't run, left out, scored.
cat=$F/logs/mutation/catalog.tsv
GEN='' REACH=''
if [[ -s $cat ]]; then
  GEN=$(awk -F'\t' '!/^#/ && NF >= 2 { n++ } END { print n + 0 }' "$cat")
  REACH=$(awk -F'\t' '!/^#/ && NF >= 4 { n++ } END { print n + 0 }' "$g/mutants-before.tsv")
fi
export GEN REACH
reach_awk='function reach(s,   g, r, x, head) { g = ENVIRON["GEN"] + 0; r = ENVIRON["REACH"] + 0; if (!g) return
  x = r - s
  if (r < g) head = "Recon made " g " mutant" (g == 1 ? "" : "s") ". " r " ran before its time ran out and " g - r " didn'"'"'t run, so no score counts those. "
  else head = "Recon made " g " mutant" (g == 1 ? "" : "s") ". " (g == 1 ? "It ran. " : "All of them ran. ")
  if (x > 0) print head "Of the " r " run, " x " " (x == 1 ? "is" : "are") " left out as equivalent or wording-only, so " s " are scored."
  else print head "All " s " run are scored."
  print "" }
'
# A per-merge mutation run that failed leaves an after score that isn't the
# harness's. Run 9's said 793 killed against 792 before, while the gate's
# kill checks had verified 31 (testFramer-own.161). mutinc.sh names the
# failure in inc/broken until a run works.
broke=''
[[ ! -f $F/logs/mutation/inc/broken ]] || broke=$(sed -n 's/^[0-9]* mutation: //p' "$F/logs/mutation/inc/broken" | tail -n 1)
if [[ -n $broke ]]; then
  echo "After: FAILED. The per-merge mutation run broke, so this gives no after score: $broke."
  echo
  ran=''
fi
# With a per-merge copy, the after rows are final only once wrap's mutation
# run ends. mutinc.sh wrap writes inc/wrap.done then, and rewrites gain.md.
# Run 11's gain.md was written 5 minutes before that run began
# (testFramer-own.207).
inc=$F/logs/mutation/inc
pending=''
if [[ -z $broke && -f $inc/tool.env ]] && [[ -e $inc/wrap.stop || ! -e $inc/wrap.done ]]; then
  pending=1 ran=''
fi
if [[ ! -s $ran ]]; then
  python3 "$mu" compare "$g/mutants-before.tsv" "$g/mutants-before.tsv" --root "$(dirname "$F")" "${surv[@]}" | awk -F'\t' -v broke="${broke:+1}" -v pending="$pending" "$reach_awk"'
    function pct(a, b) { return sprintf("%.1f%%", b ? 100 * a / b : 0) }
    $1 == "all" { reach($2); printf "Mutation before: %d of %d killed, %s. After: %s.", $3, $2, pct($3, $2), (broke ? "FAILED" : pending ? "pending. Wrap'"'"'s mutation run (mutinc.sh wrap) hasn'"'"'t finished, so this gives no after score yet. It rewrites gain.md when it ends" : "not run")
      if ($7) printf " Meaningful only: %d of %d, %s.", $8, $7, pct($8, $7)
      if ($6) printf " %d equivalent or wording-only left out.", $6
      print "" }'
  survivors_line
  not_measured
  [[ -z $broke ]] || left_out
  exit 0
fi
# Only a mutant the after phase ran counts. mutinc.sh's not-reached rows
# carry the before status of a mutant no merged test ran, by coverage, and
# a live mutant in inc/partial.tsv ran with a merged test left out. Run 11
# counted 3,888 not-reached rows as run and said "0 of 6729 sampled weren't
# run after".
notrun() { python3 "$mu" compare "$g/mutants-before.tsv" "$1" --root "$(dirname "$F")" "${surv[@]}" | awk -F'\t' '$1 == "all" { print $5 }'; }
nopart=$(mktemp) && tmp+=("$nopart")
measured=$(mktemp) && tmp+=("$measured")
awk -F'\t' 'FILENAME == ARGV[1] { p[$1] = 1; next } /^#/ || NF < 4 { print; next } ($1 in p) && $4 !~ /^(killed|timeout|segfault)$/ { next } { print }' \
  "$([[ -f $inc/partial.tsv ]] && echo "$inc/partial.tsv" || echo /dev/null)" "$ran" > "$nopart"
awk -F'\t' '$4 == "not-reached" { next } { print }' "$nopart" > "$measured"
c_all=$(notrun "$ran") c_np=$(notrun "$nopart") c_m=$(notrun "$measured")
# The whole-SUT score (testFramer-a8z). A mutant on code no merged test
# runs is measured: neither the SUT's own tests nor the harness reach it, so
# it survives. Only a mutant run with a test left out, one never run after,
# one a test the mutation tool can't run reaches, or one whose result came
# before a later merge reached it is unknown, so
# the score is a range. In the run 12 roll-forward the reached-code rate
# read 58.6% while the whole score was 23.5% to 28.7%.
whole=$(python3 "$mu" compare "$g/mutants-before.tsv" "$nopart" --root "$(dirname "$F")" "${surv[@]}" | awk -F'\t' '$1 == "all" { print $2, $3, $4 }')
stale=0 blind=0
if [[ -f $inc/tool.env ]]; then
  due=$(mktemp) && tmp+=("$due")
  bash "$(dirname "${BASH_SOURCE[0]}")/../framer-recon/mutinc.sh" due "$ROOT" > "$due" 2>/dev/null
  stale=$(awk -F'\t' 'FILENAME == ARGV[1] { d[$1] = 1; next } ($1 in d) && $4 !~ /^(killed|timeout|segfault|not-reached)$/ { n++ } END { print n + 0 }' "$due" "$measured")
  # A live mutant a merge reached whose tests include one the mutation tool
  # can't run (inc/blind.tsv) survived without that test, so it's unknown
  # too (testFramer-own.227). One still due counts once, as stale.
  if [[ -s $inc/blind.tsv ]]; then
    bids=$(mktemp) && tmp+=("$bids")
    python3 "$(dirname "${BASH_SOURCE[0]}")/../framer-recon/mutfuncs.py" blind "$ROOT" > "$bids" 2>/dev/null
    blind=$(awk -F'\t' 'FILENAME == ARGV[1] { d[$1] = 1; next } FILENAME == ARGV[2] { b[$1] = 1; next } ($1 in b) && !($1 in d) && $4 !~ /^(killed|timeout|segfault|not-reached)$/ { n++ } END { print n + 0 }' "$due" "$bids" "$measured")
  fi
fi
ran=$measured
python3 "$mu" compare "$g/mutants-before.tsv" "$ran" --root "$(dirname "$F")" "${surv[@]}" |
  WHOLE="$whole" STALE="$stale" BLIND="$blind" NOREACH=$(( c_m - c_np )) PART=$(( c_np - c_all )) NEVER=$c_all RISK="$risk" awk -F'\t' "$reach_awk"'
  function under(f, p) { return f == p || (p ~ /\/$/ && index(f, p) == 1) }
  function pct(a, b) { return sprintf("%.1f%%", b ? 100 * a / b : 0) }
  function line(name, t, kb, ka) { print "| " name " | " t " | " kb ", " pct(kb, t) " | " ka ", " pct(ka, t) " | +" (ka - kb) " |" }
  BEGIN { nr = split(ENVIRON["RISK"], rp, "\n") }
  /^#/ || NF < 9 { next }
  $1 == "all" { split($0, all, "\t"); next }
  { f[++n] = $1; both[$1] = $2; kb[$1] = $3; ka[$1] = $4 }
  END {
    sampled = all[2] + all[5] + all[6]
    nreach = ENVIRON["NOREACH"] + 0; np = ENVIRON["PART"] + 0; nv = ENVIRON["NEVER"] + 0; st = ENVIRON["STALE"] + 0; bl = ENVIRON["BLIND"] + 0
    split(ENVIRON["WHOLE"], w, " ")
    u = np + nv + st + bl; d = w[1] + np + nv
    after = u ? w[3] " to " (w[3] + u) " killed, " pct(w[3], d) " to " pct(w[3] + u, d) : w[3] " killed, " pct(w[3], d)
    reach(d)
    print "Over all " d " scored mutants: before " w[2] " killed, " pct(w[2], d) ". After " after "." (all[6] && !(ENVIRON["GEN"] + 0) ? " " all[6] " equivalent or wording-only left out." : "")
    if (u) {
      parts = ""
      if (nv) parts = nv (nv == 1 ? " was" : " were") " due but never ran after"
      if (np) parts = parts (parts ? ", " : "") np " ran while a merged test was left out"
      if (st) parts = parts (parts ? ", " : "") st " " (st == 1 ? "has a result" : "have results") " from before a later merge reached " (st == 1 ? "it" : "them")
      if (bl) parts = parts (parts ? ", " : "") bl " survived without a merged test that reaches " (bl == 1 ? "it" : "them") ", one the mutation tool can'"'"'t run"
      print "The range is what isn'"'"'t known yet: " parts ". Each could still die."
    }
    if (nreach) print nreach (nreach == 1 ? " sits" : " sit") " on code no merged test runs, by coverage, so " (nreach == 1 ? "it counts" : "they count") " as survived. That'"'"'s the line coverage gap, not missing data."
    print ""
    # Only when its base differs from the whole score, else it repeats it (testFramer-1mq.14).
    if (all[2] != d) {
      print "Where the harness runs: " all[4] " of " all[2] " killed, " pct(all[4], all[2]) ", against " all[3] " before, " pct(all[3], all[2]) ". This is the harness'"'"'s strength on the code it reaches, not the whole score."
      print ""
    }
    print "| Module | Run in both | Killed before | Killed after | Newly killed |"
    print "|---|---|---|---|---|"
    for (r = 1; r <= nr; r++) {
      t = b = a = 0
      for (i = 1; i <= n; i++) if (under(f[i], rp[r])) { t += both[f[i]]; b += kb[f[i]]; a += ka[f[i]] }
      if (t) line("`" rp[r] "`", t, b, a)
    }
    # Files outside RISK came from the hotspots (mutants.sh targets).
    for (i = 1; i <= n; i++) {
      inrisk = 0
      for (r = 1; r <= nr; r++) if (under(f[i], rp[r])) inrisk = 1
      if (!inrisk && both[f[i]]) line("`" f[i] "` (hotspot)", both[f[i]], kb[f[i]], ka[f[i]])
    }
    line("All", all[2], all[3], all[4])
    if (all[7]) line("Meaningful only", all[7], all[8], all[9])
  }'

# The after phase can run past recon's mutants when its budget allows.
# Those have no before result, so the table leaves them out.
if [[ -s $g/mutants-harness.tsv ]]; then
  awk -F'\t' '
    function dead(s) { return s == "killed" || s == "timeout" || s == "segfault" }
    /^#/ || NF < 4 { next }
    FILENAME == ARGV[1] { seen[$1] = 1; next }
    !($1 in seen) { x++; k += dead($4) }
    END { if (x) { print ""; print "The after phase also ran " x " mutant" (x > 1 ? "s" : "") " recon didn'"'"'t reach. The harness killed " k + 0 " of them. They'"'"'re left out of the table, which compares the same mutants." } }' "$g/mutants-before.tsv" "$g/mutants-harness.tsv"
fi

survivors_line
not_measured
left_out

# Checked decisions (checked.py, testFramer-6ew.1): the decisions the tests
# run but never check, from .framer/checked/checked.json, which trace.sh
# wrap writes after the trace. Without it the section says not measured.
echo
python3 "$(dirname "${BASH_SOURCE[0]}")/checked.py" gain "$ROOT"

#!/usr/bin/env bash
# The tool-neutral half of the mutation run (framer-recon-mutation, and wrap).
# A results TSV has one row per sampled mutant:
#   id  file  line  status  mutation  [kind]
# file is from the working repo root. status is killed, timeout, survived,
# no-tests or another word the tool uses. kind is the operator class from
# mutants.py (boundary, logic, negate, return and arith are meaningful).
# Lines starting # are comments. line, kind, catalog, queue, triage and compare run
# mutants.py beside this file.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

usage() {
  cat >&2 <<'EOF'
usage: mutants.sh <command>
  sample N SEED      ids on stdin, prints N of them in input order, the same set for the same SEED
  spread N SEED [K]  like sample, but at most K (default 2) from each function, one from each first
  targets FRAMER EXT the risk files to mutate, best first: hotspot rank, then RISK order,
                     then the modules stakes.md or the cut names. MUTATION_SCOPE=all
                     adds every other .EXT source file under sut/. A .py file that renders
                     output leaves, with a row in logs/mutation/left-out.tsv
  score RESULTS [SURVIVORS]  per file and in all: sampled, killed (timeouts count), survived, no-tests, score.
                     SURVIVORS drops the likely-equivalent and wording-only ones and counts them
  compare BEFORE HARNESS [--root ROOT] [SURVIVORS ...]  per file: run in both, killed before, killed after, not run after, left out
  union BEFORE OTHER BEFORE's rows, killed where OTHER killed the same id, survived where only OTHER reached it
  hunkline DEFLINE   a mutmut show diff on stdin, prints the file line of the first changed line
  line ID SOURCE     the same, found in SOURCE under the mutant's own def and class
  kind OLD NEW       the operator class of a one-line change, then its short form
  catalog MUTANTS SOURCE REL  ids on stdin, prints id, REL, line, kind, change from mutmut's mutants/ copy
  queue SEED         catalog rows on stdin, in the order a time-budgeted run takes them
  size LEFT SECS DONE REMAINING  the next batch: what fits in LEFT seconds at SECS for DONE mutants
  rows CATALOG RAN   tool results on stdin, prints results rows for the ids in RAN
  notests CATALOG    results rows for every catalog mutant, each no-tests, for a SUT with no tests
  triage RESULTS ROOT  one row per survivor: id, file, line, change, class, equivalent, why
  classes SURVIVORS  counts triage's classes, as in `2 behavior, 1 wording-only`
EOF
  exit 2
}

# A hash of SEED and each id ranks the ids, so the draw needs no random
# source and gives the same set on any machine. awk takes the first N, not
# head, since head exits early and sort then dies of SIGPIPE under load.
cmd_sample() {
  [[ $# -eq 2 && $1 =~ ^[0-9]+$ ]] || usage
  awk -v seed="$2" '
    BEGIN { for (i = 32; i < 127; i++) ord[sprintf("%c", i)] = i }
    NF {
      s = seed ":" $0; h = 5381
      for (i = 1; i <= length(s); i++) h = (h * 33 + ord[substr(s, i, 1)]) % 2147483647
      printf "%010d\t%d\t%s\n", h, NR, $0
    }' | sort -k1,1 -k2,2n | awk -v n="$1" 'NR <= n' | sort -t$'\t' -k2,2n | cut -f3-
}

# The function is the id with its number cut off, so mutmut's
# m.x_stop__mutmut_3 and PIT's Foo.java:40:1 both group. Each function's
# ids are ranked by the same hash as sample. Every function's first pick
# comes before any second pick, so a sample spans as many functions as it
# can. On procrastinate, a 60-mutant sample of worker.py put 35 in
# Worker.__init__.
cmd_spread() {
  [[ ($# -eq 2 || $# -eq 3) && $1 =~ ^[0-9]+$ && ${3:-2} =~ ^[0-9]+$ ]] || usage
  awk -v seed="$2" '
    BEGIN { for (i = 32; i < 127; i++) ord[sprintf("%c", i)] = i }
    NF {
      s = seed ":" $0; h = 5381
      for (i = 1; i <= length(s); i++) h = (h * 33 + ord[substr(s, i, 1)]) % 2147483647
      g = $0; sub(/[^A-Za-z0-9]*[0-9]+$/, "", g)
      printf "%s\t%010d\t%d\t%s\n", g, h, NR, $0
    }' | sort -t$'\t' -k1,1 -k2,2 |
    awk -F'\t' -v OFS='\t' -v k="${3:-2}" '{ j = ($1 == g) ? j + 1 : 0; g = $1; if (j < k) print j, $2, $3, $4 }' |
    sort -t$'\t' -k1,1n -k2,2 | awk -v n="$1" 'NR <= n' | sort -t$'\t' -k3,3n | cut -f4-
}

# The files to mutate, best first. A RISK file ending in .EXT is itself. A
# RISK directory gives its MUTATION_DIR_FILES (default 2) best hotspots that
# end in .EXT, or its first such files in path order when none is a hotspot.
# Files run in hotspot rank, so the likeliest weak spot runs before the
# clock cuts the run. Files with no history signal follow in RISK order.
# The MUTATION_HOTSPOTS (default 2) top hotspots of .EXT with a fix commit
# are added when RISK leaves them out. Last come the modules stakes.md or
# the cut names (mutants.py named). With MUTATION_SCOPE=all, as an unclocked
# run sets (testFramer-1mq.2), every other .EXT file git tracks under sut/
# follows in path order, less tests, docs, examples and vendored code, by
# hotspots.sh's patterns. Each key comes from the environment, else from
# FRAMER/run.env, whose last value wins.
cmd_targets() {
  [[ $# -eq 2 ]] || usage
  local F=${1%/} ext=$2 root risk hs
  root=$(dirname "$F")
  risk=$(awk '/^---/ { exit } /^RISK:/ { sub(/^RISK:[[:space:]]*/, ""); print; exit }' "$F/recon/stakes.md" 2>/dev/null |
    tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' | sed '/^$/d')
  if [[ -z $risk ]]; then
    echo "mutants.sh: $F/recon/stakes.md has no RISK: line naming the risk modules" >&2
    exit 1
  fi
  hs=$F/recon/hotspots.tsv
  [[ -f $hs ]] || hs=/dev/null
  local r n=0 max hots scope tmp
  runkey() { { sed -n "s/^$1=\\([^[:space:]#]*\\).*/\\1/p" "$F/run.env" 2>/dev/null || true; } | tail -n 1; }
  max=${MUTATION_DIR_FILES:-$(runkey MUTATION_DIR_FILES)}
  hots=${MUTATION_HOTSPOTS:-$(runkey MUTATION_HOTSPOTS)}
  scope=${MUTATION_SCOPE:-$(runkey MUTATION_SCOPE)}
  max=${max:-2} hots=${hots:-2}
  tmp=$(mktemp)
  {
  while IFS= read -r r; do
    n=$((n + 1))
    if [[ $r == */ ]]; then
      local top
      top=$(awk -F'\t' -v d="$r" -v e=".$ext" -v max="$max" '!/^#/ && index($2, d) == 1 && substr($2, length($2) - length(e) + 1) == e && c++ < max { print $1 "\t" $2 }' "$hs")
      if [[ -n $top ]]; then
        printf '%s\n' "$top"
      else
        git -C "$root" ls-files -- "$r" 2> /dev/null | awk -v e=".$ext" -v max="$max" 'substr($0, length($0) - length(e) + 1) == e && c++ < max { print "-\t" $0 }'
      fi | awk -F'\t' -v OFS='\t' -v n="$n" '{ print ($1 == "-" ? 999999 : $1), n, NR, $2 }'
    elif [[ $r == *.$ext ]]; then
      awk -F'\t' -v OFS='\t' -v f="$r" -v n="$n" 'BEGIN { k = 999999 } !/^#/ && $2 == f { k = $1 } END { print k, n, 0, f }' "$hs"
    fi
  done <<< "$risk"
  # The top hotspots with a fix commit join even when RISK leaves them out.
  # Run 7's RISK line skipped __main__.py, 7 fixes and churn 71, the top hotspot.
  awk -F'\t' -v OFS='\t' -v e=".$ext" -v max="$hots" '!/^#/ && $3 > 0 && substr($2, length($2) - length(e) + 1) == e && c++ < max { print $1, 0, 0, $2 }' "$hs" |
    while IFS=$'\t' read -r a b c f; do [[ ! -f $root/$f ]] || printf '%s\t%s\t%s\t%s\n' "$a" "$b" "$c" "$f"; done
  } | sort -t$'\t' -k1,1n -k2,2n -k3,3n | cut -f4 | awk '!seen[$0]++' > "$tmp"
  # Then the modules stakes.md or the cut names (testFramer-own.194). Run
  # 10's RISK line held 4 modules, so ios_handler had no mutant, though
  # stakes.md ranked iOS 4th and the cut named it. The queue gives files
  # turns, so the time budget samples every one.
  python3 "$here/mutants.py" named "$F" "$ext" | { grep -vxF -f "$tmp" || true; } > "$tmp.named"
  cat "$tmp.named" >> "$tmp"
  rm -f "$tmp.named"
  if [[ $scope == all ]]; then
    git -C "$root" ls-files -- sut 2> /dev/null | awk -v e=".$ext" '
      BEGIN {
        TEST = "(^|/)(tests?|specs?|__tests__|testdata|fixtures)/|(^|/)(test_[^/]*|conftest\\.py)$|_test\\.[A-Za-z]+$|\\.(test|spec)\\.[A-Za-z]+$|(Test|Tests|Spec)\\.[A-Za-z]+$"
        SKIP = "(^|/)(docs?|examples?|demos?|samples?|vendor|third_party|node_modules|dist|build|site-packages)/"
      }
      substr($0, length($0) - length(e) + 1) == e && $0 !~ TEST && $0 !~ SKIP' | { grep -vxF -f "$tmp" || true; } > "$tmp.all"
    cat "$tmp.all" >> "$tmp"
    rm -f "$tmp.all"
  fi
  # A file that renders output leaves the targets (testFramer-own.245). In
  # run demo-qs-1 RISK named reports.py, the HTML tear sheet, for one date
  # helper. mutmut spent over 6 minutes on its mutants and never finished.
  # Charts and pages aren't the metric math the stakes name. Each one left
  # out gets a row in logs/mutation/left-out.tsv, which gain.md names. When
  # every target renders, the SUT is a rendering library and all stay.
  # MUTATION_RENDER=keep keeps them too.
  local render keep lo=$F/logs/mutation/left-out.tsv
  keep=${MUTATION_RENDER:-$(runkey MUTATION_RENDER)}
  render=''
  if [[ $ext == py && $keep != keep && -s $tmp ]]; then
    render=$(cd "$root" && mapfile -t fs < "$tmp" && python3 "$here/mutants.py" render . "${fs[@]}" 2> /dev/null) || render=''
    [[ $(grep -c . <<< "$render") -lt $(grep -c . "$tmp") ]] || render=''
  fi
  if [[ -d $F/logs/mutation || -n $render ]]; then
    mkdir -p "$F/logs/mutation"
    { awk -F'\t' '$2 != "render"' "$lo" 2> /dev/null || true
      [[ -z $render ]] || awk -F'\t' -v OFS='\t' 'NF >= 2 { print $1, "render", "renders output, " $2 }' <<< "$render"
    } > "$lo.tmp" && mv "$lo.tmp" "$lo"
  fi
  if [[ -n $render ]]; then
    awk -F'\t' 'NF >= 2 { print "mutants.sh: left out " $1 ": renders output, " $2 > "/dev/stderr" }' <<< "$render"
    cut -f1 <<< "$render" | { grep -vxF -f - "$tmp" || true; }
  else
    cat "$tmp"
  fi
  rm -f "$tmp"
}

# With SURVIVORS, a triaged survivors file, the likely-equivalent and
# wording-only ones leave the score and a left-out row counts them
# (testFramer-own.139). A compile-error or ignored mutant tested nothing,
# so it counts nowhere (testFramer-own.197).
cmd_score() {
  [[ $# -eq 1 || $# -eq 2 ]] || usage
  local surv=${2:-/dev/null}
  awk -F'\t' -v OFS='\t' -v cut="$#" '
    function row(name, t, k, s, n) { print name, t, k, s, n, sprintf("%.1f%%", t ? 100 * k / t : 0) }
    FILENAME == ARGV[1] { if ($1 !~ /^#/ && NF >= 6 && ($6 == "likely" || $5 == "wording-only")) out[$1] = 1; next }
    /^#/ || NF < 4 { next }
    $1 in out { O++; next }
    $4 == "compile-error" || $4 == "ignored" { next }
    {
      if (!($2 in tot)) order[++nf] = $2
      tot[$2]++; T++
      m = ($6 ~ /^(boundary|logic|negate|return|arith)$/); MT += m
      if ($4 == "killed" || $4 == "timeout" || $4 == "segfault") { kill[$2]++; K++; MK += m }
      else if ($4 == "survived") { surv[$2]++; S++; MS += m }
      else if ($4 == "no-tests") { none[$2]++; N++; MN += m }
    }
    END {
      print "file", "sampled", "killed", "survived", "no-tests", "score"
      for (i = 1; i <= nf; i++) { f = order[i]; row(f, tot[f], kill[f] + 0, surv[f] + 0, none[f] + 0) }
      row("all", T + 0, K + 0, S + 0, N + 0)
      row("meaningful", MT + 0, MK + 0, MS + 0, MN + 0)
      if (cut == 2) print "left-out", O + 0
    }' "$surv" "$1"
}

cmd_union() {
  [[ $# -eq 2 ]] || usage
  awk -F'\t' -v OFS='\t' '
    function dead(s) { return s == "killed" || s == "timeout" || s == "segfault" }
    NR == FNR { if ($1 !~ /^#/) o[$1] = $4; next }
    /^#/ || NF < 4 { next }
    {
      if (!dead($4) && dead(o[$1])) $4 = "killed"
      else if ($4 == "no-tests" && o[$1] == "survived") $4 = "survived"
      print
    }' "$2" "$1"
}

# mutmut 3 shows a diff of the mutated function, so its hunk numbers count
# from the first line of the function's text. That text holds any comment
# or blank line above the def, so when the def shows in the hunk, it anchors
# the count instead. Otherwise the def line plus the offset is a guess that
# runs long by those lines. `line` finds the text in the source instead.
cmd_hunkline() {
  [[ $# -eq 1 && $1 =~ ^[0-9]+$ ]] || usage
  awk -v def="$1" '
    /^@@ / && !h { split($2, a, ","); o = substr(a[1], 2) + 0; h = 1; d = 1; next }
    h && /^[-+]/ { print def + o - d; found = 1; exit }
    h { if ($0 ~ /^ [[:space:]]*(async[[:space:]]+)?def[[:space:]]/) d = o; o++ }
    END { if (!found) exit 1 }'
}

cmd_py() {
  python3 "$here/mutants.py" "$@"
}

# The next batch size: LEFT seconds at the rate the last batch measured
# (SECS for DONE mutants, at least a second), with a tenth kept spare.
cmd_size() {
  [[ $# -eq 4 && $1 =~ ^-?[0-9]+$ && $2 =~ ^[0-9]+$ && $3 =~ ^[0-9]+$ && $4 =~ ^[0-9]+$ ]] || usage
  awk -v left="$1" -v secs="$2" -v done="$3" -v rem="$4" 'BEGIN {
    if (secs < 1) secs = 1
    n = (left > 0 && done > 0) ? int(left * 0.9 * done / secs) : 0
    print (n > rem ? rem : n)
  }'
}

# Tool results on stdin, as mutmut results prints them (`    <id>: <status>`)
# or as id TAB status. Statuses lose their spaces, so `no tests` is no-tests.
cmd_rows() {
  [[ $# -eq 2 ]] || usage
  awk -F'\t' -v OFS='\t' '
    FILENAME == ARGV[1] { if ($1 !~ /^#/ && NF >= 5) { file[$1] = $2; line[$1] = $3; kind[$1] = $4; chg[$1] = $5 }; next }
    FILENAME == ARGV[2] { if (NF) ran[$1] = 1; next }
    {
      id = $1; st = $2
      if (NF < 2) { l = $0; sub(/^[[:space:]]+/, "", l); i = index(l, ": "); if (!i) next; id = substr(l, 1, i - 1); st = substr(l, i + 2) }
      gsub(/[[:space:]]+$/, "", st); gsub(/[[:space:]]+/, "-", st)
      if (!(id in ran) || !(id in file) || st == "not-checked") next
      print id, file[id], line[id], st, chg[id], kind[id]
    }' "$1" "$2" -
}

# A SUT with no tests kills no mutant. Every mutant gen made scores as
# no-tests, so the before score is 0 of all, never "no suite ran". In run
# demo-bp-pc the lane skipped, and the full-stop rule had no value
# (testFramer-qkr). The after phase reruns these ids against the harness.
cmd_notests() {
  [[ $# -eq 1 ]] || usage
  awk -F'\t' -v OFS='\t' '/^#/ || NF < 5 { next } { print $1, $2, $3, "no-tests", $5, $4 }' "$1"
}

cmd_classes() {
  [[ $# -eq 1 ]] || usage
  awk -F'\t' '
    /^#/ || NF < 6 { next }
    $6 == "likely" { e++; next }
    $5 == "behavior" { b++ } $5 == "documented-message" { d++ } $5 == "wording-only" { w++ }
    END { printf "%d behavior, %d documented message, %d wording-only, %d likely equivalent\n", b, d, w, e }' "$1"
}

[[ $# -ge 1 ]] || usage
cmd=$1
shift
case $cmd in
  sample) cmd_sample "$@" ;;
  spread) cmd_spread "$@" ;;
  targets) cmd_targets "$@" ;;
  score) cmd_score "$@" ;;
  union) cmd_union "$@" ;;
  hunkline) cmd_hunkline "$@" ;;
  line) [[ $# -eq 2 ]] || usage; cmd_py line "$@" ;;
  kind) [[ $# -eq 2 ]] || usage; cmd_py kind "$@" ;;
  catalog) [[ $# -eq 3 ]] || usage; cmd_py catalog "$@" ;;
  queue) [[ $# -eq 1 ]] || usage; cmd_py queue "$@" ;;
  triage) [[ $# -eq 2 ]] || usage; cmd_py triage "$@" ;;
  compare) [[ $# -ge 2 ]] || usage; cmd_py compare "$@" ;;
  size) cmd_size "$@" ;;
  rows) cmd_rows "$@" ;;
  notests) cmd_notests "$@" ;;
  classes) cmd_classes "$@" ;;
  *) usage ;;
esac

# Checks for replay expectations (replay/<env>/expect.tsv). replay.sh
# sources this in the restored working repo, with ROOT set, and runs each
# expectation's check. A check prints what it saw and returns 0 or 1. None
# passes on a missing file: no number from missing data.
# shellcheck shell=bash

FR=${ROOT:?}/.framer
INC=$FR/logs/mutation/inc

# say WHAT OK: print the reading and pass or fail on OK (0 or 1).
say() { echo "$1"; return "$2"; }

# The total line coverage after, from gain.md, within LO and HI percent.
cov_after_between() {
  local v
  v=$(sed -nE 's/^\| After: both \| [0-9]+ of [0-9]+ \| ([0-9.]+)% \|$/\1/p' "$FR/gain.md" 2>/dev/null | head -n 1)
  [[ -n $v ]] || { say "no After line in gain.md" 1; return; }
  say "line coverage after: $v%" "$(awk -v v="$v" -v lo="$1" -v hi="$2" 'BEGIN { print (v >= lo && v <= hi) ? 0 : 1 }')"
}

# A module's killed-after percent in gain.md's mutation section, at least
# PCT. The coverage table above it has rows for the same modules.
mut_module_ge() {
  local v
  v=$(awk -F' \\| ' -v m="$1" '/^## / { on = ($0 ~ /^## Mutation/) } on && index($1, m) && NF >= 4 { split($4, a, ", "); sub(/%.*/, "", a[2]); print a[2]; exit }' "$FR/gain.md" 2>/dev/null)
  [[ -n $v ]] || { say "no mutation row for $1 in gain.md" 1; return; }
  say "$1 killed after: $v%" "$(awk -v v="$v" -v p="$2" 'BEGIN { print (v >= p) ? 0 : 1 }')"
}

# gain.md gives an after mutation score, not pending, FAILED or not run.
gain_has_after_score() {
  local l
  l=$(grep -m1 -E '^(Over all [0-9]+ meaningful mutants|Mutation before: )' "$FR/gain.md" 2>/dev/null)
  [[ -n $l ]] || { say "gain.md has no mutation line" 1; return; }
  [[ $l == "Over all"* ]]; say "$l" $?
}

# gain.md was written after the per-merge copy's wrap run ended.
gain_after_wrap_mutation() {
  [[ -f $INC/wrap.done ]] || { say "no inc/wrap.done, so wrap's mutation run never ended" 1; return; }
  [[ -f $FR/gain.md ]] || { say "no gain.md" 1; return; }
  local g w
  g=$(stat -c %Y "$FR/gain.md") w=$(cat "$INC/wrap.done")
  say "gain.md at $g, wrap's mutation run ended at $w" "$(( g >= w ? 0 : 1 ))"
}

# The verdict in harness/trace.tsv for the test named TEST (exact name).
trace_verdict_is() {
  local v
  v=$(awk -F'\t' -v t="$1" 'NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next } $c["test"] == t { print $c["verdict"]; exit }' "$ROOT/harness/trace.tsv" 2>/dev/null)
  [[ -n $v ]] || { say "no trace row for $1" 1; return; }
  [[ $v == "$2" ]]; say "$1: $v" $?
}

# The test named TEST has at least N unique kills in harness/trace.tsv.
trace_unique_ge() {
  local v
  v=$(awk -F'\t' -v t="$1" 'NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next } $c["test"] == t { print $c["unique_kills"]; exit }' "$ROOT/harness/trace.tsv" 2>/dev/null)
  [[ $v =~ ^[0-9]+$ ]] || { say "no unique kill count for $1 (got '${v:-nothing}')" 1; return; }
  say "$1: $v unique kills" "$(( v >= $2 ? 0 : 1 ))"
}

# No test id matching PATTERN is deselected anywhere the mutation runs. In
# a replay, a deselects.tsv row counts only when its run began after the
# restore: older rows are the source run's history, made by its rig.
never_deselected() {
  local hits since=0
  since=$(sed -n 's/^REPLAY_START=//p' "$FR/replay.env" 2>/dev/null)
  hits=$({ cat "$FR/deselect.txt" "$FR/logs/mutation/deselect.txt" 2>/dev/null
    awk -F'\t' -v s="${since:-0}" '{ e = 0; if (match($0, /run-[0-9]+-/)) e = substr($0, RSTART + 4, RLENGTH - 5) + 0 } e == 0 || e >= s' "$INC/deselects.tsv" 2>/dev/null
  } | grep -E -- "$1" | head -n 3)
  [[ -z $hits ]]; say "${hits:-nothing matching $1 deselected}" $?
}

# Every deselected test names a reason: a pick in picks.md or slow.txt.
deselects_have_reasons() {
  local t bad=''
  while IFS= read -r t; do
    [[ -n $t ]] || continue
    grep -qF -- "$t" "$FR/picks.md" "$FR/slow.txt" 2>/dev/null || bad+=" $t"
  done < <(cat "$FR/deselect.txt" 2>/dev/null)
  [[ -z $bad ]]; say "${bad:+deselected with no reason:$bad}${bad:-each deselect has a reason}" $?
}

# The per-merge copy's preflight passed and the job didn't fail.
mutinc_preflight_passed() {
  [[ -f $INC/preflight.ok ]] || { say "no inc/preflight.ok: $(sed -n 's/^[0-9]* mutation: //p' "$INC/broken" 2>/dev/null | tail -n 1)" 1; return; }
  say "preflight passed" 0
}

# mutinc.sh status shows no FAILED and at least N after-queue mutants run.
mutinc_ran_ge() {
  local s n
  s=$(bash "$ROOT/.claude/skills/framer-recon/mutinc.sh" status "$ROOT" 2>&1)
  n=$(sed -nE 's/.*merges processed, ([0-9]+) of .*/\1/p' <<< "$s")
  [[ $s != *FAILED* && ${n:-0} -ge $1 ]]; say "$s" $?
}

# The newest merge job's log has no hand-fix symptom: no "Is a directory",
# no ENFILE, no collection error.
mutinc_job_clean() {
  local bad
  bad=$(grep -E 'Is a directory|Too many open files|ERROR collecting|errors during collection' "$INC/job.log" 2>/dev/null | tail -n 3)
  [[ -z $bad ]]; say "${bad:-job.log clean}" $?
}

# FILE (under ROOT) has a line matching REGEX.
# The Explore tree marks each named measure as measured. Run 7's viewer
# showed every test's lines and kills as not measured yet.
explore_measured() {
  local f=$FR/viewer/explore/tree.json miss
  [[ -f $f ]] || { say "no $f" 1; return; }
  miss=$(python3 -c 'import json, sys; m = json.load(open(sys.argv[1])).get("measured", {}); print(" ".join(k for k in sys.argv[2:] if not m.get(k)))' "$f" "$@" 2>&1) || { say "unreadable tree: $miss" 1; return; }
  if [[ -n $miss ]]; then say "not measured: $miss" 1; else say "measured: $*" 0; fi
}

file_has() { local l; l=$(grep -m1 -E -- "$2" "$ROOT/$1" 2>/dev/null); [[ -n $l ]]; say "${l:-no line matching $2 in $1}" $?; }

# FILE (under ROOT) has no line matching REGEX.
file_lacks() { local l; l=$(grep -m1 -E -- "$2" "$ROOT/$1" 2>/dev/null); [[ -z $l ]]; say "${l:-no line matching $2 in $1}" $?; }

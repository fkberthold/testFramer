#!/usr/bin/env bash
# Append each gate event to .framer/gate-log.md, and read back the read
# queue and the counts (testFramer-own.120). The orchestrator is the only
# writer, and the file is append only.
#
# usage: gate-log.sh auto|live --framer DIR --id ID --t T --sha SHA --title TITLE --suite LOG [--depth D] [--kind K]
#        gate-log.sh stop --framer DIR --id ID --t T
#        gate-log.sh read --framer DIR --id ID --t T
#        gate-log.sh rework --framer DIR --id ID --t T --fix FIX --why WHY
#        gate-log.sh queue|counts --framer DIR
#
# Each event is a "## T+<mm> <event> <id>" heading. auto and live read the
# gate's own logs: logs/gate-<id>.tests, .brief and .route, and the brief in
# briefs/<id>.md. A capability's entry gets a "Kind: capability" line, from
# --kind or the labels in logs/gate-<id>.bead. queue prints one TSV row per
# auto merge: n, id, merge minute, unread or read, capability or test.
# Capabilities come first, then tests, each in merge order (.170). A bead
# is read once a read or rework event names it. counts prints
# "auto <n> live <n> queued <n> read <n>".
set -uo pipefail

usage() { sed -n '5,10p' "$0" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
ev=$1
shift
F='' id='' t='' sha='' title='' suite='' depth='' fix='' why='' kind=''
while [[ $# -gt 0 ]]; do
  [[ $# -ge 2 ]] || usage
  case $1 in
    --framer) F=$2 ;;
    --id) id=$2 ;;
    --t) t=$2 ;;
    --sha) sha=$2 ;;
    --title) title=$2 ;;
    --suite) suite=$2 ;;
    --depth) depth=$2 ;;
    --fix) fix=$2 ;;
    --why) why=$2 ;;
    --kind) kind=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ -n $F ]] || usage
LOG=$F/gate-log.md

need() { local v; for v in "$@"; do [[ -n ${!v} ]] || usage; done; }

head_once() {
  [[ -s $LOG ]] && return 0
  printf '# Gate log\n\nOne entry per gate event, oldest first. The orchestrator appends, never edits.\n' > "$LOG"
}

# The events, one "T id event" line each, oldest first.
events() {
  [[ -f $LOG ]] || return 0
  sed -nE 's/^## T\+([0-9]+) (auto|live|stop|read|rework) ([^ ]+)$/\1 \3 \2/p' "$LOG"
}

# Each auto merge marked Kind: capability, as "- id capability" lines.
caps() {
  [[ -f $LOG ]] || return 0
  awk '/^## T\+[0-9]+ auto / { id = $4; next } /^## / { id = "" } id != "" && /^Kind: capability$/ { print "- " id " capability" }' "$LOG"
}

checks() {
  local L=$F/logs l res
  while IFS= read -r l; do printf -- '- check-tests %s\n' "$l"; done < <(grep -E '^(ok|skip|xfail|char):' "$L/gate-$id.tests" 2>/dev/null)
  if grep -q '^ok: brief matches' "$L/gate-$id.brief" 2>/dev/null; then
    printf -- '- check-brief ok: brief matches the red run, %s\n' "$(grep -E '^lines:' "$L/gate-$id.brief" | head -1)"
  fi
  grep -E '^(mismatch|brief|far over budget|template|template copy):' "$L/gate-$id.brief" 2>/dev/null | sed 's/^/- check-brief /'
  if [[ $ev == auto ]]; then printf -- '- files inside the Files line\n- merge from main clean\n'; fi
  res=$(grep -E '^harness: (PASS|FAIL)|[0-9]+ (passed|failed)' "$suite" 2>/dev/null | tail -1)
  res="${res:-see log}$(sed -n 's/^Exit: */, exit /p' "$suite" 2>/dev/null | tail -1)"
  printf -- '- harness/run green: %s, log %s\n' "$res" "${suite#"$F"/}"
  sed 's/^/- /' "$L/gate-$id.route" 2>/dev/null
}

case $ev in
  auto|live)
    need id t sha title suite
    [[ $ev == auto ]] && depth=auto
    if [[ -z $kind ]] && jq -e '.[0].labels // [] | index("capability")' "$F/logs/gate-$id.bead" >/dev/null 2>&1; then kind=capability; fi
    head_once
    {
      printf '\n## T+%s %s %s\n\n' "$t" "$ev" "$id"
      printf 'Merge: %s, %s\n' "\`$sha\`" "$title"
      printf 'read_depth: %s\n' "${depth:-full}"
      [[ $kind != capability ]] || printf 'Kind: capability\n'
      printf '\nChecks:\n\n'
      checks
      if [[ -f $F/briefs/$id.md ]]; then printf '\nBrief:\n\n```text\n'; cat "$F/briefs/$id.md"; printf '```\n'; fi
    } >> "$LOG" ;;
  stop)
    need id t
    head_once
    { printf '\n## T+%s stop %s\n\nSent to Frank'"'"'s live read:\n\n' "$t" "$id"; grep '^stop:' "$F/logs/gate-$id.route" 2>/dev/null | sed 's/^/- /'; } >> "$LOG" ;;
  read)
    need id t
    head_once
    printf '\n## T+%s read %s\n\nFrank read it after the merge.\n' "$t" "$id" >> "$LOG" ;;
  rework)
    need id t fix why
    head_once
    printf '\n## T+%s rework %s\n\nFix bead: %s\n\n[frank] rework after merge: %s\n' "$t" "$id" "$fix" "$why" >> "$LOG" ;;
  queue)
    { events; caps; } | awk '
      $3 == "auto" { n++; order[n] = $2; at[$2] = $1 }
      $3 == "read" || $3 == "rework" { done[$2] = 1 }
      $3 == "capability" { cap[$2] = 1 }
      END {
        k = 0
        for (pass = 1; pass <= 2; pass++)
          for (i = 1; i <= n; i++) {
            id = order[i]
            if ((pass == 1) != (id in cap)) continue
            printf "%d\t%s\t%s\t%s\t%s\n", ++k, id, at[id], (id in done ? "read" : "unread"), (id in cap ? "capability" : "test")
          }
      }' ;;
  counts)
    events | awk '
      $3 == "auto" { a++; q[$2] = 1 }
      $3 == "live" { l++ }
      $3 == "read" || $3 == "rework" { done[$2] = 1 }
      END { for (k in q) if (k in done) r++; printf "auto %d live %d queued %d read %d\n", a, l, a, r }' ;;
  *) usage ;;
esac

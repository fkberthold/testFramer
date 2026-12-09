#!/usr/bin/env bash
# Replay one stage of a run from a checkpoint and check what it should
# produce (handoff 2026-12-06, section 9).
#
# usage: replay.sh ENV --from CHECKPOINT --stage STAGE [--subsystem NAME] [--keep-rig] [--dest DIR]
#
# It restores CHECKPOINT (skills/framer-run/checkpoint.sh) into DEST, default
# ~/replays/ENV-CHECKPOINT-STAGE-<time>, puts this rig's skills and agents
# in it unless --keep-rig, runs STAGE, then checks each expectation in
# replay/ENV/expect.tsv whose point matches the state STAGE leaves and
# whose subsystem the stage covers. --subsystem narrows that to one.
#
# Stages, all scripted, so a replay costs no Claude:
#   none          restore only, check the checkpoint's own point
#   merge-job     mutinc.sh merge: merge-K-pending becomes merge-K
#   wrap-mutation mutinc.sh wrap, the after phase
#   gain          gain.sh writes .framer/gain.md
#   trace         trace.sh wrap: covers, reruns, kills and the TRACE table,
#                 then explore.py, as wrap refreshes the Explore tree after it
#   wrap-measure  wrap-mutation, trace, gain and explore in wrap's order
# The last four leave the after-wrap point.
#
# expect.tsv rows are tab separated: POINT SUBSYSTEM NAME CHECK. POINT is
# a glob, as merge-* or after-wrap. CHECK is a bash line run in DEST with
# replay/checks.sh loaded. It prints what it saw and passes on exit 0.
#
# The stage's output goes to DEST/.framer/logs/replay-stage.log and the
# results to DEST/.framer/replay-report.md. Exit 0 when every check passes,
# 1 when one fails or the stage fails, 2 when the replay couldn't start.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RIG=$(dirname "$here")
CK_HOME=${CK_HOME:-$HOME/checkpoints}

usage() { sed -n '5p' "$0" >&2; exit 2; }
(($# >= 1)) || usage
env=$1; shift
from='' stage='' only='' keep='' dest=''
while (($#)); do
  case $1 in
    --from) from=$2; shift 2 ;;
    --stage) stage=$2; shift 2 ;;
    --subsystem) only=$2; shift 2 ;;
    --keep-rig) keep=1; shift ;;
    --dest) dest=$2; shift 2 ;;
    *) usage ;;
  esac
done
[[ -n $from && -n $stage ]] || usage
case $stage in
  none) covers='*' ;;
  merge-job|wrap-mutation) covers='mutation' ;;
  gain) covers='gain coverage' ;;
  trace) covers='trace viewer' ;;
  wrap-measure) covers='mutation gain coverage trace viewer' ;;
  *) echo "replay: no stage '$stage'" >&2; usage ;;
esac
meta=$CK_HOME/$env/$from/meta.env
[[ -f $meta ]] || { echo "replay: no checkpoint $env/$from. checkpoint.sh list shows them" >&2; exit 2; }
# shellcheck source=/dev/null
. "$meta"
expect=$here/$env/expect.tsv
[[ -f $expect ]] || { echo "replay: no $expect" >&2; exit 2; }

dest=${dest:-$HOME/replays/$env-$from-$stage-$(date +%m%d-%H%M%S)}
bash "$RIG/skills/framer-run/checkpoint.sh" restore "$env" "$from" "$dest" || exit 2
ROOT=$(cd "$dest" && pwd)
export ROOT
LOG=$ROOT/.framer/logs/replay-stage.log

if [[ -z $keep ]]; then
  # The replay tests this rig on the old state, so its scripts replace the
  # ones the run deployed. Run state under .framer stays as it was.
  mkdir -p "$ROOT/.claude/skills" "$ROOT/.claude/agents"
  { rsync -a --delete "$RIG/skills/" "$ROOT/.claude/skills/" &&
    rsync -a "$RIG/agents/" "$ROOT/.claude/agents/" --include='*.md' --exclude='*'; } ||
    { echo "replay: couldn't put this rig's skills and agents in $ROOT" >&2; exit 2; }
  rig=$(git -C "$RIG" rev-parse --short HEAD 2>/dev/null)$( [[ -z $(git -C "$RIG" status --porcelain 2>/dev/null) ]] || echo "+changes")
else
  rig="as recorded, ${RIG_COMMIT:0:7}"
fi

cd "$ROOT" || exit 2
if [[ -f devbox.json ]] && command -v devbox >/dev/null; then eval "$(devbox shellenv -c "$ROOT")"; fi
S=$ROOT/.claude/skills
point=$CK_POINT
rc_stage=0 t0=$(date +%s)
run() { echo "== $*" >> "$LOG"; "$@" >> "$LOG" 2>&1; local rc=$?; echo "== exit $rc" >> "$LOG"; return $rc; }
case $stage in
  none) ;;
  merge-job)
    run bash "$S/framer-recon/mutinc.sh" merge "$ROOT" || rc_stage=$?
    point=${CK_POINT%-pending} ;;
  wrap-mutation)
    run bash "$S/framer-recon/mutinc.sh" wrap "$ROOT" || rc_stage=$?
    point=after-wrap ;;
  gain)
    run bash -c "bash '$S/framer-run/gain.sh' '$ROOT/.framer' > '$ROOT/.framer/gain.md'" || rc_stage=$?
    point=after-wrap ;;
  trace)
    run bash "$S/framer-run/trace.sh" wrap "$ROOT" || rc_stage=$?
    run python3 "$S/framer-run/explore.py" "$ROOT" || rc_stage=$?
    point=after-wrap ;;
  wrap-measure)
    run bash "$S/framer-recon/mutinc.sh" wrap "$ROOT" || rc_stage=$?
    # The trace's per-test covers give gain its harness-alone coverage
    # (covunion.py, testFramer-7qn), so gain runs after the trace.
    run bash "$S/framer-run/trace.sh" wrap "$ROOT" || rc_stage=$?
    run bash -c "bash '$S/framer-run/gain.sh' '$ROOT/.framer' > '$ROOT/.framer/gain.md'" || rc_stage=$?
    run python3 "$S/framer-run/explore.py" "$ROOT" || rc_stage=$?
    point=after-wrap ;;
esac
secs=$(( $(date +%s) - t0 ))

REPORT=$ROOT/.framer/replay-report.md
pass=0 fail=0
{
  echo "# Replay $env/$from, stage $stage"
  echo
  echo "Rig $rig. Checkpoint $CK_POINT at T+$CK_T, made by rig ${RIG_COMMIT:0:7}. The stage took ${secs}s and exited $rc_stage. Point checked: $point."
  [[ -z $NOTE ]] || echo "Checkpoint note: $NOTE"
  echo
  echo "| Result | Subsystem | Expectation | Saw |"
  echo "|---|---|---|---|"
} > "$REPORT"
while IFS=$'\t' read -r p sub name check; do
  [[ -n $p && $p != \#* ]] || continue
  # shellcheck disable=SC2053 # POINT is a glob
  [[ $point == $p ]] || continue
  [[ -z $only || $sub == "$only" ]] || continue
  [[ $covers == '*' || " $covers " == *" $sub "* ]] || continue
  if saw=$(cd "$ROOT" && ROOT=$ROOT bash -c ". '$here/checks.sh'; $check" 2>&1); then
    r=PASS pass=$((pass + 1))
  else
    r=FAIL fail=$((fail + 1))
  fi
  saw=$(tr '\n|' ' /' <<< "$saw" | cut -c1-240)
  echo "| $r | $sub | $name | $saw |" >> "$REPORT"
  printf '%s  %-9s %s: %s\n' "$r" "$sub" "$name" "$saw"
done < "$expect"
summary="replay: $env/$from $stage, $pass passed, $fail failed, stage exit $rc_stage, ${secs}s. Report $REPORT, stage log $LOG"
{ echo; echo "$summary"; } >> "$REPORT"
echo "$summary"
((pass + fail > 0)) || echo "replay: no expectation matched point $point${only:+ and subsystem $only}" >&2
((fail == 0 && rc_stage == 0))

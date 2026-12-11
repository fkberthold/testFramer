#!/usr/bin/env bash
# Build a working repo for the testFramer rig around a system under test.
# usage: setup_framer.sh <working dir> <SUT> [--go early|late] [--unclocked]
set -euo pipefail

FRAMER_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/args.sh
source "$FRAMER_HOME/lib/args.sh"
# shellcheck source=lib/preflight.sh
source "$FRAMER_HOME/lib/preflight.sh"
# shellcheck source=lib/import.sh
source "$FRAMER_HOME/lib/import.sh"
# shellcheck source=lib/beads.sh
source "$FRAMER_HOME/lib/beads.sh"
# shellcheck source=lib/devbox.sh
source "$FRAMER_HOME/lib/devbox.sh"
# shellcheck source=lib/deploy.sh
source "$FRAMER_HOME/lib/deploy.sh"
# shellcheck source=lib/history.sh
source "$FRAMER_HOME/lib/history.sh"

usage() {
  cat >&2 <<'EOF'
usage: setup_framer.sh <working dir> <SUT> [--go early|late] [--unclocked]
  SUT is github.com/owner/repo, an https or ssh git URL, or a local repo path
  --go MODE  then start Claude in the working repo on /framer-start-MODE
  --unclocked  no 90-minute clock: run.env takes skills/framer-run/unclocked.env.
             Every gate and value bar stays. Only time changes
Set FRAMER_SKIP_PREFLIGHT=1 to skip the machine checks.
EOF
  exit 2
}

# Microseconds since the epoch. EPOCHREALTIME's decimal point follows the
# locale, so drop any non-digit.
now_us() { echo "${EPOCHREALTIME//[!0-9]/}"; }

# Seconds since a now_us reading, to one decimal place.
since() {
  local ds=$(( ($(now_us) - $1) / 100000 ))
  echo "$((ds / 10)).$((ds % 10))"
}

# Run one setup step and print how long it took.
step() {
  local name=$1 t0
  shift
  t0=$(now_us)
  "$@"
  printf '%-10s %s s\n' "$name" "$(since "$t0")"
}

# The command that starts the run, as Frank would type it. The fallback
# model answers when the session's model is overloaded or down.
launch_line() {
  printf '%s --dangerously-skip-permissions --fallback-model sonnet /framer-start-%s\n' "${FRAMER_CLAUDE:-claude}" "$1"
}

started=$(now_us)
parse_setup_args "$@" || usage
target=${SETUP_PATHS[0]}

# Check everything before creating anything, so a bad call leaves no trace.
target_usable "$target" || { echo "target $target exists and isn't empty" >&2; exit 1; }
target_outside_sut "$target" || {
  echo "target $target has a directory named sut in its path. The rig hides instructions under any sut/ directory, so pick another path." >&2
  exit 1
}
sut=$(normalize_sut "${SETUP_PATHS[1]}") || {
  echo "can't use SUT '${SETUP_PATHS[1]}': not a git URL or a local git repo" >&2
  exit 1
}
if [[ -z ${FRAMER_SKIP_PREFLIGHT:-} ]]; then
  if ! report=$(run_preflight fast "$target"); then
    printf '%s\n' "$report" >&2
    echo "preflight failed, nothing created. Fix the fail lines, or set FRAMER_SKIP_PREFLIGHT=1 to go on anyway." >&2
    exit 1
  fi
  grep -v '^pass' <<<"$report" || true
fi

# On any failure from here, put the target back the way we found it.
created_target=false
[[ -e $target ]] || created_target=true
mkdir -p "$target"
target=$(cd "$target" && pwd)
finished=false
restore_target() {
  $finished && return
  if $created_target; then
    rm -rf "$target"
  else
    find "$target" -mindepth 1 -delete
  fi
  echo "setup failed, $target restored" >&2
}
trap restore_target EXIT

echo "working repo: $target"
echo "SUT: $sut"
step import import_sut "$target" "$sut"
step quarantine quarantine_sut_claude "$target"
step history import_history "$target" "$sut"
step beads init_beads "$target"
step devbox init_devbox "$target"
step install deploy_rig "$target"
# run.env is run state, which git ignores, so this comes after the install's commit.
if [[ -n $UNCLOCKED ]]; then
  (cd "$target" && bash .claude/skills/framer-run/framer.sh unclock)
fi
finished=true
echo "setup done in $(since "$started") s"

# The doc viewer serves RECON.md, BUILD.md and PRESENT.md as they're written.
# A server that won't start costs the run nothing, so it only warns.
# FRAMER_SKIP_VIEWER=1 skips it, as the tests do.
if [[ -n ${FRAMER_SKIP_VIEWER:-} ]]; then
  :
elif docs_url=$(bash "$target/.claude/skills/framer-run/viewer.sh" start); then
  echo "docs: $docs_url"
else
  echo "docs: the viewer didn't start. Run framer docs $target to retry." >&2
fi

# Claude asks once whether to trust a new folder, and loads the repo's
# settings only after a yes. No CLI command answers it ahead of time. Setup
# never writes ~/.claude.json, since running sessions rewrite it too. In the
# VM, framer records the answer there before a --go run, so setup only reads
# it. The dialog's default is "No, exit", so Enter alone quits.
trust_note() {
  local f=$HOME/.claude.json root
  root=$(cd "$target" && pwd -P)
  if [[ -s $f ]] && command -v jq >/dev/null &&
    jq -e --arg p "$root" '.projects[$p].hasTrustDialogAccepted == true' "$f" >/dev/null 2>&1; then
    return 0
  fi
  echo "Claude first asks whether you trust this folder. Press Down, then Enter, to pick \"Yes, I trust this folder\". Enter alone picks \"No, exit\"."
}

if [[ -z ${GO_MODE:-} ]]; then
  echo "next: cd $target, then one of"
  echo "  $(launch_line early)   (unattended, during the introduction)"
  echo "  $(launch_line late)    (attended, at the start of the build)"
  echo "  bash .claude/skills/framer-run/framer.sh session start late   (headless: answer from the page, which can restart it)"
  trust_note
  exit 0
fi

claude_bin=${FRAMER_CLAUDE:-claude}
if ! command -v "$claude_bin" >/dev/null; then
  echo "can't start $claude_bin, it isn't on PATH. The working repo is ready. Start it with:" >&2
  echo "  cd $target && $(launch_line "$GO_MODE")" >&2
  exit 1
fi
echo "starting: $(launch_line "$GO_MODE")"
trust_note
cd "$target"
exec "$claude_bin" --dangerously-skip-permissions --fallback-model sonnet "/framer-start-$GO_MODE"

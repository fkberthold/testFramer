#!/usr/bin/env bash
# The orchestrator as a supervised headless session (testFramer-6w8.7).
# usage: session.sh ROOT start [early|late] [unattended]
#        session.sh ROOT stop | status | restart | send TEXT...
#
# framer.sh session calls this. docs/manual.md section 3 drives a run with
# no terminal through one claude -p session that reads stream-json from a
# FIFO. This does the same under the rig, so the page can restart it.
# logs/session.in is the FIFO. A sleep holds it open, its pid in
# logs/session.hold.pid, so the session never reads an end of input between
# messages. The session's pid is in logs/session.pid, its output goes to
# logs/session.jsonl after a session-start line, and its stderr to
# logs/session.err.
#
# start sends the start skill for the run's MODE, or for the mode given.
# restart stops the session and starts a new one with "Resume the run.".
# Every stage is safe to rerun, so the new one picks up at the stage the old
# one reached. send puts one message in. stop closes the FIFO, waits up to
# FRAMER_SESSION_STOP_WAIT seconds (20) for the session to end, then sends
# it TERM. It ends only the pids in those two files, each after checking
# its command line. FRAMER_SESSION_CLAUDE names another claude, as tests do.
set -euo pipefail

usage() { sed -n '3,4p' "$0" >&2; exit 2; }
[[ $# -ge 2 ]] || usage
ROOT=$1 cmd=$2
shift 2
cd "$ROOT"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
L=$ROOT/.framer/logs
PIDF=$L/session.pid HOLDF=$L/session.hold.pid FIFO=$L/session.in OUT=$L/session.jsonl ERR=$L/session.err
RESUME="Resume the run."
mkdir -p "$L"

# True while pid $1 runs with $2 on its command line. A zombie has none.
holds() {
  local args
  [[ $1 =~ ^[0-9]+$ ]] || return 1
  args=$(tr '\0' ' ' 2>/dev/null < "/proc/$1/cmdline") || return 1
  [[ $args == *"$2"* ]]
}

# The session's pid, while it runs. A pid in the middle of an exec shows an
# empty command line for a moment, so a live one gets a few looks.
running() {
  local pid i
  pid=$(cat "$PIDF" 2>/dev/null) || return 1
  for ((i = 0; i < 5; i++)); do
    if holds "$pid" stream-json; then echo "$pid"; return 0; fi
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 0.1
  done
  return 1
}

# True once pid $1 is the session itself, past setsid, nohup and env.
settled() {
  local args first
  args=$(tr '\0' '\n' 2>/dev/null < "/proc/$1/cmdline") || return 1
  first=${args%%$'\n'*}
  case ${first##*/} in setsid|nohup|env|'') return 1 ;; esac
  [[ $args == *stream-json* ]]
}

event() { python3 "$HERE/blocks.py" event "$ROOT" session "$*" >/dev/null 2>&1 || true; }

# Say so when a pid file names a live process the rig didn't start.
not_ours() {
  local p
  p=$(cat "$1" 2>/dev/null) || return 0
  if [[ $p =~ ^[0-9]+$ ]] && ! holds "$p" "$2" && kill -0 "$p" 2>/dev/null; then
    echo "session: pid $p isn't a session the rig started, so it's left alone"
  fi
}

stop_hold() {
  local hold
  hold=$(cat "$HOLDF" 2>/dev/null) || return 0
  if holds "$hold" "sleep infinity"; then kill "$hold" 2>/dev/null || true; fi
  rm -f "$HOLDF"
}

send() {
  local line
  running >/dev/null || { echo "session: not running, so nothing was sent"; return 1; }
  line=$(jq -cn --arg t "$1" '{type: "user", message: {role: "user", content: $t}}')
  exec 8>> "$L/session.send.lock"
  flock -w 10 8 || { echo "session: another message is going in, try again"; return 1; }
  # A write to a FIFO with no reader would wait forever.
  # shellcheck disable=SC2016 # expanded by the inner bash
  if ! timeout 10 bash -c 'printf "%s\n" "$1" > "$2"' _ "$line" "$FIFO"; then
    echo "session: the session didn't take the message in 10 s"
    return 1
  fi
  exec 8>&-
}

launch() {
  local msg=$1 claude=${FRAMER_SESSION_CLAUDE:-claude} pid i
  command -v "$claude" >/dev/null || { echo "session: can't start $claude, it isn't on PATH"; exit 1; }
  stop_hold
  rm -f "$FIFO"
  mkfifo "$FIFO"
  printf '{"type":"framer","subtype":"session-start","at":%s}\n' "$(date +%s)" >> "$OUT"
  # Each child closes the lock (9) and any descriptor a caller left open (3).
  setsid nohup sleep infinity > "$FIFO" 2>/dev/null < /dev/null 3>&- 9>&- &
  echo $! > "$HOLDF"
  setsid nohup env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_SSE_PORT "$claude" -p \
    --dangerously-skip-permissions --fallback-model sonnet \
    --input-format stream-json --output-format stream-json --verbose < "$FIFO" >> "$OUT" 2>> "$ERR" 3>&- 9>&- &
  pid=$!
  echo "$pid" > "$PIDF"
  # Until both ends of the FIFO are open the pid is still this shell's, and
  # then it passes through setsid, nohup and env on its way to claude.
  for ((i = 0; i < 100; i++)); do settled "$pid" && break; kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  if ! send "$msg" >/dev/null; then
    echo "session: $claude took no message. Its last error: $(tail -n 1 "$ERR" 2>/dev/null)"
    exit 1
  fi
  event "started, pid $pid, sent $msg"
  echo "session: started, pid $pid, sent $msg"
}

cmd_start() {
  local mode='' extra='' a pid
  for a in "$@"; do
    case $a in
      early|late) mode=$a ;;
      unattended) extra=" unattended" ;;
      *) usage ;;
    esac
  done
  if pid=$(running); then echo "session: running, pid $pid"; return 0; fi
  [[ -n $mode ]] || mode=$(sed -n 's/^MODE=\(early\|late\)$/\1/p' "$ROOT/.framer/run.env" 2>/dev/null | tail -n 1)
  [[ -n $mode ]] || { echo "session: say start early or start late, since run.env has no MODE yet" >&2; exit 2; }
  launch "/framer-start-$mode$extra"
}

cmd_stop() {
  local pid wait=${FRAMER_SESSION_STOP_WAIT:-20} i
  not_ours "$PIDF" stream-json
  not_ours "$HOLDF" "sleep infinity"
  pid=$(running) || pid=''
  # Closing the FIFO ends the session's input, so it ends on its own.
  stop_hold
  if [[ -n $pid ]]; then
    for ((i = 0; i < wait * 10; i++)); do holds "$pid" stream-json || break; sleep 0.1; done
    if holds "$pid" stream-json; then
      kill "$pid" 2>/dev/null || true
      for ((i = 0; i < 50; i++)); do holds "$pid" stream-json || break; sleep 0.1; done
    fi
  fi
  rm -f "$PIDF" "$FIFO"
  if [[ -n $pid ]]; then
    event "stopped, pid $pid"
    echo "session: stopped, pid $pid"
  else
    echo "session: not running"
  fi
}

cmd_status() {
  local pid since turns
  if pid=$(running); then
    since=$(date -d "@$(stat -c %Y "$PIDF")" +%H:%M)
    turns=$(awk '/"subtype": *"session-start"/ { n = 0; next } /"type": *"result"/ { n++ } END { print n + 0 }' "$OUT" 2>/dev/null) || turns=0
    echo "session: running, pid $pid since $since, $turns turns done"
    return 0
  fi
  if pid=$(cat "$PIDF" 2>/dev/null); then
    echo "session: stopped, pid $pid is gone. framer.sh session restart brings it back at the stage it reached."
    return 1
  fi
  echo "session: not running"
  return 1
}

# One start, stop or restart at a time.
locked() {
  exec 9>> "$L/session.lock"
  flock -w 120 9 || { echo "session: another start or stop is running"; exit 1; }
}

case $cmd in
  start) locked; cmd_start "$@" ;;
  stop) [[ $# -eq 0 ]] || usage; locked; cmd_stop ;;
  restart) [[ $# -eq 0 ]] || usage; locked; cmd_stop >/dev/null; launch "$RESUME" ;;
  status) [[ $# -eq 0 ]] || usage; cmd_status ;;
  send)
    [[ $# -ge 1 ]] || usage
    send "$*"
    echo "session: sent $*" ;;
  *) usage ;;
esac

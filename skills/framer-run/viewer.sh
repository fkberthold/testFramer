#!/usr/bin/env bash
# Serve the working repo root over HTTP for the doc viewer in .framer/viewer/.
# usage: viewer.sh start | url | stop
#   start  start the server unless it's up, then print the URL
#   url    print the URL. Exits 1 when the server is down.
#   stop   stop the server
# The port is FRAMER_DOCS_PORT, default 8888. In the VM (FRAMER_PORT_OFFSET
# set) it binds every guest address, since the port forward delivers to
# eth0. On the host it binds 127.0.0.1. The URL adds FRAMER_PORT_OFFSET.
# viewer-serve.py is http.server with Cache-Control: no-store, so a browser
# never shows a viewer cached from an earlier run on the same port.
set -euo pipefail

ROOT=$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")
LOGS=$ROOT/.framer/logs
PIDF=$LOGS/viewer.pid
PORT=${FRAMER_DOCS_PORT:-8888}
OFF=${FRAMER_PORT_OFFSET:-0}
SERVE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/viewer-serve.py

usage() {
  sed -n '3,6p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

url() { echo "http://localhost:$(( $(cat "$LOGS/viewer.port") + OFF ))/.framer/viewer/"; }

# The pid of our server when it's running and still serving this root.
running() {
  local pid
  [[ -f $PIDF ]] || return 1
  pid=$(cat "$PIDF")
  kill -0 "$pid" 2>/dev/null || return 1
  [[ $(readlink "/proc/$pid/cwd" 2>/dev/null || echo "$ROOT") == "$ROOT" ]] || return 1
}

# The server on the port serves this root. It must return the token start
# wrote, since another repo's viewer on the port answers the viewer page too.
# Either bind takes 127.0.0.1.
answers() {
  python3 -c 'import sys, urllib.request
if urllib.request.urlopen(sys.argv[1], timeout=2).read().decode().strip() != sys.argv[2]: sys.exit(1)' \
    "http://127.0.0.1:$(cat "$LOGS/viewer.port")/.framer/logs/viewer.token" "$(cat "$LOGS/viewer.token")" >/dev/null 2>&1
}

bind_addr() { if [[ -n ${FRAMER_PORT_OFFSET:-} ]]; then echo 0.0.0.0; else echo 127.0.0.1; fi; }

start() {
  local py i
  mkdir -p "$LOGS"
  if running; then url; return 0; fi
  [[ -f $ROOT/.framer/viewer/index.html ]] || { echo "viewer.sh: $ROOT/.framer/viewer/index.html is missing" >&2; exit 1; }
  py=$(command -v python3) || { echo "viewer.sh: no python3, so the doc viewer can't be served" >&2; exit 1; }
  echo "$PORT" > "$LOGS/viewer.port"
  echo "$$-$RANDOM-$(date +%s%N)" > "$LOGS/viewer.token"
  # setsid and every fd closed or redirected, fd 3 included, so the server
  # outlives this shell, an ssh session and the Claude session that started
  # it, and no caller waits on its output.
  cd "$ROOT"
  setsid "$py" "$SERVE" "$PORT" "$(bind_addr)" "$ROOT" \
    > "$LOGS/viewer.log" 2>&1 < /dev/null 3>&- &
  echo $! > "$PIDF"
  # Under load the server can take seconds to answer, so wait up to 10 s.
  for ((i = 0; i < 100; i++)); do
    if ! running; then break; fi
    if answers; then url; return 0; fi
    sleep 0.1
  done
  # A server that never answered still runs. Stop it, or it outlives the
  # caller with no pid file to find it by (testFramer-own.153).
  kill "$(cat "$PIDF")" 2>/dev/null || true
  if grep -q 'Address already in use' "$LOGS/viewer.log" 2>/dev/null; then
    echo "viewer.sh: port $PORT is in use, maybe by another working repo's viewer. Set FRAMER_DOCS_PORT to a free port and run this again." >&2
  else
    echo "viewer.sh: the server didn't start. See $LOGS/viewer.log" >&2
  fi
  rm -f "$PIDF"
  exit 1
}

stop() {
  if running; then kill "$(cat "$PIDF")"; fi
  rm -f "$PIDF"
}

[[ $# -eq 1 ]] || usage
case $1 in
  start) start ;;
  url) running || { echo "viewer.sh: the doc server is down. Run viewer.sh start." >&2; exit 1; }; url ;;
  stop) stop ;;
  *) usage ;;
esac

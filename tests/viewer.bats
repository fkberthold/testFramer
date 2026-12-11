#!/usr/bin/env bats
# The doc viewer: setup ships it into .framer/viewer/ and starts its server,
# viewer.sh starts, finds and stops that server, and framer docs reaches it
# on the host or, through a stand-in VM (FRAMER_VM_SSH), in the VM. The last
# test plants hostile HTML and runs tests/viewer/check_viewer.py in a
# headless browser, and skips when uv or Chrome is missing.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  REAL_HOME=$HOME
  load helpers
  isolate_home
  # A port per test, so tests and Frank's own viewer never meet.
  FRAMER_DOCS_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  export FRAMER_DOCS_PORT
  W="$BATS_TEST_TMPDIR/work"
}

teardown() {
  local v
  for v in "$W"/.claude/skills/framer-run/viewer.sh "$BATS_TEST_TMPDIR"/vmhome/repos/work/.claude/skills/framer-run/viewer.sh; do
    [[ -f $v ]] && bash "$v" stop || true
  done
  # Any server left in this test's dirs, with or without a pid file, stops
  # here (testFramer-own.153). tests/setup_suite.bash fails the run on one
  # that gets past this.
  stop_strays "$BATS_TEST_TMPDIR"
}

# Kill each viewer-serve.py whose working dir or arguments sit under $1.
stop_strays() {
  local d dir root
  root=$(realpath "$1")
  for d in /proc/[0-9]*; do
    grep -qa 'viewer-serve\.py' "$d/cmdline" 2>/dev/null || continue
    dir=$(readlink "$d/cwd" 2>/dev/null) || continue
    if [[ $dir == "$root"/* ]] || tr '\0' ' ' < "$d/cmdline" 2>/dev/null | grep -qF "$root/"; then
      echo "teardown: stopped a stray viewer-serve.py ${d#/proc/} in $dir" >&2
      kill "${d#/proc/}" 2>/dev/null || true
    fi
  done
}

# A working repo from setup, with the server left to the test.
work() {
  make_fixture_sut
  "$ROOT/setup_framer.sh" "$W" "$FIXTURE" >/dev/null 2>&1
}

vs() { bash "$W/.claude/skills/framer-run/viewer.sh" "$@"; }

get() { python3 -c 'import sys, urllib.request; print(urllib.request.urlopen(sys.argv[1], timeout=3).status)' "$1"; }

# Wait up to 10 s for a server on FRAMER_DOCS_PORT. Under a parallel suite a
# server can take over a second to bind.
wait_port() {
  local _
  for _ in $(seq 100); do
    python3 -c 'import socket, sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1)' "$FRAMER_DOCS_PORT" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

@test "setup: ships the viewer and the doc templates, and keeps the viewer out of git" {
  work
  for f in index.html viewer.js viewer.css VERSIONS vendor/markdown-it.min.js vendor/mermaid.min.js vendor/highlight.min.js; do
    [ -f "$W/.framer/viewer/$f" ]
  done
  for d in RECON BUILD PRESENT; do [ -f "$W/.framer/templates/$d.md" ]; done
  [ ! -e "$W/.framer/RECON.md" ]
  [ -x "$W/.claude/skills/framer-run/viewer.sh" ]
  [ -z "$(git -C "$W" ls-files .framer/viewer)" ]
  [ -n "$(git -C "$W" ls-files .framer/templates/RECON.md)" ]
  [ -z "$(git -C "$W" status --porcelain)" ]
}

@test "setup: starts the server and prints the URL, unless FRAMER_SKIP_VIEWER is set" {
  make_fixture_sut
  run env -u FRAMER_SKIP_VIEWER "$ROOT/setup_framer.sh" "$W" "$FIXTURE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"docs: http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/"* ]]
  [ "$(get "http://127.0.0.1:$FRAMER_DOCS_PORT/.framer/viewer/")" = 200 ]
  [ "$(get "http://127.0.0.1:$FRAMER_DOCS_PORT/.framer/templates/RECON.md")" = 200 ]
}

@test "viewer.sh: start, start again, url and stop" {
  work
  run vs url
  [ "$status" -eq 1 ]
  [[ "$output" == *"down"* ]]
  run vs start
  [ "$status" -eq 0 ]
  [ "$output" = "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]
  pid=$(cat "$W/.framer/logs/viewer.pid")
  run vs start
  [ "$output" = "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]
  [ "$(cat "$W/.framer/logs/viewer.pid")" = "$pid" ]
  [ "$(vs url)" = "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]
  vs stop
  run vs url
  [ "$status" -eq 1 ]
  ! kill -0 "$pid" 2>/dev/null
}

@test "viewer.sh: the server outlives the shell that started it" {
  work
  bash -c "bash '$W/.claude/skills/framer-run/viewer.sh' start" >/dev/null
  sleep 0.5
  [ "$(get "http://127.0.0.1:$FRAMER_DOCS_PORT/.framer/viewer/")" = 200 ]
}

# Rehearsal 1 run 6: the browser reused a viewer cached from an earlier run
# on the same port, so the server sends no-store on every response.
@test "viewer.sh: every response says Cache-Control: no-store" {
  work
  vs start >/dev/null
  for p in .framer/viewer/ .framer/viewer/viewer.js .framer/viewer/viewer.css .framer/templates/RECON.md .framer/progress.json; do
    run python3 -c 'import sys, urllib.request; print(urllib.request.urlopen(sys.argv[1], timeout=3).headers.get("Cache-Control"))' \
      "http://127.0.0.1:$FRAMER_DOCS_PORT/$p"
    echo "$p: $output"
    [ "$output" = no-store ]
  done
}

# A browser that cached the viewer before no-store existed still holds it,
# so each setup gives the asset URLs a new version.
@test "setup: each setup versions the viewer's asset URLs" {
  work
  "$ROOT/setup_framer.sh" "$BATS_TEST_TMPDIR/work2" "$FIXTURE" >/dev/null 2>&1
  for f in viewer.js viewer.css vendor/markdown-it.min.js vendor/mermaid.min.js; do
    a=$(grep -o "\"$f?v=[^\"]*\"" "$W/.framer/viewer/index.html")
    b=$(grep -o "\"$f?v=[^\"]*\"" "$BATS_TEST_TMPDIR/work2/.framer/viewer/index.html")
    echo "$f: $a $b"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" != "$b" ]
    [[ $a != *'?v=0"' ]]
  done
  [ -z "$(grep -oE '(src|href)="[^"#:]+"' "$W/.framer/viewer/index.html" | grep -v '?v=')" ]
}

@test "viewer.sh: in the VM the URL carries the port offset and the server binds every address" {
  work
  run env FRAMER_PORT_OFFSET=10000 bash "$W/.claude/skills/framer-run/viewer.sh" start
  [ "$status" -eq 0 ]
  [ "$output" = "http://localhost:$((FRAMER_DOCS_PORT + 10000))/.framer/viewer/" ]
  grep -q "0.0.0.0" "$W/.framer/logs/viewer.log" || ss -ltn | grep -q "0.0.0.0:$FRAMER_DOCS_PORT"
}

@test "viewer.sh: a port another server holds fails with the fix" {
  work
  python3 -m http.server "$FRAMER_DOCS_PORT" --bind 127.0.0.1 >/dev/null 2>&1 &
  other=$!
  wait_port
  run vs start
  kill "$other"
  [ "$status" -eq 1 ]
  [[ "$output" == *"port $FRAMER_DOCS_PORT is in use"* ]]
  [[ "$output" == *"FRAMER_DOCS_PORT"* ]]
}

@test "viewer.sh: a port another repo's viewer holds fails, with no URL" {
  work
  mkdir -p "$BATS_TEST_TMPDIR/other/.framer/viewer"
  echo other > "$BATS_TEST_TMPDIR/other/.framer/viewer/index.html"
  python3 -m http.server "$FRAMER_DOCS_PORT" --bind 127.0.0.1 --directory "$BATS_TEST_TMPDIR/other" >/dev/null 2>&1 &
  other=$!
  wait_port
  run vs start
  kill "$other"
  [ "$status" -eq 1 ]
  [[ "$output" != *"http://"* ]]
  [[ "$output" == *"port $FRAMER_DOCS_PORT is in use"* ]]
}

@test "viewer.sh: a server that never answers is stopped, not left behind" {
  work
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  real=$(command -v python3)
  # The stand-in python3 runs every helper, but the server it starts never binds.
  cat > "$BATS_TEST_TMPDIR/bin/python3" <<SH
#!/usr/bin/env bash
case \$1 in *viewer-serve.py) echo \$\$ > "$BATS_TEST_TMPDIR/fake.pid"; exec sleep 60 ;; esac
exec "$real" "\$@"
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/python3"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" bash "$W/.claude/skills/framer-run/viewer.sh" start
  [ "$status" -eq 1 ]
  [[ $output == *"didn't start"* ]]
  pid=$(cat "$BATS_TEST_TMPDIR/fake.pid")
  for _ in $(seq 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  ! kill -0 "$pid" 2>/dev/null
  [ ! -e "$W/.framer/logs/viewer.pid" ]
}

@test "suite: teardown_suite stops and names a viewer-serve.py a test left running" {
  local d=$BATS_TEST_TMPDIR/suite
  mkdir -p "$d"
  cp "$BATS_TEST_DIRNAME/setup_suite.bash" "$d/"
  printf 'import time\ntime.sleep(120)\n' > "$d/viewer-serve.py"
  cat > "$d/leak.bats" <<'BATS'
@test "leaks a server" {
  cd "$BATS_TEST_TMPDIR"
  cp "$BATS_TEST_DIRNAME/viewer-serve.py" .
  setsid python3 viewer-serve.py > /dev/null 2>&1 < /dev/null &
  echo $! > "$BATS_TEST_DIRNAME/leak.pid"
}
BATS
  run bats "$d/leak.bats"
  echo "$output"
  [[ $output == *"not ok 2 teardown_suite"* ]]
  [[ $output == *"teardown_suite: a test left viewer-serve.py"* ]]
  pid=$(cat "$d/leak.pid")
  for _ in $(seq 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  ! kill -0 "$pid" 2>/dev/null
}

@test "framer docs: a working repo on this machine is served here" {
  work
  run "$ROOT/framer" docs "$W"
  [ "$status" -eq 0 ]
  [ "$output" = "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]
  [ "$(get "http://127.0.0.1:$FRAMER_DOCS_PORT/.framer/viewer/")" = 200 ]
  cd "$W"
  run "$ROOT/framer" docs
  [ "$output" = "http://localhost:$FRAMER_DOCS_PORT/.framer/viewer/" ]
}

@test "framer docs: any other dir is the VM's, and its URL carries the offset" {
  export FAKE_VM_HOME="$BATS_TEST_TMPDIR/vmhome"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
cd "$FAKE_VM_HOME" && HOME="$FAKE_VM_HOME" exec bash -c "$1"
SH
  chmod +x "$FRAMER_VM_SSH"
  work
  mkdir -p "$FAKE_VM_HOME/repos"
  mv "$W" "$FAKE_VM_HOME/repos/work"
  run "$ROOT/framer" docs "$HOME/repos/work"
  [ "$status" -eq 0 ]
  [ "$output" = "http://localhost:$((FRAMER_DOCS_PORT + 10000))/.framer/viewer/" ]
  run "$ROOT/framer" docs "$HOME/repos/nothing"
  [ "$status" -eq 1 ]
  [[ "$output" == *"isn't a working repo in the VM"* ]]
}

@test "viewer.js: rows get no hover, terms keep theirs, and a missing doc says when it appears" {
  js=$ROOT/templates/framer/viewer/viewer.js
  ! grep -q 'tr.dataset.tip' "$js"
  grep -q 'span.dataset.tip' "$js"
  grep -q "isn't written yet" "$js"
  grep -q 'new URL("../", location.href)' "$js"
  [ ! -e "$ROOT/prototypes/viewer/viewer.js" ]
}

@test "viewer.js: the bar reads progress.json and the draft builds lane text without innerHTML" {
  js=$ROOT/templates/framer/viewer/viewer.js
  grep -q 'new URL("progress.json", DOCDIR)' "$js"
  grep -q '"recon/" + lane + ".md"' "$js"
  grep -q 'id="progress"' "$ROOT/templates/framer/viewer/index.html"
  # Nothing between the draft's start and the bar's start sets innerHTML.
  ! sed -n '/---- draft RECON ----/,/---- progress bar ----/p' "$js" | grep -q innerHTML
  ! sed -n '/---- progress bar ----/,/function fitPanel/p' "$js" | grep -q innerHTML
}

@test "explore: setup ships the Explore tab with versioned assets" {
  work
  for f in explore.js explore.css vendor/d3-hierarchy.min.js; do [ -f "$W/.framer/viewer/$f" ]; done
  grep -q '"vendor/d3-hierarchy.min.js?v=[0-9]' "$W/.framer/viewer/index.html"
  [ -f "$W/.claude/skills/framer-run/tree/check.py" ] && [ -f "$W/.claude/skills/framer-run/tree/schema.json" ]
  grep -q 'data-view="explore"' "$W/.framer/viewer/index.html"
  grep -q '<main id="explore" hidden>' "$W/.framer/viewer/index.html"
  for f in explore.js explore.css; do
    grep -q "\"$f?v=[0-9]" "$W/.framer/viewer/index.html"
  done
  [ -f "$W/.claude/skills/framer-run/explore.py" ]
}

@test "explore.js: reads explore/tree.json and its chunks, sets innerHTML only from highlight.js, and says what isn't measured yet" {
  js=$ROOT/templates/framer/viewer/explore.js
  grep -q 'new URL("explore/tree.json", location.href)' "$js"
  grep -q 'new URL("explore/" + g.chunk, location.href)' "$js"
  grep -q 'd3.treemap()' "$js"
  [ "$(grep -c 'innerHTML' "$js")" -eq 2 ]
  grep -q 'if (hl.html) span.innerHTML' "$js"
  grep -q 'not measured yet' "$js"
  ! grep -qE 'eval\(|new Function|insertAdjacentHTML|outerHTML|document\.write' "$js"
}

@test "explore.js: the file view has a branch tree from each function's outline, and doc rows show as plain text" {
  js=$ROOT/templates/framer/viewer/explore.js
  grep -q 'else if (p\[i\] === "tree") sub.view = "tree";' "$js"
  grep -q 'fn.outline.decisions.forEach' "$js"
  grep -q 'lineMarkers(F, d.line, hi, codeAt)' "$js"
  grep -q 'mdPlain(m.text, 140)' "$js"
  ! grep -q 'str(m.text).slice(0, 140)' "$js"
  ! grep -q 'innerHTML' <(sed -n '/function drawTree/,/function mdPlain/p' "$js")
}

@test "viewer.js: an #explore hash hides the doc and stops its redraw, and a doc link into Explore opens in place" {
  js=$ROOT/templates/framer/viewer/viewer.js
  grep -q 'function exploring()' "$js"
  grep -q 'if (busy || !state.current || exploring()) return;' "$js"
  grep -q 'a.dataset.explore = url.hash.slice(1);' "$js"
}

@test "security: planted HTML runs nowhere in the viewer, with CSP on and bypassed" {
  chrome=${CHROME:-$(command -v google-chrome-stable || command -v chromium || true)}
  [[ -n $chrome ]] && command -v uv >/dev/null || skip "needs uv and Chrome"
  work
  cp "$BATS_TEST_DIRNAME/docs/framer/RECON.md" "$W/.framer/RECON.md"
  # The Ask panel's analyst is the stub, which check_viewer.py feeds a hostile answer.
  export STUB_DIR="$BATS_TEST_TMPDIR/stub" FRAMER_ASK_CLAUDE="$BATS_TEST_DIRNAME/ask/stub-claude.py"
  mkdir -p "$STUB_DIR"
  vs start >/dev/null
  run env CHROME="$chrome" HOME="$REAL_HOME" timeout 300 uv run --no-project --with playwright==1.63.0 \
    python "$BATS_TEST_DIRNAME/viewer/check_viewer.py" "http://localhost:$FRAMER_DOCS_PORT/" "$W/.framer"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"failures": []'* ]]
  [ ! -e "$W/.framer/xss-test" ]
  [[ "$output" == *'"ask-bypassCSP=True"'* ]]
  [ ! -e "$W/pwned" ]
}

# --- the page's command endpoint (testFramer-own.128) ---

# post <json> [token] [origin] [path]: prints the status, a space, the body.
# Token and origin default to the right ones. Pass - to leave a header out.
post() {
  python3 - "http://127.0.0.1:$FRAMER_DOCS_PORT${4:-/.framer/inbox}" "$1" "${2:-$(cat "$W/.framer/logs/viewer.token")}" \
    "${3:-http://localhost:$FRAMER_DOCS_PORT}" <<'PY'
import sys, urllib.request, urllib.error
url, body, token, origin = sys.argv[1:]
h = {"Content-Type": "application/json"}
if token != "-": h["X-Framer-Token"] = token
if origin != "-": h["Origin"] = origin
req = urllib.request.Request(url, data=body.encode(), headers=h, method="POST")
try:
    r = urllib.request.urlopen(req, timeout=3)
    print(r.status, r.read().decode(), r.headers.get("Cache-Control"))
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode())
PY
}

@test "inbox: a POST without the token, or with a wrong one, is refused and writes nothing" {
  work
  vs start >/dev/null
  run post '{"cmd": "go"}' -
  [[ $output == "403 "* ]]
  run post '{"cmd": "go"}' wrong-token
  [[ $output == "403 "* ]]
  run post '{"cmd": "go"}' " "
  [[ $output == "403 "* ]]
  [ ! -e "$W/.framer/inbox.tsv" ]
}

@test "inbox: a POST from another origin, or with none, is refused" {
  work
  vs start >/dev/null
  for o in - http://evil.example "http://localhost:$((FRAMER_DOCS_PORT + 1))" "https://localhost:$FRAMER_DOCS_PORT" null; do
    run post '{"cmd": "go"}' "" "$o"
    echo "$o: $output"
    [[ $output == "403 "* ]]
  done
  [ ! -e "$W/.framer/inbox.tsv" ]
}

@test "inbox: an unknown command, bad arguments or shell metacharacters are refused" {
  work
  vs start >/dev/null
  for b in '{"cmd": "rm"}' '{"cmd": "go now"}' '{"cmd": "cap x"}' '{"cmd": "extend 9999"}' '{"cmd": "read a b"}' \
      '{"cmd": "rework"}' '{"cmd": "rework $(touch /tmp/x)"}' '{"cmd": "rework `id`"}' '{"cmd": "ask a; rm x"}' \
      '{"cmd": "drop a | b"}' '{"cmd": "edit a && b"}' '{"cmd": "edit a > b"}' '{"cmd": "edit a\nb"}' \
      '{"cmd": "rework \"x\""}' '{"cmd": "rework a\\b"}' '{"cmd": "pull ../../etc"}' '{"cmd": "read -rf"}' \
      '{"cmd": "doc", "pick": "a;b"}' '{"cmd": "EOF", "pick": "cut"}' '{"cmd": "a$b", "pick": "cut"}' \
      '{"cmd": "accept", "bead": "x y"}' '{"cmd": "go", "pick": "a", "bead": "b"}' '{"cmd": "go", "path": "x"}' \
      '{"cmd": 1}' '[]' 'not json' '{"cmd": "clock started 25:00"}' \
      '{"cmd": "accept all five"}' '{"cmd": "hold all"}' '{"cmd": "resume now"}' '{"cmd": "answer the log line"}' \
      '{"cmd": "answer a; b", "bead": "framer-e2e"}' '{"cmd": "diff 12"}'; do
    run post "$b"
    echo "$b: $output"
    [[ $output == "400 "* ]]
  done
  [ ! -e "$W/.framer/inbox.tsv" ]
}

@test "inbox: Frank's commands append one timestamped line each, and nothing else is writable" {
  work
  vs start >/dev/null
  run post '{"cmd": "go"}'
  [[ $output == '200 {"id": "c1"'*' no-store' ]]
  run post '{"cmd": "doc", "pick": "intent-doc-4"}'
  [[ $output == '200 {"id": "c2"'* ]]
  run post '{"cmd": "rework framer-api-orders the total isn'"'"'t checked", "bead": "framer-api-orders"}'
  [[ $output == '200 {"id": "c3"'* ]]
  post '{"cmd": "clock started 14:05"}'
  post '{"cmd": "cap 3"}'
  [ "$(wc -l < "$W/.framer/inbox.tsv")" -eq 5 ]
  run cut -f1,3,4 "$W/.framer/inbox.tsv"
  [ "${lines[0]}" = "$(printf 'c1\t-\tgo')" ]
  [ "${lines[1]}" = "$(printf 'c2\tpick:intent-doc-4\tdoc')" ]
  [ "${lines[2]}" = "$(printf "c3\tbead:framer-api-orders\trework framer-api-orders the total isn't checked")" ]
  [ "${lines[3]}" = "$(printf 'c4\t-\tclock started 14:05')" ]
  cut -f2 "$W/.framer/inbox.tsv" | grep -qxE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}'
  # Any other path, or another method, writes nothing.
  run post '{"cmd": "go"}' "" "" /.framer/run.env
  [[ $output == "404 "* ]]
  run post '{"cmd": "go"}' "" "" /.framer/inbox.tsv
  [[ $output == "404 "* ]]
  run python3 -c 'import sys, urllib.request, urllib.error
try: urllib.request.urlopen(urllib.request.Request(sys.argv[1], data=b"x", method="PUT"), timeout=3)
except urllib.error.HTTPError as e: print(e.code)' "http://127.0.0.1:$FRAMER_DOCS_PORT/.framer/inbox"
  [ "$output" = 501 ]
  [ "$(wc -l < "$W/.framer/inbox.tsv")" -eq 5 ]
  [ -z "$(git -C "$W" status --porcelain)" ]
}

@test "inbox: hold survivors, resume and an answer to a bead's question are taken" {
  work
  vs start >/dev/null
  run post '{"cmd": "hold survivors"}'
  [[ $output == "200 "* ]]
  run post '{"cmd": "resume"}'
  [[ $output == "200 "* ]]
  run post '{"cmd": "answer the moved file is the oracle", "bead": "framer-component-media-move"}'
  [[ $output == "200 "* ]]
  run cut -f3,4 "$W/.framer/inbox.tsv"
  [ "${lines[0]}" = "$(printf -- '-\thold survivors')" ]
  [ "${lines[1]}" = "$(printf -- '-\tresume')" ]
  [ "${lines[2]}" = "$(printf 'bead:framer-component-media-move\tanswer the moved file is the oracle')" ]
}

@test "inbox: a block answer from the strip is taken, and a bad id or words are refused (testFramer-6w8.5)" {
  work
  vs start >/dev/null
  for b in '{"cmd": "block b1"}' '{"cmd": "block retry"}' '{"cmd": "block ../b1 retry"}' '{"cmd": "block b1 $(id)"}' \
      '{"cmd": "block b1 retry; rm x"}' '{"cmd": "block b1 `id`"}' '{"cmd": "block b1;x retry"}'; do
    run post "$b"
    echo "$b: $output"
    [[ $output == "400 "* ]]
  done
  [ ! -e "$W/.framer/inbox.tsv" ]
  run post '{"cmd": "block b1 retry"}'
  [[ $output == "200 "* ]]
  run post '{"cmd": "block b12 run the lint again with more time"}'
  [[ $output == "200 "* ]]
  run cut -f3,4 "$W/.framer/inbox.tsv"
  [ "${lines[0]}" = "$(printf -- '-\tblock b1 retry')" ]
  [ "${lines[1]}" = "$(printf -- '-\tblock b12 run the lint again with more time')" ]
}

@test "inbox: a gate word with no bead is refused, and with one it names that bead (testFramer-own.230)" {
  work
  vs start >/dev/null
  for b in '{"cmd": "accept"}' '{"cmd": "rework the test is weak"}' '{"cmd": "drop out of scope"}' \
      '{"cmd": "diff"}' '{"cmd": "lines"}' '{"cmd": "ask why this file"}' '{"cmd": "rework framer-e2e too weak"}'; do
    run post "$b"
    echo "$b: $output"
    [[ $output == "400 "*"needs the bead the page showed"* ]]
  done
  [ ! -e "$W/.framer/inbox.tsv" ]
  run post '{"cmd": "accept", "bead": "framer-api-orders"}'
  [[ $output == "200 "* ]]
  [ "$(cut -f3,4 "$W/.framer/inbox.tsv")" = "$(printf 'bead:framer-api-orders\taccept')" ]
}

@test "commands.js: every gate word and the queue's rework carry their bead (testFramer-own.230)" {
  js=$ROOT/templates/framer/viewer/commands.js
  body=$(sed -n '/function gatePanel/,/^  }$/p' "$js")
  for w in accept diff lines; do
    [[ $body == *"button(\"$w\", \"$w\", { bead: live }"* ]]
  done
  for w in rework drop ask; do
    [[ $body == *"withText(\"$w:\" + live, \"$w\", \"$w\", "*", { bead: live })"* ]]
  done
  grep -q 'withText("qrework:" + full, "rework", "rework", "why", { bead: full }, "rework " + full + " ")' "$js"
  # framer-gate checks a page answer's bead before it acts.
  grep -q '^```bash answer-check$' "$ROOT/skills/framer-gate/SKILL.md"
  grep -q 'answer-check' "$ROOT/skills/framer-run/SKILL.md"
}

@test "inbox: in the VM the origin carries the port offset" {
  work
  FRAMER_PORT_OFFSET=10000 vs start >/dev/null
  run post '{"cmd": "hold"}' "" "http://localhost:$((FRAMER_DOCS_PORT + 10000))"
  [[ $output == "200 "* ]]
}

@test "inbox: the server takes exactly the words in the contract's Frank says table" {
  want=$(awk '/^\| Frank says \| Effect \|/ { on = 1; next } on && /^\|---/ { next } on && /^\|/ { print; next } on { exit }' \
      "$ROOT/docs/design/skills.md" | cut -d'|' -f2 | grep -oE '`[^`]+`' | tr -d '`' | grep -v '^<' | cut -d' ' -f1 | sort -u)
  got=$(python3 "$ROOT/skills/framer-run/viewer-serve.py" --commands | sort -u)
  diff <(echo "$want") <(echo "$got")
}

@test "commands.js: the go panel reads plan.json and its warning lines and draws them above go (testFramer-own.165)" {
  js=$ROOT/templates/framer/viewer/commands.js
  grep -q 'getText("plan.json")' "$js"
  grep -q '/^warning:' "$js"
  # Warnings, summary, reserve and Skipped list are drawn before the go row.
  body=$(sed -n '/function planPanel/,/^  }$/p' "$js")
  [[ $body == *'"warn plan-warn"'*'"plan-summary"'*'"plan-reserve"'*'"plan-skipped"'*'button("go", "go"'* ]]
  grep -q 'starts `warning: `' "$ROOT/skills/framer-plan/SKILL.md"
}

@test "commands.js: the go panel shows each plan question and its level above go, answerable as a pick (testFramer-own.171)" {
  js=$ROOT/templates/framer/viewer/commands.js
  grep -q 'function parseAsks' "$js"
  # picks.md is read on BUILD too, since a question stays open into the build.
  grep -q 'if (t === "RECON" || t === "BUILD") jobs.push(getText("picks.md")' "$js"
  body=$(sed -n '/function planPanel/,/^  }$/p' "$js")
  [[ $body == *'"warn plan-warn"'*'askRows('*'button("go", "go"'* ]]
  rows=$(sed -n '/function askRows/,/^  }$/p' "$js")
  [[ $rows == *'"plan-ask-q"'*'"plan-ask-level"'*'{ pick: a.key }'* ]]
  grep -q 'Level:' "$ROOT/skills/framer-plan/SKILL.md"
  grep -q 'upgrade.sh' "$ROOT/skills/framer-run/SKILL.md"
}

@test "commands.js: ships versioned, builds DOM from text only, and posts only to the inbox" {
  js=$ROOT/templates/framer/viewer/commands.js
  grep -q '<script src="commands.js?v=0"></script>' "$ROOT/templates/framer/viewer/index.html"
  grep -q '<section id="controls" hidden></section>' "$ROOT/templates/framer/viewer/index.html"
  ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js"
  [ "$(grep -c 'method: "POST"' "$js")" -eq 1 ]
  grep -q 'var POST_URL = new URL("inbox", DOCDIR);' "$js"
  grep -q '"X-Framer-Token": t' "$js"
}

@test "banner.js: unread auto-merged capabilities show on every tab with their summary, from text only (testFramer-own.170)" {
  js=$ROOT/templates/framer/viewer/banner.js
  grep -q '<script src="banner.js?v=0"></script>' "$ROOT/templates/framer/viewer/index.html"
  grep -q '<section id="cap-banner" class="cap-banner" hidden></section>' "$ROOT/templates/framer/viewer/index.html"
  ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js"
  # The block strip (testFramer-6w8.5) is its one POST, to the inbox.
  [ "$(grep -c 'method: "POST"' "$js")" -eq 1 ]
  grep -q 'get("gate-log.md")' "$js"
  grep -q 'line === "Kind: capability"' "$js"
  grep -q 'get("explain/" + it.id + ".md")' "$js"
  grep -q 'm\[2\] === "read" || m\[2\] === "rework"' "$js"
  work
  [ -f "$W/.framer/viewer/banner.js" ]
}

@test "steward.js: a Tell the run box on every tab posts say, shows the steward's state and reply as text, and a static export has none (testFramer-6w8.4)" {
  js=$ROOT/templates/framer/viewer/steward.js
  grep -q '<script src="steward.js?v=0"></script>' "$ROOT/templates/framer/viewer/index.html"
  ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js"
  [ "$(grep -c 'method: "POST"' "$js")" -eq 1 ]
  grep -q 'var POST_URL = new URL("inbox", DOCDIR);' "$js"
  grep -q 'if (document.documentElement.hasAttribute("data-snapshot")) return;' "$js"
  command -v node >/dev/null || skip "needs node for the stand-in page"
  run node "$BATS_TEST_DIRNAME/viewer/steward-page.js" "$js"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(jq -r .label <<<"$output")" = "Tell the run" ]
  # The box sits above the commands, outside them, so Explore shows it too.
  [ "$(jq -r .before_controls <<<"$output")" = true ]
  [ "$(jq -r '.posts | length' <<<"$output")" = 1 ]
  [ "$(jq -r '.posts[0].url' <<<"$output")" = "http://localhost:1/.framer/inbox" ]
  [ "$(jq -r '.posts[0].token' <<<"$output")" = "tok-1" ]
  # Quotes and shell characters become plain words the server takes.
  [ "$(jq -c '.posts[0].body' <<<"$output")" = '{"cmd":"say test the parser '"'"'more'"'"' deeply now"}' ]
  [ "$(jq -r .after_send <<<"$output")" = "Sent: test the parser 'more' deeply now. Waiting for the steward." ]
  [ "$(jq -r .in_hand <<<"$output")" = "With the steward since 14:05." ]
  [ "$(jq -r .reply <<<"$output")" = "The steward: <b>Held</b>. Reserve beads wait." ]
  [ "$(jq -r .empty_posts <<<"$output")" = 1 ]
  run node "$BATS_TEST_DIRNAME/viewer/steward-page.js" "$js" snapshot
  echo "$output"
  [ "$(jq -r .box <<<"$output")" = false ]
  [ "$(jq -r .fetches <<<"$output")" = 0 ]
}

@test "inbox: say takes the user's plain words for the steward, and refuses shell or nothing (testFramer-6w8.4)" {
  run python3 - "$ROOT/skills/framer-run/viewer-serve.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vs", sys.argv[1])
vs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vs)
ok = ["say test the parser more deeply, then hold", "say isn't the e2e lane done? 50% off"]
bad = ["say", "say ", "say $(id)", "say a; b", "say <b>x</b>", "say " + "x" * 301, 'say "q"', "say -x"]
for c in ok:
    print("ok" if vs.check('{"cmd": %s}' % __import__("json").dumps(c)) == ("-", c) else "wrong " + c)
for c in bad:
    try:
        vs.check('{"cmd": %s}' % __import__("json").dumps(c))
        print("took " + c)
    except ValueError:
        print("refused")
PY
  echo "$output"
  [ "$(sort -u <<<"$output" | tr '\n' ,)" = "ok,refused," ]
}

@test "banner.js: the block strip reads blocks.tsv, shows on every tab, posts to the inbox with the token, and not in an export (testFramer-6w8.5)" {
  js=$ROOT/templates/framer/viewer/banner.js
  html=$ROOT/templates/framer/viewer/index.html
  grep -q '<section id="block-strip" class="cmd-panel cmd-deaf"' "$html"
  # Above the capability banner, outside the doc and Explore, so every tab shows it.
  [ "$(grep -n 'id="block-strip"' "$html" | cut -d: -f1)" -lt "$(grep -n 'id="cap-banner"' "$html" | cut -d: -f1)" ]
  grep -q 'getText("blocks.tsv")' "$js"
  grep -q 'var POST_URL = new URL("inbox", DOCDIR);' "$js"
  grep -q '"X-Framer-Token": t' "$js"
  grep -q 'document.documentElement.hasAttribute("data-snapshot")) return;' "$js"
  # No tab test hides it.
  ! grep -q 'location.hash' "$js"
}

# A page test with no browser: banner.js runs in node against a small
# stand-in DOM and fetch, draws the strip from blocks.tsv, and each press
# posts its words.
@test "banner.js: the strip draws each open block with its buttons and a box, and each press posts its words (testFramer-6w8.5)" {
  command -v node >/dev/null || skip "no node"
  run node "$BATS_TEST_DIRNAME/viewer/strip_test.js" "$ROOT/templates/framer/viewer/banner.js"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "strip ok" ]
}

@test "entries.js: every entry ID on the page gets its content on hover and opens its file, on every view" {
  js=$ROOT/templates/framer/viewer/entries.js
  grep -q '<script src="entries.js?v=0"></script>' "$ROOT/templates/framer/viewer/index.html"
  grep -q 'new MutationObserver' "$js"
  grep -q 'window.framerOpenSource = openSource;' "$ROOT/templates/framer/viewer/viewer.js"
  ! grep -qE 'innerHTML|insertAdjacentHTML|outerHTML|document\.write|eval\(' "$js"
  grep -q 'el("p", "note", ENTRY_KEY)' "$ROOT/templates/framer/viewer/explore.js"
  grep -q 'c.id = "entry-" + id;' "$ROOT/templates/framer/viewer/explore.js"
  grep -q 'white-space: pre-line' "$ROOT/templates/framer/viewer/viewer.css"
}

@test "entries.js: parses expectations.md and picks.md into hovers and file lines" {
  command -v node >/dev/null || skip "no node"
  run node -e '
    var noop = function () {};
    global.window = global;
    global.location = { href: "http://h/.framer/viewer/index.html" };
    global.document = { body: {}, addEventListener: noop, querySelectorAll: function () { return []; } };
    global.MutationObserver = function () { this.observe = noop; };
    global.fetch = function () { return Promise.reject(new Error("offline")); };
    global.setInterval = noop;
    require(process.argv[1]);
    var E = window.framerEntries;
    var e = E.parseEntries("# Expectations\n\n### char-3 (rank 4) [claude]\nClaim: an export keeps every message.\nSource: logs/run.log\nConfidence: none\n\n### doc-1 (rank 2) [claude]\nClaim: -a -i exits 2.\n");
    var p = E.parsePicks("## intent-char-3\nKind: intent\nQ: Must an export keep every message?\nPick: char [default]\n## other\nQ: no\n");
    console.log(e["char-3"].line, e["char-3"].Claim, e["doc-1"].line, p["intent-char-3"].line, p["intent-char-3"].Pick, p["intent-char-3"].Q);
  ' "$ROOT/templates/framer/viewer/entries.js"
  [ "$status" -eq 0 ]
  [ "$output" = "3 an export keeps every message. 8 1 char [default] Must an export keep every message?" ]
}

@test "explore.js: the Tests table and a test's page name its layer from harness/<layer>/" {
  js=$ROOT/templates/framer/viewer/explore.js
  grep -q 'table(\["Test", "Layer", "Kind", "Drives"' "$js"
  grep -q 'add(td(null), layerBadge(tt)), add(td(null), kindBadge(tt.kind))' "$js"
  grep -q 'add(dl, el("dt", "", "Layer")' "$js"
  for l in unit component api e2e; do grep -q "^    $l: \[" "$js"; done
}

# testFramer-7qn: run 12's cold read found counts that didn't add up and
# kill counts that read as comparable when each test had its own sample.
@test "explore.js: mutant counts add up on both sides, stale results say why, and kill samples say they're per test" {
  js=$ROOT/templates/framer/viewer/explore.js
  grep -q '"mutants after. " + mutLine(ma) + " Before: " + mutLine(mb)' "$js"
  grep -q '(c.survived + c.hidden - c.leftOut) + " survived, "' "$js"
  grep -q 'o === "stale" ? STALE : undefined' "$js"
  grep -q 'if (c.stale) parts.push(c.stale + " stale");' "$js"
  grep -q 'of a sample of " + t.kills.run + " mutants run against this test."' "$js"
  ! grep -q 'run against every test' "$js"
  grep -q '"Its kill check killed "' "$js"
}

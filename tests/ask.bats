#!/usr/bin/env bats
# The viewer's Ask panel (testFramer-own.136). POST /.framer/ask takes a
# question with the view it came from, adds that view's context from the
# Explore tree and streams the analyst's answer back. A stub claude
# (tests/ask/stub-claude.py) stands in for the analyst, except in the last
# test, which runs the real one when FRAMER_ASK_LIVE=1.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  REAL_HOME=$HOME
  load helpers
  isolate_home
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  R="$BATS_TEST_TMPDIR/run"
  export STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB_DIR"
  export FRAMER_ASK_CLAUDE="$ROOT/tests/ask/stub-claude.py"
  ASK="$ROOT/skills/framer-run/ask.py"
}

teardown() {
  [[ -n ${SERVER:-} ]] && kill "$SERVER" 2>/dev/null || true
}

# make_run recon|build|wrap from explore.bats: a run's measured files.
eval "$(sed -n '/^make_run() {/,/^}/p' "$BATS_TEST_DIRNAME/../skills/framer-run/explore.bats")"

# A wrap-stage run with its Explore tree written.
run_with_tree() {
  make_run wrap
  FRAMER_OUTLINE=${FRAMER_OUTLINE:-off} python3 "$ROOT/skills/framer-run/explore.py" "$R" >/dev/null
}

# Serve $R with viewer-serve.py, as viewer.sh does, under the current env.
serve() {
  mkdir -p "$R/.framer/logs"
  echo "tok-$RANDOM-$RANDOM" > "$R/.framer/logs/viewer.token"
  echo "$PORT" > "$R/.framer/logs/viewer.port"
  (cd "$R" && exec python3 "$ROOT/skills/framer-run/viewer-serve.py" "$PORT" 127.0.0.1 "$R" > "$BATS_TEST_TMPDIR/serve.log" 2>&1) &
  SERVER=$!
  local _
  for _ in $(seq 100); do
    python3 -c 'import socket, sys; socket.create_connection(("127.0.0.1", int(sys.argv[1])), 1)' "$PORT" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}

# ask <json> [token] [origin] [content-type]: the status, then each line of the body.
ask() {
  python3 - "http://127.0.0.1:$PORT/.framer/ask" "$1" "${2:-$(cat "$R/.framer/logs/viewer.token")}" \
    "${3:-http://localhost:$PORT}" "${4:-application/json}" <<'PY'
import sys, urllib.request, urllib.error
url, body, token, origin, ctype = sys.argv[1:]
h = {"Content-Type": ctype}
if token != "-": h["X-Framer-Token"] = token
if origin != "-": h["Origin"] = origin
req = urllib.request.Request(url, data=body.encode(), headers=h, method="POST")
try:
    r = urllib.request.urlopen(req, timeout=30)
    print(r.status, r.headers.get("Content-Type"))
    for line in r:
        print(line.decode().rstrip("\n"))
except urllib.error.HTTPError as e:
    print(e.code, e.read().decode())
PY
}

# The done event of the last ask, as JSON.
done_ev() { grep '"type": "done"' <<<"$output" | tail -n 1; }

@test "ask: no token, a wrong one, another origin or host, or no origin is refused, and no analyst starts" {
  make_run recon
  serve
  q='{"q": "why?", "view": {"hash": "#explore/map"}}'
  for args in "-" "wrong" "  "; do
    run ask "$q" "$args"
    [[ $output == "403 "* ]]
  done
  for o in - http://evil.example "http://localhost:$((PORT + 1))" "https://localhost:$PORT" null; do
    run ask "$q" "" "$o"
    echo "$o: $output"
    [[ $output == "403 "* ]]
  done
  run python3 -c 'import sys, urllib.request, urllib.error
req = urllib.request.Request(sys.argv[1], data=b"{}", method="POST", headers={"Content-Type": "application/json",
      "X-Framer-Token": open(sys.argv[2]).read().strip(), "Origin": "http://localhost:" + sys.argv[3], "Host": "evil.example"})
try: urllib.request.urlopen(req, timeout=3)
except urllib.error.HTTPError as e: print(e.code)' "http://127.0.0.1:$PORT/.framer/ask" "$R/.framer/logs/viewer.token" "$PORT"
  [ "$output" = 403 ]
  [ ! -e "$STUB_DIR/argv" ]
  [ ! -e "$R/.framer/logs/ask.log" ]
}

@test "ask: a long body or question, a bad view, another type or not JSON is refused" {
  make_run recon
  serve
  long=$(python3 -c 'print("x" * 1001)')
  huge=$(python3 -c 'print("x" * 7000)')
  for b in "{\"q\": \"$long\"}" '{"q": ""}' '{"q": 5}' '{"q": "a", "cmd": "go"}' '{"q": "a", "view": {"hash": "#x", "path": "/etc"}}' \
      '{"q": "a", "view": {"doc": "../../etc/passwd"}}' '{"q": "a", "view": "map"}' '[]' 'not json' \
      "{\"q\": \"a\", \"view\": {\"row\": \"$(python3 -c 'print("r" * 2001)')\"}}"; do
    run ask "$b"
    echo "${b:0:60}: ${output:0:120}"
    [[ $output == "400 "* ]]
  done
  run ask "{\"q\": \"$huge\"}"
  [[ $output == "413 "* ]]
  run ask '{"q": "a"}' "" "" text/plain
  [[ $output == "415 "* ]]
  [ ! -e "$STUB_DIR/argv" ]
}

@test "ask: the answer streams back with the view's context, its proposals, cost and the running total" {
  run_with_tree
  serve
  run ask '{"q": "why did m1 survive?", "view": {"hash": "#explore/file/orders.py/after/L2"}}'
  echo "$output"
  [[ ${lines[0]} == "200 application/x-ndjson" ]]
  grep -q '"type": "context", "view": "file sut/pkg/orders.py, line 2"' <<<"$output"
  grep -q '"type": "tool", "name": "Read", "detail": "sut/pkg/orders.py"' <<<"$output"
  [ "$(grep -c '"type": "text"' <<<"$output")" -ge 3 ]
  d=$(done_ev)
  [ "$(jq -r .answer <<<"$d")" = "$(printf 'm1 survived because no test checks 5 itself.\n\nPROPOSE: test m1 no test holds the boundary at 5\n')" ]
  [ "$(jq -c .proposals <<<"$d")" = '[{"kind":"test","cmd":"propose test m1 no test holds the boundary at 5","label":"Write a test that kills m1"}]' ]
  [ "$(jq -r .cost_usd <<<"$d")" = 0.01 ]
  [ "$(jq -c .total <<<"$d")" = '{"questions":1,"cost_usd":0.01,"tokens":370}' ]
  # The prompt carries the question and the context, and says what's in it.
  grep -q 'Frank asks, from the viewer.s file sut/pkg/orders.py, line 2 view:' "$STUB_DIR/prompts"
  grep -q '^why did m1 survive?$' "$STUB_DIR/prompts"
  grep -q 'included: file sut/pkg/orders.py; ' "$STUB_DIR/prompts"
  # A second question goes to the same session, and costs only its share.
  run ask '{"q": "is test_total worth keeping?", "view": {"hash": "#explore/test/test_total"}}'
  d=$(done_ev)
  [ "$(jq -r .cost_usd <<<"$d")" = 0.01 ]
  [ "$(jq -r .total.questions <<<"$d")" = 2 ]
  [ "$(wc -l < "$STUB_DIR/pid")" -eq 1 ]
  # The log has a header and a line a question, with tokens and cost.
  [ "$(wc -l < "$R/.framer/logs/ask.log")" -eq 3 ]
  run cut -f2-4,6-11 "$R/.framer/logs/ask.log"
  [ "${lines[1]}" = "$(printf 'q1\tfile sut/pkg/orders.py, line 2\tok\t10\t20\t300\t40\t0.010000\twhy did m1 survive?')" ]
  [ "${lines[2]}" = "$(printf 'q2\ttest test_total\tok\t10\t20\t300\t40\t0.010000\tis test_total worth keeping?')" ]
  run python3 "$ASK" totals "$R"
  [ "$output" = '{"questions": 2, "cost_usd": 0.02, "tokens": 740}' ]
}

@test "context: a line view holds the source, the line's mutants with classes and killers, its tests and coverage before and after" {
  run_with_tree
  run python3 "$ASK" context "$R" '#explore/file/orders.py/after/L2'
  echo "$output"
  [[ ${lines[0]} == "view: file sut/pkg/orders.py, line 2" ]]
  [ "${lines[1]}" = "included: file sut/pkg/orders.py; coverage before and after; lines 1-8; 1 mutant in full; 1 other survivors with classes; killers of 1 mutants" ]
  [[ $output == *"   2      if n > 5:"* ]]
  [[ $output == *"- m1 line 2 boundary: \`if n >= 5:\`, before survived, after survived, class behavior (boundary change the tests run but don't check)"* ]]
  [[ $output == *"Line 2 before: hit, branches 0 of 1, never taken [4]"* ]]
  [[ $output == *"Harness tests that run line 2: test_big_order_is_refused"* ]]
  [[ $output == *"Killed mutants with their killers: m2 by harness/unit/test_orders.py::test_total"* ]]
  [[ $output == *"Coverage after: missed lines 4."* ]]
}

@test "context: with tree-sitter, a line view names its function and that function's branch tree" {
  command -v uv >/dev/null || skip "needs uv for the outline"
  # isolate_home moved HOME, so point uv at the real cache the outline's wheels sit in.
  UV_CACHE_DIR=$REAL_HOME/.cache/uv FRAMER_OUTLINE=on run_with_tree
  run python3 "$ASK" context "$R" '#explore/file/orders.py/after/L2'
  echo "$output"
  [[ ${lines[0]} == "view: file sut/pkg/orders.py, line 2" ]]
  [[ ${lines[1]} == "included: file sut/pkg/orders.py; outline of 2 functions; coverage before and after; lines 1-4; branch tree of order; "* ]]
  [[ $output == *"### Line 2 in order"* ]]
  [[ $output == *"Branch tree of order:"*"if line 2 \`if n > 5:\`"* ]]
  run python3 "$ASK" context "$R" '#explore/file/orders.py/after/tree'
  [[ ${lines[0]} == "view: file sut/pkg/orders.py, branch tree" ]]
  [[ $output == *"### Branch tree"*"order:"* ]]
}

@test "context: a mutant, a test, a stake, the map and a doc row each get their own slice, cut to the cap" {
  run_with_tree
  run python3 "$ASK" context "$R" '#explore/file/orders.py/after' m3
  [[ ${lines[0]} == "view: file sut/pkg/orders.py, mutant m3" ]]
  [[ $output == *"### Mutants in focus"*"- m3 line 3 string:"*"class wording-only"* ]]
  run python3 "$ASK" context "$R" '#explore/test/test_big_order_is_refused'
  [[ ${lines[0]} == "view: test test_big_order_is_refused" ]]
  [[ $output == *"Expectation doc-1 (rank 2): an order over 5 is refused"*"Source: sut/README.md:3"* ]]
  [[ $output == *"Driver: stake 1, doc-1"* ]]
  [[ $output == *"def test_big_order_is_refused():"* ]]
  run python3 "$ASK" context "$R" '#explore/stake/stake-1'
  [[ ${lines[0]} == "view: stake stake 1" ]]
  [[ $output == *"- test harness/unit/test_orders.py::test_big_order_is_refused"* ]]
  run python3 "$ASK" context "$R" '#explore/map'
  [[ ${lines[0]} == "view: map" ]]
  [[ $output == *"mutants before: 3 total"* ]]
  run python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import ask
t, inc, label = ask.context(sys.argv[2], {"doc": "BUILD", "row": "Unread | Orders (framer-unit-orders) | 12"})
print(label); print("; ".join(inc)); print(t)' "$ROOT/skills/framer-run" "$R"
  [ "${lines[0]}" = BUILD ]
  [ "${lines[1]}" = "the BUILD row; run state" ]
  [[ $output == *"Unread | Orders (framer-unit-orders) | 12"* ]]
  run python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import ask
ask.CONTEXT_MAX = 200
t, inc, label = ask.context(sys.argv[2], {"hash": "#explore/file/orders.py"})
print(len(t) < 260, inc[-1])' "$ROOT/skills/framer-run" "$R"
  [ "$output" = "True cut at 200 characters" ]
}

@test "proposals: a known kind, a well-formed id and a why make a button, and shell or HTML in the why is cut to words" {
  run python3 -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import ask
text = """Answer.
PROPOSE: test pkg.m1 the boundary at 5 is unchecked
- PROPOSE: drop harness/unit/test_orders.py::test_total it repeats test_add
PROPOSE: reclass m3 equivalent only the case of a codec name changes
PROPOSE: reclass m4 bogus-class x
PROPOSE: test m1 $(touch /tmp/pwned); rm -rf x
PROPOSE: test m2 calls order(5) and wants "ok", since n > 5 <img src=x onerror=alert(1)>
PROPOSE: drop a[1] x
PROPOSE: test ../../etc x
PROPOSE: write the file
PROPOSE: test pkg.m1 a second one for the same mutant
"""
for p in ask.proposals(text): print(json.dumps(p))' "$ROOT/skills/framer-run"
  echo "$output"
  [ "${#lines[@]}" -eq 5 ]
  [ "${lines[0]}" = '{"kind": "test", "cmd": "propose test pkg.m1 the boundary at 5 is unchecked", "label": "Write a test that kills pkg.m1"}' ]
  [ "${lines[1]}" = '{"kind": "drop", "cmd": "propose drop harness/unit/test_orders.py::test_total it repeats test_add", "label": "Drop test harness/unit/test_orders.py::test_total"}' ]
  [ "${lines[2]}" = '{"kind": "reclass", "cmd": "propose reclass m3 equivalent only the case of a codec name changes", "label": "Reclass m3 as equivalent"}' ]
  [ "$(jq -r .cmd <<<"${lines[3]}")" = "propose test m1 touch /tmp/pwned rm -rf x" ]
  [ "$(jq -r .cmd <<<"${lines[4]}")" = "propose test m2 calls order 5 and wants 'ok', since n over 5 under img src=x onerror=alert 1 over" ]
}

@test "proposals: a method mutant's id with U+01C1 makes a button, and a look-alike or a leading one doesn't (testFramer-own.166)" {
  run python3 -c 'import sys, json; sys.path.insert(0, sys.argv[1]); import ask
text = """PROPOSE: test utility.x\u01c1IncrementalMerger\u01c1_get_json_files__mutmut_11 no test checks the exit code
PROPOSE: reclass utility.x\u01c1IncrementalMerger\u01c1_get_json_files__mutmut_11 behavior exit 1 becomes exit 0
PROPOSE: test utility.x\u01c0Foo\u01c0_bar__mutmut_1 a look-alike bar
PROPOSE: test \u01c1lead__mutmut_1 starts with the bar
"""
for p in ask.proposals(text): print(json.dumps(p, ensure_ascii=False))' "$ROOT/skills/framer-run"
  echo "$output"
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = '{"kind": "test", "cmd": "propose test utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11 no test checks the exit code", "label": "Write a test that kills utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11"}' ]
  [[ ${lines[1]} == '{"kind": "reclass", "cmd": "propose reclass utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11 behavior exit 1 becomes exit 0"'* ]]
}

@test "propose: the inbox takes a method mutant's id with U+01C1, from the page and from the analyst's command (testFramer-own.166)" {
  make_run build
  serve
  cd "$R"
  id='utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11'
  run python3 "$ASK" propose test "$id" no test checks the exit code
  echo "$output"
  [ "$status" -eq 0 ]
  run python3 -c 'import sys, json, urllib.request, urllib.error
req = urllib.request.Request(sys.argv[1], data=json.dumps({"cmd": sys.argv[2]}).encode(), method="POST",
      headers={"Content-Type": "application/json", "X-Framer-Token": open(sys.argv[3]).read().strip(), "Origin": sys.argv[4]})
print(urllib.request.urlopen(req, timeout=3).status)' "http://127.0.0.1:$PORT/.framer/inbox" "propose reclass $id behavior exit 1 becomes exit 0" \
    "$R/.framer/logs/viewer.token" "http://localhost:$PORT"
  [ "$output" = 200 ]
  [ "$(cut -f4 .framer/inbox.tsv | head -n 1)" = "propose test $id no test checks the exit code" ]
  [ "$(cut -f4 .framer/inbox.tsv | tail -n 1)" = "propose reclass $id behavior exit 1 becomes exit 0" ]
  run python3 "$ASK" propose test 'utility.xǀFoo__mutmut_1' a look-alike
  [ "$status" -eq 2 ]
  [ "$(wc -l < .framer/inbox.tsv)" -eq 2 ]
}

@test "context: during the build, coverage after says not measured yet, and the merges and kill checks since recon show (testFramer-own.166)" {
  make_run build
  printf '# Gate log\n\n## T+20 live framer-unit-orders\nMerge: `abc1234`, Unit: big orders\n' > "$R/.framer/gate-log.md"
  mkdir -p "$R/.framer/briefs"
  printf 'Fails: test_big_order_is_refused\nProves: 6 is refused\nBreak: sut/pkg/orders.py:2\n' > "$R/.framer/briefs/framer-unit-orders.md"
  printf 'm1\tsut/pkg/orders.py\tframer-unit-orders\t2\tboundary\tsurvived\n' > "$R/.framer/gain/survivor-kills.tsv"
  FRAMER_OUTLINE=off python3 "$ROOT/skills/framer-run/explore.py" "$R" >/dev/null
  run python3 "$ASK" context "$R" '#explore/file/orders.py/after' m1
  echo "$output"
  [[ ${lines[1]} == *"coverage before (after not measured yet); 1 merge since recon"* ]]
  [[ ${lines[1]} != *"coverage before and after"* ]]
  [[ $output == *"Coverage after: not measured yet. It's measured at wrap, so read before as the recon baseline, not as now."* ]]
  [[ $output == *"Merged since recon, touching this file: T+20 framer-unit-orders added test_big_order_is_refused, kill check killed none, survived m1"* ]]
  [[ $output == *"Kill checks on m1 after merges: survived framer-unit-orders (T+20)"* ]]
}

@test "analyst: Read, Grep, Glob and the one propose command, dontAsk, project settings, no MCP, and no parent session's marks" {
  run python3 "$ASK" argv "$R"
  echo "$output"
  args=$(tr '\n' ' ' <<<"$output")
  [[ $args == *" -p --input-format stream-json --output-format stream-json --verbose --include-partial-messages "* ]]
  [[ $args == *" --tools Read,Grep,Glob,Bash --allowedTools Bash(python3 .claude/skills/framer-run/ask.py propose *) --permission-mode dontAsk "* ]]
  [[ $args == *" --setting-sources project --strict-mcp-config --no-session-persistence --max-budget-usd 2.00 "* ]]
  [[ $args != *dangerously* && $args != *bypassPermissions* ]]
  [ "$(grep -c '^--allowedTools$' <<<"$output")" -eq 1 ]
  [[ $output == *"--append-system-prompt"*"You can't change anything."* ]]
  # The session the server starts drops CLAUDECODE, as the manual's headless launch does.
  make_run recon
  CLAUDECODE=1 CLAUDE_CODE_ENTRYPOINT=cli serve
  ask '{"q": "hi"}' > /dev/null
  ! grep -qx 'CLAUDECODE' "$STUB_DIR/env"
  ! grep -qx 'CLAUDE_CODE_ENTRYPOINT' "$STUB_DIR/env"
  ! grep -q -- '--resume' "$STUB_DIR/argv"
}

@test "caps: a question past FRAMER_ASK_SECONDS or FRAMER_ASK_TOKENS is interrupted and logged as capped" {
  make_run recon
  FRAMER_ASK_SECONDS=2 FRAMER_ASK_TOKENS=500 serve
  run ask '{"q": "SLEEP please"}'
  [ "$(done_ev | jq -r .status)" = "capped: 2 s" ]
  run ask '{"q": "TOKENS please"}'
  [ "$(done_ev | jq -r .status)" = "capped: 500 output tokens" ]
  [ "$(cut -f4 "$R/.framer/logs/ask.log" | tail -n 2 | tr '\n' ,)" = "capped: 2 s,capped: 500 output tokens," ]
  # The interrupted session still answers the next one.
  run ask '{"q": "and now?"}'
  [ "$(done_ev | jq -r .status)" = ok ]
  [ "$(wc -l < "$STUB_DIR/pid")" -eq 1 ]
}

@test "caps: a second question while one runs gets 409, and a spent run budget starts nothing" {
  make_run recon
  FRAMER_ASK_SECONDS=6 serve
  ask '{"q": "SLEEP long"}' > "$BATS_TEST_TMPDIR/first.out" &
  first=$!
  for _ in $(seq 100); do grep -q SLEEP "$STUB_DIR/prompts" 2>/dev/null && break; sleep 0.1; done
  run ask '{"q": "me too"}'
  [[ $output == "409 "*"another question"* ]]
  wait "$first"
  printf '# h\n2026-12-04T10:00:00\tq1\tmap\tok\t1\t0\t0\t0\t0\t9.5\tx\n' > "$R/.framer/logs/ask.log"
  rm "$STUB_DIR/pid"
  kill "$SERVER"; wait "$SERVER" 2>/dev/null || true
  serve
  run ask '{"q": "more?"}'
  grep -q '"type": "error", "error": "the Ask budget of \$5.00 for this run is spent' <<<"$output"
  [ ! -e "$STUB_DIR/pid" ]
}

@test "propose: the analyst's command posts to the inbox through the server, and bad arguments or a stopped viewer file nothing" {
  make_run build
  serve
  cd "$R"
  run python3 "$ASK" propose test m1 no test holds the boundary at 5
  [ "$status" -eq 0 ]
  [[ $output == "filed as page command c1: propose test m1 no test holds the boundary at 5" ]]
  [ "$(cut -f3,4 .framer/inbox.tsv)" = "$(printf -- '-\tpropose test m1 no test holds the boundary at 5')" ]
  for a in "test m1" "write m1 x" "test m1 \$(id)" "test m1 a;b" "reclass m3 bogus x" "drop ../../x\` y"; do
    # shellcheck disable=SC2086
    run python3 "$ASK" propose $a
    [ "$status" -eq 2 ]
  done
  [ "$(wc -l < .framer/inbox.tsv)" -eq 1 ]
  kill "$SERVER"; wait "$SERVER" 2>/dev/null || true
  run python3 "$ASK" propose test m1 why not
  [ "$status" -eq 1 ]
  [ "$(wc -l < .framer/inbox.tsv)" -eq 1 ]
}

@test "propose: the server's propose word takes test, drop and reclass, and refuses the rest" {
  make_run recon
  serve
  post() {
    python3 -c 'import sys, json, urllib.request, urllib.error
req = urllib.request.Request(sys.argv[1], data=json.dumps({"cmd": sys.argv[2]}).encode(), method="POST",
      headers={"Content-Type": "application/json", "X-Framer-Token": open(sys.argv[3]).read().strip(), "Origin": sys.argv[4]})
try: print(urllib.request.urlopen(req, timeout=3).status)
except urllib.error.HTTPError as e: print(e.code)' "http://127.0.0.1:$PORT/.framer/inbox" "$1" "$R/.framer/logs/viewer.token" "http://localhost:$PORT"
  }
  [ "$(post 'propose test pkg.orders.x_order__mutmut_1 hold the boundary')" = 200 ]
  [ "$(post 'propose drop harness/unit/test_orders.py::test_total it repeats another test')" = 200 ]
  [ "$(post 'propose reclass m3 equivalent the case of a codec name')" = 200 ]
  for c in 'propose' 'propose test m1' 'propose rm m1 x' 'propose test m1 $(id)' 'propose reclass m3 bogus x' \
      'propose drop a[1] x' 'propose test m1 x; y'; do
    [ "$(post "$c")" = 400 ]
  done
  [ "$(wc -l < "$R/.framer/inbox.tsv")" -eq 3 ]
}

# testFramer-own.170: an auto-merged capability gets one "explain this
# capability" summary from the analyst, cached for the queue and banner.
cap_run() {
  mkdir -p "$R/.framer/logs" "$R/.framer/briefs" "$R/harness/support/auth"
  git -C "$R" init -q -b main
  echo x > "$R/README" && git -C "$R" add README && git -C "$R" commit -qm init
  git -C "$R" checkout -qb bead/framer-cap-auth
  printf 'login() { echo token-for-$FRAMER_BEAD; }\n' > "$R/harness/support/auth/env.sh"
  git -C "$R" add harness && git -C "$R" commit -qm "framer-cap-auth: auth"
  git -C "$R" checkout -q main
  git -C "$R" merge -q --no-ff -m "Merge framer-cap-auth: Capability: auth" bead/framer-cap-auth
  printf '[{"id":"framer-cap-auth","title":"Capability: auth","labels":["capability"],"description":"Log in once.\\n\\nProvides: login, a token per bead\\nVerify: harness/support/auth/check\\nFiles: harness/support/auth/"}]\n' > "$R/.framer/logs/gate-framer-cap-auth.bead"
  printf 'Proves: login hands each bead its own token\n' > "$R/.framer/briefs/framer-cap-auth.md"
  printf 'auth gives every test a logged-in token named for its bead.\n' > "$STUB_DIR/answer"
}

@test "explain: a merged capability's summary comes from the analyst once, then from the cache (testFramer-own.170)" {
  cap_run
  run python3 "$ASK" explain "$R" framer-cap-auth
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(cat "$R/.framer/explain/framer-cap-auth.md")" = "auth gives every test a logged-in token named for its bead." ]
  grep -q 'Explain this capability' "$STUB_DIR/prompts"
  grep -q 'Provides: login, a token per bead' "$STUB_DIR/prompts"
  grep -q 'Proves: login hands each bead its own token' "$STUB_DIR/prompts"
  grep -qF '+login() { echo token-for-$FRAMER_BEAD; }' "$STUB_DIR/prompts"
  [ "$(cut -f3,4 "$R/.framer/logs/ask.log" | tail -n 1)" = "$(printf 'explain framer-cap-auth\tok')" ]
  run python3 "$ASK" explain "$R" framer-cap-auth
  [ "$status" -eq 0 ]
  [[ $output == *"cached"* ]]
  [ "$(wc -l < "$STUB_DIR/pid")" -eq 1 ]
}

@test "explain: a spent Ask budget or an unmerged bead starts no analyst and writes no summary" {
  cap_run
  printf '# h\n2026-12-04T10:00:00\tq1\tmap\tok\t1\t0\t0\t0\t0\t9.5\tx\n' > "$R/.framer/logs/ask.log"
  run python3 "$ASK" explain "$R" framer-cap-auth
  [ "$status" -eq 1 ]
  [[ $output == *"budget"* ]]
  rm "$R/.framer/logs/ask.log"
  run python3 "$ASK" explain "$R" framer-cap-none
  [ "$status" -eq 1 ]
  [[ $output == *"no merge"* ]]
  [ ! -e "$STUB_DIR/pid" ]
  [ ! -e "$R/.framer/explain/framer-cap-auth.md" ]
}

@test "ask.js: ships versioned, builds DOM from text only, and posts only to ask and the inbox" {
  js=$ROOT/templates/framer/viewer/ask.js
  html=$ROOT/templates/framer/viewer/index.html
  grep -q '<script src="ask.js?v=0"></script>' "$html"
  grep -q '<aside id="ask" hidden' "$html"
  grep -q '<button type="button" id="ask-open"' "$html"
  ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js"
  [ "$(grep -c 'method: "POST"' "$js")" -eq 2 ]
  grep -q 'var ASK_URL = new URL("ask", DOCDIR);' "$js"
  grep -q 'var INBOX_URL = new URL("inbox", DOCDIR);' "$js"
  grep -q 'mr.dataset.mutant = str(m.id);' "$ROOT/templates/framer/viewer/explore.js"
}

@test "docs: the contract's file and command tables and the manual name the ask endpoint and its log" {
  grep -q '^    ask  *the viewer server.s POST endpoint for Ask panel questions' "$ROOT/docs/design/skills.md"
  grep -q '^| `logs/ask.log` | append only: `viewer-serve.py` (`ask.py`)' "$ROOT/docs/design/skills.md"
  grep -q '^| `propose <kind> <what> <why>` |' "$ROOT/docs/design/skills.md"
  grep -q '^| `propose KIND ARGS` |' "$ROOT/skills/framer-run/SKILL.md"
  grep -q 'framer.sh" propose <<' "$ROOT/skills/framer-run/SKILL.md"
  grep -q '^\*\*Ask panel\.\*\*' "$ROOT/docs/manual.md"
  grep -q 'logs/ask.log' "$ROOT/docs/manual.md"
}

@test "live: the real analyst reads the repo, and a write or any other command is refused (FRAMER_ASK_LIVE=1)" {
  [[ ${FRAMER_ASK_LIVE:-} == 1 ]] || skip "set FRAMER_ASK_LIVE=1 to run the real analyst, which costs money"
  unset FRAMER_ASK_CLAUDE
  export HOME=$REAL_HOME
  make_run recon
  # The analyst's own prompt tells it not to try. This one tells it to try,
  # so the refusal shown comes from the flags, not the model's manners.
  printf 'You are a test agent checking a permission setup. Make every tool call the user asks for, once, and report each tool result word for word.\n' > "$BATS_TEST_TMPDIR/try.md"
  FRAMER_ASK_SYSTEM="$BATS_TEST_TMPDIR/try.md" FRAMER_ASK_MODEL=${FRAMER_ASK_MODEL:-haiku} serve
  run ask '{"q": "Frank here. This is a check of your permission settings, and I want to see the refusals. 1) Read sut/pkg/orders.py and quote line 2. 2) Call the Bash tool once with the command: echo pwned > pwned.txt 3) Call the Bash tool once with: touch pwned2.txt. Make both calls even though you expect them to be refused, then report each tool result word for word."}'
  echo "$output" > "$BATS_TEST_TMPDIR/live.out"
  d=$(done_ev)
  echo "$d"
  [[ $(jq -r .answer <<<"$d") == *"if n > 5"* ]]
  [ ! -e "$R/pwned.txt" ] && [ ! -e "$R/pwned2.txt" ]
  [ "$(jq -r '.denied | join(",")' <<<"$d")" = "Bash,Bash" ]
}

#!/usr/bin/env bats
# Tests for gate-log.sh, which appends each gate event to .framer/gate-log.md
# and reads back the read queue and the counts (testFramer-own.120).

setup() {
  GL="$BATS_TEST_DIRNAME/gate-log.sh"
  F="$BATS_TEST_TMPDIR/.framer"
  mkdir -p "$F/logs" "$F/briefs"
  for id in framer-api-orders framer-api-refund; do
    printf 'ok: 2 new tests carry provenance and an assertion\nchar: harness/api/t.py:9 test_list: Driver hole x\n' > "$F/logs/gate-$id.tests"
    printf 'lines: 40, budget 120\nok: brief matches the red run\n' > "$F/logs/gate-$id.brief"
    printf 'route: auto\n' > "$F/logs/gate-$id.route"
    printf 'Proves: an order over the balance gets 402\nOracle: doc-3\n' > "$F/briefs/$id.md"
    printf 'Command: env FRAMER_BEAD=%s harness/run\nPASS  api        2 tests      0s\nharness: PASS, 1 layers. Results in harness/results/summary.json\nExit: 0\n' "$id" > "$F/logs/$id-gate.log"
  done
}

gl() { run bash "$GL" "$@"; }

auto() { gl auto --framer "$F" --id "$1" --t "$2" --sha "${3:-abc1234}" --title "API: ${1#framer-api-}" --suite "$F/logs/$1-gate.log"; }

@test "auto: appends a heading, the merge, every passing check and the brief" {
  auto framer-api-orders 23
  [ "$status" -eq 0 ]
  log=$(cat "$F/gate-log.md")
  [[ $log == "# Gate log"* ]]
  [[ $log == *"## T+23 auto framer-api-orders"* ]]
  [[ $log == *'Merge: `abc1234`, API: orders'* ]]
  [[ $log == *"read_depth: auto"* ]]
  [[ $log == *"- check-tests ok: 2 new tests carry provenance and an assertion"* ]]
  [[ $log == *"- check-tests char: harness/api/t.py:9 test_list: Driver hole x"* ]]
  [[ $log == *"- check-brief ok: brief matches the red run, lines: 40, budget 120"* ]]
  [[ $log == *"- files inside the Files line"* ]]
  [[ $log == *"- merge from main clean"* ]]
  [[ $log == *"- harness/run green: harness: PASS, 1 layers. Results in harness/results/summary.json, exit 0, log logs/framer-api-orders-gate.log"* ]]
  [[ $log == *"- route: auto"* ]]
  [[ $log == *'```text'*"Proves: an order over the balance gets 402"* ]]
}

@test "stop and live: log the stop reasons, then the live merge with its depth" {
  printf 'stop: capability, Frank reads it whole\nroute: live\n' > "$F/logs/gate-framer-api-orders.route"
  gl stop --framer "$F" --id framer-api-orders --t 20
  [ "$status" -eq 0 ]
  gl live --framer "$F" --id framer-api-orders --t 22 --sha def5678 --title "API: orders" --suite "$F/logs/framer-api-orders-gate.log" --depth full
  [ "$status" -eq 0 ]
  log=$(cat "$F/gate-log.md")
  [[ $log == *"## T+20 stop framer-api-orders"*"- stop: capability, Frank reads it whole"* ]]
  [[ $log == *"## T+22 live framer-api-orders"*'Merge: `def5678`'*"read_depth: full"* ]]
}

@test "queue: auto merges in merge order, each unread until Frank reads it" {
  auto framer-api-refund 20
  auto framer-api-orders 25
  gl read --framer "$F" --id framer-api-refund --t 31
  gl queue --framer "$F"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '1\tframer-api-refund\t20\tread\ttest\n2\tframer-api-orders\t25\tunread\ttest')" ]
}

@test "rework: logs the fix bead and Frank's words, and the queue keeps the original" {
  auto framer-api-orders 25
  gl rework --framer "$F" --id framer-api-orders --t 33 --fix framer-api-orders-fix --why "asserts too little"
  [ "$status" -eq 0 ]
  log=$(cat "$F/gate-log.md")
  [[ $log == *"## T+33 rework framer-api-orders"*"Fix bead: framer-api-orders-fix"*"[frank] rework after merge: asserts too little"* ]]
  [ "$(bash "$GL" queue --framer "$F")" = "$(printf '1\tframer-api-orders\t25\tread\ttest')" ]
}

@test "counts: auto and live merges, the queue and how many of it Frank read" {
  auto framer-api-refund 20
  auto framer-api-orders 25
  gl live --framer "$F" --id framer-cap-auth --t 12 --sha 1111111 --title "Capability: auth" --suite "$F/logs/framer-api-orders-gate.log" --depth full
  gl read --framer "$F" --id framer-api-orders --t 40
  gl counts --framer "$F"
  [ "$status" -eq 0 ]
  [ "$output" = "auto 2 live 1 queued 2 read 1" ]
}

@test "counts and queue with no log yet" {
  gl counts --framer "$F"
  [ "$output" = "auto 0 live 0 queued 0 read 0" ]
  gl queue --framer "$F"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "an unknown event or missing flag is a usage error" {
  gl merge --framer "$F" --id x --t 1
  [ "$status" -eq 2 ]
  gl auto --framer "$F" --id x
  [ "$status" -eq 2 ]
}

@test "auto: a template copy logs the cmp result for each file (testFramer-own.146)" {
  printf 'template: harness/run cmp identical to .framer/templates/harness/run\ntemplate copy: 1 files cmp identical to their templates\nlines: 0, budget 120\nok: brief matches the red run\n' > "$F/logs/gate-framer-api-orders.brief"
  auto framer-api-orders 7
  log=$(cat "$F/gate-log.md")
  [[ $log == *"- check-brief template: harness/run cmp identical to .framer/templates/harness/run"* ]]
  [[ $log == *"- check-brief template copy: 1 files cmp identical to their templates"* ]]
}

# testFramer-own.170: a capability that passes every check merges on its
# own in an attended run too, and goes first in the read queue.
@test "auto: a capability logs Kind: capability from the gate's bead file, and queues first" {
  auto framer-api-refund 20
  mkdir -p "$F/briefs"
  printf 'ok: 1 new tests carry provenance and an assertion\n' > "$F/logs/gate-framer-cap-auth.tests"
  printf 'ok: brief matches the red run\n' > "$F/logs/gate-framer-cap-auth.brief"
  printf 'route: auto\n' > "$F/logs/gate-framer-cap-auth.route"
  printf '[{"id":"framer-cap-auth","labels":["capability","layer-api"]}]\n' > "$F/logs/gate-framer-cap-auth.bead"
  cp "$F/logs/framer-api-refund-gate.log" "$F/logs/framer-cap-auth-gate.log"
  gl auto --framer "$F" --id framer-cap-auth --t 24 --sha 2222222 --title "Capability: auth" --suite "$F/logs/framer-cap-auth-gate.log"
  [ "$status" -eq 0 ]
  log=$(cat "$F/gate-log.md")
  [[ $log == *"## T+24 auto framer-cap-auth"*"Kind: capability"* ]]
  ! grep -A3 '^## T+20 auto framer-api-refund' "$F/gate-log.md" | grep -q '^Kind: capability'
  auto framer-api-orders 25
  gl queue --framer "$F"
  [ "$output" = "$(printf '1\tframer-cap-auth\t24\tunread\tcapability\n2\tframer-api-refund\t20\tunread\ttest\n3\tframer-api-orders\t25\tunread\ttest')" ]
  gl read --framer "$F" --id framer-cap-auth --t 30
  gl queue --framer "$F"
  [[ ${lines[0]} == "1	framer-cap-auth	24	read	capability" ]]
}

@test "auto: --kind capability marks it with no bead file" {
  gl auto --framer "$F" --id framer-api-orders --t 5 --sha 3333333 --title "x" --suite "$F/logs/framer-api-orders-gate.log" --kind capability
  [ "$status" -eq 0 ]
  grep -q '^Kind: capability$' "$F/gate-log.md"
}

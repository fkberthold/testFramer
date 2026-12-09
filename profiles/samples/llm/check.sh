#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/llm.md and print one result line
# for each, to refresh the profile's command records. No live model is
# called. The sample talks to a fake model server or to stubs. Copies for the
# recording and failure checks go in a temp directory that is removed on exit.
# Every command runs under devbox run --pure, so no host API key reaches a
# test. The network-off checks wrap a command in unshare -rn, which leaves
# only loopback. Takes about two minutes warm.
# usage: profiles/samples/llm/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
unexpected=0
export SCRATCH=$scratch

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter is skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | sed 's/\x1b\[[0-9;]*m//g' |
    grep -v -e '^Info:' -e '^[[:space:]]*$' -e '^Error: error running script' \
      -e '^Virtual environment directory' |
    grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, with the host
# environment dropped.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && devbox run --pure -e SCRATCH="$scratch" -- "cd sut && $cmd" 2>&1 </dev/null)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1 </dev/null)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# copy_sample <name>: print the path of a fresh copy with no venv or output.
copy_sample() {
  local dest=$scratch/$1
  mkdir -p "$dest"
  cp "$here/devbox.json" "$here/devbox.lock" "$dest/"
  tar -C "$here" -cf - --exclude=.venv --exclude=__pycache__ --exclude=.pytest_cache \
    --exclude=logs --exclude=results.xml --exclude=node_modules --exclude=.promptfoo \
    --exclude=.deepeval --exclude=results.json sut | tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'echo "$(python --version), $(uv --version)"'
in_sut "$here" 0 'echo "node $(node --version), npm $(npm --version)"'
# Counts only, so no key name or value reaches the output.
at_root "$here" 0 'devbox run -- "cd sut && env | grep -cE \"^[A-Z_]*(API_KEY|AUTH_TOKEN)=\" || true"'
at_root "$here" 0 'devbox run --pure -- "cd sut && env | grep -cE \"^[A-Z_]*(API_KEY|AUTH_TOKEN)=\" || true"'
# Runs only inside unshare. If unshare fails, node never starts.
cat >"$scratch/probe.mjs" <<'EOF'
try {
  const response = await fetch('https://example.com');
  console.log(`reached: ${response.status}`);
} catch (err) {
  console.log(`blocked: ${err.cause?.code ?? err.message}`);
}
EOF
in_sut "$here" 0 "unshare -rn sh -c 'ip link set lo up && node \"\$SCRATCH/probe.mjs\"'" 'reached|blocked'

echo "== the sample"
rm -rf "$here/.venv" "$here/sut/logs"
in_sut "$here" 0 'uv sync --locked' 'Installed|Audited|Checked'
in_sut "$here" 0 'uv run pytest -q' 'passed|failed'
for layer in unit component e2e recorded; do
  in_sut "$here" 0 "uv run pytest -q tests/$layer" 'passed|failed'
done
in_sut "$here" 0 'uv run pytest -q tests/e2e --durations=1' 's call'
in_sut "$here" 0 'uv run pytest -q tests/e2e/test_nondeterminism.py' 'passed|failed'
in_sut "$here" 0 'uv run pytest -q --block-network tests/recorded' 'passed|failed'
in_sut "$here" 0 'if grep -qi authorization tests/recorded/cassettes/*/*.yaml; then echo "key in the cassette"; exit 1; fi; echo "no key in the cassette"'
in_sut "$here" 0 'uv sync -q --locked --group eval && uv run --group eval inspect eval evals/triage_eval.py --model mockllm/model --display plain --log-dir logs' 'accuracy'

echo "== Node: msw and the AI SDK's mock model"
in_sut "$here" 0 'npm ci --no-audit --no-fund' 'added'
in_sut "$here" 0 'node --test node/*.test.mjs' '^ℹ (pass|fail) [1-9]'
in_sut "$here" 0 "unshare -rn sh -c 'ip link set lo up && node --test node/*.test.mjs'" '^ℹ (pass|fail) [1-9]'

echo "== promptfoo"
pf='PROMPTFOO_CONFIG_DIR=.promptfoo PROMPTFOO_DISABLE_TELEMETRY=1 PROMPTFOO_DISABLE_UPDATE=1'
in_sut "$here" 0 "$pf npx promptfoo eval --no-cache -o results.json" '[0-9]+ passed'
in_sut "$here" 0 "unshare -rn sh -c 'ip link set lo up && $pf npx promptfoo eval --no-cache'" '[0-9]+ passed'
# The wrapper with the CLI pointed past the fake. Its guard must fail both cases.
sed -e "s#fake\.url#'http://model.invalid'#" \
  -e "s#Path(__file__).resolve().parents\[1\] / \"tests\"#Path('$here/sut/tests')#" \
  "$here/sut/evals/promptfoo_exec.py" >"$scratch/miss_exec.py"
sed "s#uv run --no-sync python evals/promptfoo_exec.py#uv run --project $here/sut --no-sync python $scratch/miss_exec.py#" \
  "$here/sut/promptfooconfig.yaml" >"$scratch/miss.yaml"
in_sut "$here" 100 "unshare -rn sh -c 'ip link set lo up && $pf npx promptfoo eval --no-cache -c \"\$SCRATCH/miss.yaml\"'" '[0-9]+ errors'
# A model-graded assertion, with no key and no network. The exec: path is
# absolute because promptfoo runs it from the config file's directory.
cat >"$scratch/rubric.yaml" <<EOF
prompts:
  - '{{message}}'
providers:
  - id: 'exec: uv run --project $here/sut --no-sync python $here/sut/evals/promptfoo_exec.py'
tests:
  - vars:
      message: I was charged twice!
    assert:
      - type: llm-rubric
        value: labels the message as billing
EOF
in_sut "$here" 100 "unshare -rn sh -c 'ip link set lo up && $pf npx promptfoo eval --no-cache -c \"\$SCRATCH/rubric.yaml\"'" 'API key'

echo "== DeepEval"
de='DEEPEVAL_TELEMETRY_OPT_OUT=1'
in_sut "$here" 0 "$de uv run --group deepeval deepeval test run evals/test_deepeval.py" 'Pass Rate'
in_sut "$here" 0 "unshare -rn sh -c 'ip link set lo up && $de uv run --offline --group deepeval deepeval test run evals/test_deepeval.py'" 'Pass Rate'
cat >"$scratch/test_json_metric.py" <<'EOF'
from typing import Literal

from deepeval.metrics import JsonCorrectnessMetric
from pydantic import BaseModel


class Labels(BaseModel):
    category: Literal["billing", "bug", "account", "other"]


def test_build_the_metric():
    JsonCorrectnessMetric(expected_schema=Labels, include_reason=False)
EOF
in_sut "$here" 1 "$de uv run --group deepeval pytest -q -p no:cacheprovider --rootdir=\"\$SCRATCH\" \"\$SCRATCH/test_json_metric.py\"" 'API key'

echo "== framework fake models"
in_sut "$here" 0 'uv run --group fakes pytest -q tests/fakes' 'passed|failed'
in_sut "$here" 0 "unshare -rn sh -c 'ip link set lo up && uv run --offline --group fakes pytest -q tests/fakes'" 'passed|failed'

echo "== recording a cassette: a copy"
r=$(copy_sample record)
rm -rf "$r/sut/tests/recorded/cassettes"
in_sut "$r" 1 'uv sync -q --locked && uv run pytest -q --block-network tests/recorded' 'CannotOverwrite'
in_sut "$r" 0 'RECORD_WITH_FAKE=1 uv run pytest -q tests/recorded --record-mode=rewrite' 'passed|failed'
in_sut "$r" 0 'uv run pytest -q --block-network tests/recorded' 'passed|failed'

echo "== HTTP mocks built for httpx miss the SDK"
cat >"$scratch/respx_try.py" <<'EOF'
import anthropic
import httpx
import respx

with respx.mock(assert_all_called=False) as router:
    route = router.post("http://127.0.0.1:9/v1/messages").mock(return_value=httpx.Response(200, json={}))
    client = anthropic.Anthropic(api_key="test-key", max_retries=0, base_url="http://127.0.0.1:9")
    try:
        client.messages.create(model="m", max_tokens=5, messages=[{"role": "user", "content": "x"}])
    except anthropic.APIConnectionError as err:
        print(f"not intercepted: {type(err).__name__}, route called: {route.called}")
EOF
in_sut "$here" 0 'uv run --with respx python "$SCRATCH/respx_try.py"' 'intercepted'

echo "== an unmatched request fails under pytest-httpx2"
cat >"$scratch/test_unmatched.py" <<'EOF'
from triage.core import triage


def test_no_route(httpx2_mock, monkeypatch):
    monkeypatch.setenv("ANTHROPIC_API_KEY", "test-key")
    triage("I can't log in.")
EOF
in_sut "$here" 1 'uv run pytest -q -p no:cacheprovider --rootdir="$SCRATCH" "$SCRATCH/test_unmatched.py"' 'not mocked'

echo "== msw misses a request to a port fetch blocks"
cat >"$scratch/bad_port.mjs" <<'EOF'
import { createRequire } from 'node:module';

const require = createRequire(`${process.cwd()}/package.json`);
const { setupServer } = await import(require.resolve('msw/node'));
const { http, HttpResponse } = await import(require.resolve('msw/http'));

const server = setupServer(http.post('http://127.0.0.1:9/v1/messages', () => HttpResponse.json({})));
server.listen({ onUnhandledFrame: 'error' });
try {
  await fetch('http://127.0.0.1:9/v1/messages', { method: 'POST', body: '{}' });
  console.log('intercepted');
} catch (err) {
  console.log(`not intercepted: ${err.cause.message}`);
}
server.close();
EOF
in_sut "$here" 0 'node "$SCRATCH/bad_port.mjs"' 'intercepted'

echo "== pre-warm: install from the caches with the network off"
w=$(copy_sample offline)
in_sut "$w" 0 'uv sync -q --locked --offline --all-groups && uv run --offline pytest -q' 'passed|failed'
in_sut "$w" 0 'npm ci --offline --no-audit --no-fund && node --test node/*.test.mjs' '^ℹ (pass|fail) [1-9]'

echo "== $unexpected unexpected"
((unexpected == 0))

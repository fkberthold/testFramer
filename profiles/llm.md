---
profile: llm
kind: cross-language
origin: preset
checked: 2026-11-26
devbox: [python@3.13, uv@latest, nodejs@24]
---
# LLM-backed systems profile

Covers testing software that calls a hosted model over HTTP. That means
stubbing the model at the HTTP layer, replaying recorded replies, running
evals, and writing tests that hold up when replies vary. Test runners,
coverage, property and mutation tools come from the language profiles,
`python.md` and `js.md`. Running a model locally is out of scope.

Every record below ran on 2026-11-26 in `profiles/samples/llm/` on a NixOS
host with devbox 0.17.2. The sample is a Python CLI that asks a model to
label a support message, using the `anthropic` SDK. A Node twin in
`sut/node/` uses `@anthropic-ai/sdk`. No record called a live model.
`check.sh` beside the sample re-runs all of them under `devbox run --pure`.

## Detection

| Signal | Means |
|---|---|
| `anthropic`, `openai`, `litellm`, `langchain*`, `llama-index*`, `pydantic-ai` in Python dependencies | LLM-backed Python SUT. See `python.md` too. |
| `@anthropic-ai/sdk`, `openai`, `ai`, `@ai-sdk/*`, `langchain` in `package.json` | LLM-backed Node SUT. See `js.md` too. |
| `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `*_BASE_URL` in `.env.example`, compose files or docs | the provider, and the variable that redirects it |
| `ollama`, `:11434`, `vllm` in code or compose files | a local model server. See Pitfalls on the VM. |
| `cassettes/`, `@pytest.mark.vcr`, `vcr_config` | existing: pytest-recording or vcrpy (Component) |
| `respx`, `pytest_httpx`, `httpx2_mock` in tests | existing: an HTTP stub (Component). Check it reaches the SDK's client, see Pitfalls. |
| `msw`, `nock` in `package.json` | existing: a Node HTTP stub (Component) |
| `TestModel`, `FunctionModel`, `GenericFakeChatModel`, `FakeListChatModel`, `mock_response=`, `MockLanguageModelV` | existing: framework fake models (Component) |
| `promptfooconfig.yaml`, `promptfoo` in dependencies | existing: promptfoo (E2E) |
| `inspect_ai` in dependencies, `@task` functions | existing: Inspect AI (E2E) |
| `deepeval` in dependencies, `deepeval test run` in scripts | existing: DeepEval (E2E) |
| `evals/`, `eval` scripts in `package.json` or `Makefile` | commands: the SUT's evals. Read them first, since they may call a live model. |

## Environment

The language profile supplies the runtime and build tool. This profile adds
Node when an eval tool needs it, such as promptfoo on a Python SUT.

| Package | Add when | Version checked |
|---|---|---|
| `python@<major.minor>`, `uv@latest` | Python SUT, as `python.md` says | 3.13.15, uv 0.12.22 |
| `nodejs@<major>` | Node SUT as `js.md` says, or promptfoo on any SUT | 24.12.0, npm 11.6.2 |

Each official SDK reads a base URL from the environment. Pointing it at a
fake server redirects the SUT without a code change. Only the first row's base
URL and retries ran here. The Node SDK ran with `baseURL` and `maxRetries`
passed to its constructor. The rest come from each SDK's docs or source.

| SDK | Base URL variable | Retries | Timeout | HTTP client |
|---|---|---|---|---|
| `anthropic` 2.14.0 (Python) | `ANTHROPIC_BASE_URL` | 2 | 10 min | httpx2 |
| `openai` 3.60.0 (Python) | `OPENAI_BASE_URL` | 2 | 600 s, connect 5 s | httpx2 |
| `@anthropic-ai/sdk` 1.14.0 (Node) | `ANTHROPIC_BASE_URL`, in source only | 2 | 10 min | global `fetch` |
| `openai` 7.65.0 (Node) | `OPENAI_BASE_URL`, in source only | 2 | 10 min | global `fetch` |

### devbox

- `devbox run -- 'cd sut && pwd'`
  - does: shows the wrapper lands in the SUT
  - result: exit 0, `.../profiles/samples/llm/sut`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `echo "node $(node --version), npm $(npm --version)"`
  - does: shows which Node and npm run
  - result: exit 0, `node v24.12.0, npm 11.6.2`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `env | grep -cE "^[A-Z_]*(API_KEY|AUTH_TOKEN)=" || true`
  - does: counts API keys visible to tests under plain `devbox run`, without printing them
  - result: exit 0, `2`. Both came from the host.
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run --pure -- 'cd sut && env | grep -cE "^[A-Z_]*(API_KEY|AUTH_TOKEN)=" || true'`
  - does: the same with the host environment dropped, run at the working repo root
  - result: exit 0, `0`
  - checked: 2026-11-26, sample, devbox 0.17.2

`unshare -rn sh -c 'ip link set lo up && <command>'` runs a command in its
own network namespace with only loopback up. A stub that misses then fails
instead of reaching a provider, and a fake server on 127.0.0.1 still works.
It needs unprivileged user namespaces, which the host allowed. Whether the VM
allows them is [claude] unverified. Each stub tool below has a record run
this way. check.sh writes the probe file.

- `unshare -rn sh -c 'ip link set lo up && node "$SCRATCH/probe.mjs"'`
  - does: tries a fetch to example.com with only loopback up
  - result: exit 0, `blocked: ENETUNREACH`
  - checked: 2026-11-26, sample, util-linux 2.42.3

### uv

The sample follows `python.md`. Its eval tools and framework fakes sit in
the `eval`, `deepeval` and `fakes` dependency groups, so plain test runs
don't install them.

- `uv sync --locked`
  - does: installs the SUT and its dev group
  - result: exit 0, `Installed 31 packages in 26ms`, 2.6 s including venv creation
  - checked: 2026-11-26, sample, uv 0.12.22
- `uv sync -q --locked --group eval`
  - does: adds the eval group, here Inspect AI
  - result: exit 0, no output
  - checked: 2026-11-26, sample, uv 0.12.22
- `uv run pytest -q`
  - does: runs every test, with no live model
  - result: exit 0, `20 passed, 2 skipped in 8.07s`. The 2 skips are `tests/fakes` without the `fakes` group.
  - checked: 2026-11-26, sample, pytest 9.2.0
- `uv add --no-sync --group deepeval "deepeval>=4.3.6"`
  - does: adds an eval tool in its own group, so plain runs don't install it
  - result: exit 0, `Resolved 139 packages in 400ms`. It moved click and rich down, see Pitfalls.
  - checked: 2026-11-26, sample, uv 0.12.22

### npm

The sample keeps its Node tools in `sut/package.json` beside the Python
project. promptfoo has 74 direct dependencies, against 12 for msw. Node's
own test runner runs the Node tests, so no test framework is installed. Pass
it files or a glob. `node --test node/` exited 1 with `Cannot find module`,
since Node 24 read the directory as a file.

- `npm ci --no-audit --no-fund`
  - does: installs exactly what `package-lock.json` says
  - result: exit 0, `added 567 packages in 7s` from a warm cache. 786 MB in `node_modules`. The first `npm install` took 36 s.
  - checked: 2026-11-26, sample, npm 11.6.2
- `npm install --no-audit --no-fund --save-dev --save-exact ai@7.0.183`
  - does: adds a test tool to `package.json` and the lock
  - result: exit 0, `added 10 packages, removed 11 packages, and changed 4 packages in 2s`
  - checked: 2026-11-26, sample, npm 11.6.2
- `node --test node/*.test.mjs`
  - does: runs the Node tests
  - result: exit 0, `ℹ pass 4`, 0.4 s wall
  - checked: 2026-11-26, sample, node 24.12.0

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | fake model server | the SUT runs as its own process and reads a base URL from the environment | 2 CLI tests, 6.3 s, most of it retries and SDK import. Standard library only. |
| E2E | invariant assertions | replies vary, from a fake that varies them or from a live model | 4 tests, 50 calls, 3.8 s wall |
| E2E | Inspect AI | scoring the SUT's answers over a dataset. It means something only against a live model. | 2 samples, 14.6 s wall, mostly import. Writes `logs/`. |
| E2E | promptfoo | the SUT already has `promptfooconfig.yaml`, or a CLI the `exec:` provider can call | 2 cases, 2.7 s wall. Needs Node. 567 npm packages, 786 MB. Writes a database to `PROMPTFOO_CONFIG_DIR`. |
| E2E | DeepEval | the SUT already uses it | 1 test, 5.9 s wall. 41 more packages in the lock. 5 load as pytest plugins. Writes `.deepeval/`. |
| API | fake model server | the SUT is an HTTP service that calls a model. Stand both up and drive the SUT. | as the E2E row |
| API | `api.md` | the SUT publishes an OpenAPI or GraphQL schema | see that profile |
| Component | httpx2.MockTransport | Python SDK on httpx2, and the test can pass the client in | 5 tests, 1.9 s with the next row. No new packages. |
| Component | pytest-httpx2 | Python SDK on httpx2, and the SUT builds its own client | 1 test. 9 packages, respx and httpx among them. |
| Component | pytest-recording | replaying replies recorded once, with the network blocked | 1 test, 1.7 s. One 1.8 KB cassette. |
| Component | msw | Node SDK on global `fetch` | 3 tests, 0.4 s wall with the AI SDK test. 12 direct dependencies. |
| Component | framework fake models | the SUT uses pydantic-ai, LangChain, LiteLLM or the AI SDK | 5 Python tests in 1.4 s, 1 Node test. 13 Python packages, 10 npm packages. No HTTP. |
| Unit | `python.md` | the code around the model, such as prompt building and reply parsing. No stub needed. | 7 tests, 1.8 s |
| Unit | `js.md` | the same for a Node SUT | see that profile |
| Coverage | `python.md` | Python SUT. The E2E subprocess needs coverage's `patch` setting. | see that profile |
| Coverage | `js.md` | Node SUT. c8 covers the E2E subprocess. | see that profile |
| Property | `python.md` | the reply parser, with generated replies | see that profile |
| Mutation | `python.md` | the reply parser and the code around the call | see that profile |
| Chaos | httpx2.MockTransport | 429, 500 and 529 from the provider, in process | 3 tests in the component suite |
| Chaos | msw | provider errors for a Node SDK, in process | 1 test, a 529 |
| Chaos | fake model server | an outage seen by the SUT as a process, retries included | 1 test, 3.8 s, 3 requests for one call |
| Chaos | `chaos.md` | network faults between the SUT and the provider | see that profile |

## Tools

### fake model server

- jobs: E2E, API, Chaos
- package: none, `tests/fake_model.py` in the sample uses the standard library
- version: Python 3.13.15
- docs: https://platform.claude.com/docs/en/api/messages

It answers `POST /v1/messages` in the API's response shape, picking each
reply from a list with a seeded random generator. Port 0 picks a free port.
Set `status` to make every call fail. The SUT runs with
`ANTHROPIC_BASE_URL` pointing at it and a fake key, so a missed redirect
fails on auth instead of spending money. Its replies carry `id`, `type`,
`role`, `model`, `content`, `stop_reason`, `stop_sequence` and `usage`, and
the SDK accepted them. A streaming SUT needs the server-sent events from the
streaming docs, [claude] unverified.

- `uv run pytest -q tests/e2e`
  - does: runs the CLI as a subprocess against the fake, and the invariant tests
  - result: exit 0, `6 passed in 11.01s`
  - checked: 2026-11-26, sample, anthropic 2.14.0
- `uv run pytest -q tests/e2e --durations=1`
  - does: shows the slowest test
  - result: exit 0, `3.83s call tests/e2e/test_cli_fake_server.py::test_cli_reports_a_model_outage`
  - checked: 2026-11-26, sample, anthropic 2.14.0

### invariant assertions

- jobs: E2E, Property
- package: none, a way of writing assertions
- version: not applicable
- docs: https://platform.claude.com/docs/en/api/migration-2026-10-21

Parse leniently and check strictly. The sample's parser accepts bare JSON,
JSON in a code fence, JSON after a sentence and any letter case. It rejects
any label outside the allowed set. Its tests feed four valid phrasings
through the fake and assert the same labels every time. Another fake mixes in
a second answer, and the test asserts only that labels stay in the allowed
set.

Against a live model, I suspect the same tests work if each case runs n times
and must pass k. Nothing here ran against one. Setting `temperature` to 0
isn't an option on current Claude API versions, which reject it. Model-graded
checks, such as promptfoo's `llm-rubric`, need a live grader model and add
their own variance.

- `uv run pytest -q tests/unit`
  - does: checks the parser on every phrasing and on unusable replies
  - result: exit 0, `7 passed in 1.81s`
  - checked: 2026-11-26, sample, pytest 9.2.0
- `uv run pytest -q tests/e2e/test_nondeterminism.py`
  - does: makes 50 calls through fakes that vary their replies
  - result: exit 0, `4 passed in 3.75s`
  - checked: 2026-11-26, sample, anthropic 2.14.0

### httpx2.MockTransport

- jobs: Component, Chaos
- package: `httpx2`, already a dependency of the SDK
- version: 2.16.2
- docs: https://github.com/pydantic/httpx2/blob/main/docs/advanced/transports.md

Pass `http_client=anthropic.DefaultHttpxClient(transport=httpx2.MockTransport(handler))`
and the handler answers every request. No socket opens. Set `max_retries=0`
so an error status fails at once.

- `uv run pytest -q tests/component`
  - does: runs the transport stub tests and the route stub test
  - result: exit 0, `6 passed in 1.90s`
  - checked: 2026-11-26, sample, anthropic 2.14.0, httpx2 2.16.2

### pytest-httpx2

- jobs: Component
- package: `pytest-httpx2`
- version: 1.0.0, with respx 0.23.1
- docs: https://github.com/lundberg/pytest-httpx2

The `httpx2_mock` fixture is a respx router patched into httpx2, so it stubs
a client the SUT builds itself. A request that matches no route fails the
test. The plugin loads on its own once installed.

- `uv run pytest -q tests/component`
  - does: includes `test_route_stub.py`, which uses the SUT's own client
  - result: exit 0, `6 passed in 1.90s`
  - checked: 2026-11-26, sample, pytest-httpx2 1.0.0

### pytest-recording

- jobs: Component
- package: `pytest-recording`, with `vcrpy`
- version: 0.15.0, vcrpy 9.4.2
- docs: https://github.com/kiwicom/pytest-recording

Mark a test `@pytest.mark.vcr`. Cassettes go to `cassettes/<module>/` beside
the test. The default record mode is `none`, so a missing cassette fails.
Filter the key header in a `vcr_config` fixture. The SDK sends it as
`authorization`.

```python
@pytest.fixture
def vcr_config():
    return {"filter_headers": ["x-api-key", "authorization"]}
```

- `uv run pytest -q --block-network tests/recorded`
  - does: replays the cassette with sockets blocked
  - result: exit 0, `1 passed in 2.13s`
  - checked: 2026-11-26, sample, pytest-recording 0.15.0
- `RECORD_WITH_FAKE=1 uv run pytest -q tests/recorded --record-mode=rewrite`
  - does: records a fresh cassette, here from the fake on port 8765
  - result: exit 0, `1 passed`
  - checked: 2026-11-26, sample copy, vcrpy 9.4.2
- `if grep -qi authorization tests/recorded/cassettes/*/*.yaml; then echo "key in the cassette"; exit 1; fi; echo "no key in the cassette"`
  - does: checks the key header was filtered before committing a cassette
  - result: exit 0, `no key in the cassette`
  - checked: 2026-11-26, sample, vcrpy 9.4.2

### Inspect AI

- jobs: E2E
- package: `inspect-ai`
- version: 0.3.292
- docs: https://inspect.aisi.org.uk/reference/inspect_eval.html

Inspect scores a model by default. The sample's task scores the whole SUT
instead. Its solver calls `triage()` and its scorer matches the category.
Inspect still needs a model name, and the built-in `mockllm/model` makes no
call. Logs go to `./logs` as `.eval` files unless `--log-dir` says otherwise.

- `uv run --group eval inspect eval evals/triage_eval.py --model mockllm/model --display plain --log-dir logs`
  - does: runs the eval, with the SUT talking to the fake
  - result: exit 0, `accuracy 0.500`, one sample of two right by design, 14.6 s wall
  - checked: 2026-11-26, sample, Inspect AI 0.3.292

### promptfoo

- jobs: E2E
- package: `promptfoo`
- version: 0.126.0
- docs: https://github.com/promptfoo/promptfoo/blob/main/site/docs/usage/command-line.md

`promptfoo eval` reads `promptfooconfig.yaml` in the current directory. The
`exec:` provider runs a command once per case and passes three arguments:
the rendered prompt, the provider options as JSON and the case context as
JSON. It runs the command from the config file's directory, so a config kept
elsewhere failed with `can't open file`. The sample's CLI takes one argument,
so `evals/promptfoo_exec.py` wraps it. The wrapper starts the fake model
server, runs the CLI against it and exits 1 if the fake saw no request.

```yaml
providers:
  - id: 'exec: uv run --no-sync python evals/promptfoo_exec.py'
```

`is-json` with a schema, `javascript`, `contains` and `regex` need no
model. `llm-rubric` does, see Pitfalls. `PROMPTFOO_CONFIG_DIR` moves its
database and logs out of `~/.promptfoo`. Set `PROMPTFOO_DISABLE_TELEMETRY=1`
and `PROMPTFOO_DISABLE_UPDATE=1` too. A failed or errored case exits 100.

- `PROMPTFOO_CONFIG_DIR=.promptfoo PROMPTFOO_DISABLE_TELEMETRY=1 PROMPTFOO_DISABLE_UPDATE=1 npx promptfoo eval --no-cache -o results.json`
  - does: runs 2 cases through the CLI and the fake, with deterministic assertions
  - result: exit 0, `✓ 2 passed (100%)`, 2.7 s wall
  - checked: 2026-11-26, sample, promptfoo 0.126.0
- `unshare -rn sh -c 'ip link set lo up && PROMPTFOO_CONFIG_DIR=.promptfoo PROMPTFOO_DISABLE_TELEMETRY=1 PROMPTFOO_DISABLE_UPDATE=1 npx promptfoo eval --no-cache'`
  - does: the same with only loopback up, so neither promptfoo nor the CLI reached the network
  - result: exit 0, `✓ 2 passed (100%)`
  - checked: 2026-11-26, sample, promptfoo 0.126.0
- `unshare -rn sh -c 'ip link set lo up && PROMPTFOO_CONFIG_DIR=.promptfoo PROMPTFOO_DISABLE_TELEMETRY=1 PROMPTFOO_DISABLE_UPDATE=1 npx promptfoo eval --no-cache -c "$SCRATCH/miss.yaml"'`
  - does: runs a copy of the wrapper that points the CLI at `http://model.invalid`, to show its guard fails a miss
  - result: exit 100, `✗ 2 errors (100%)`, each with `the CLI sent no request to the fake model`
  - checked: 2026-11-26, sample copy, promptfoo 0.126.0

### DeepEval

- jobs: E2E
- package: `deepeval`
- version: 4.3.6
- docs: https://github.com/confident-ai/deepeval/blob/main/docs/content/docs/metrics-introduction.mdx

`deepeval test run <file>` runs a pytest file and prints a results table.
ExactMatchMetric and PatternMatchMetric compare text and need no model.
PatternMatchMetric needs a full match. JsonCorrectnessMetric needs a key,
see Pitfalls. Almost every other metric uses a model as judge. The sample's
test runs `triage()` against the fake and checks the labels with both
text metrics. It writes `.deepeval/` in the current directory. With
`DEEPEVAL_TELEMETRY_OPT_OUT=1` set, `~/.deepeval` stayed untouched.

- `DEEPEVAL_TELEMETRY_OPT_OUT=1 uv run --group deepeval deepeval test run evals/test_deepeval.py`
  - does: runs the SUT against the fake and scores the reply with text metrics
  - result: exit 0, `Pass Rate: 100.0% | Passed: 1 | Failed: 0`, 5.9 s wall
  - checked: 2026-11-26, sample, DeepEval 4.3.6
- `unshare -rn sh -c 'ip link set lo up && DEEPEVAL_TELEMETRY_OPT_OUT=1 uv run --offline --group deepeval deepeval test run evals/test_deepeval.py'`
  - does: the same with only loopback up
  - result: exit 0, `Pass Rate: 100.0% | Passed: 1 | Failed: 0`
  - checked: 2026-11-26, sample, DeepEval 4.3.6

### msw

- jobs: Component, Chaos
- package: `msw`
- version: 3.0.8, with `@anthropic-ai/sdk` 1.14.0
- docs: https://mswjs.io/docs/integrations/node

msw 3 intercepted the Node SDK's `fetch`. Import `setupServer` from
`msw/node`, and `http` and `HttpResponse` from `msw/http`. Listen with
`onUnhandledFrame: 'error'`, the msw 3 name for `onUnhandledRequest`. A
request with no handler then fails, and the SDK raises `APIConnectionError`
with msw's message at the bottom of the cause chain. The tests point the
client at `http://model.invalid`, so a miss can't reach a provider. See
Pitfalls on ports. With `server.listen` taken out, all 3 tests failed, so
they catch a miss.

- `node --test node/*.test.mjs`
  - does: runs the msw tests in `node/triage.test.mjs` and the AI SDK test
  - result: exit 0, `ℹ pass 4`, 0.4 s wall
  - checked: 2026-11-26, sample, msw 3.0.8
- `unshare -rn sh -c 'ip link set lo up && node --test node/*.test.mjs'`
  - does: the same with only loopback up
  - result: exit 0, `ℹ pass 4`
  - checked: 2026-11-26, sample, msw 3.0.8

### framework fake models

- jobs: Component
- package: ships with each framework. The sample ran `pydantic-ai-slim`, `langchain-core` and `ai`.
- version: pydantic-ai-slim 2.75.0, langchain-core 1.8.5, ai 7.0.183. LiteLLM [claude] unverified.
- docs: https://github.com/pydantic/pydantic-ai/blob/main/docs/testing.md, https://docs.langchain.com/oss/python/langchain/test/unit-testing, https://docs.litellm.ai/docs/completion/mock_requests, https://ai-sdk.dev/docs/ai-sdk-core/testing

These stub above HTTP, so the SDK's retry and parsing code never runs. The
tests in `tests/fakes/` and `node/ai_sdk.test.mjs` stand in for an SUT built
on each framework and pass the reply to the SUT's parser. The Python ones
skip when the `fakes` group isn't installed.

pydantic-ai's `TestModel` fills the agent's output schema, and
`custom_output_args` sets the values. `FunctionModel` takes a function that
returns a `ModelResponse`. Swap either in with `agent.override(model=...)`.
Set `models.ALLOW_MODEL_REQUESTS = False`, so a missed override raises
`RuntimeError` before any request. LangChain's `GenericFakeChatModel` returns
one message from an iterator per call, and `FakeListChatModel` cycles a list
of strings. Both import from `langchain_core.language_models`. The AI SDK's
`MockLanguageModelV4` from `ai/test` returns a `doGenerate` result and
records each call in `doGenerateCalls`. LiteLLM's `mock_response=` on
`completion()` didn't run here.

- `uv run --group fakes pytest -q tests/fakes`
  - does: runs the pydantic-ai and LangChain fakes
  - result: exit 0, `5 passed in 1.38s`
  - checked: 2026-11-26, sample, pydantic-ai-slim 2.75.0, langchain-core 1.8.5
- `unshare -rn sh -c 'ip link set lo up && uv run --offline --group fakes pytest -q tests/fakes'`
  - does: the same with only loopback up
  - result: exit 0, `5 passed in 0.74s`
  - checked: 2026-11-26, sample, pydantic-ai-slim 2.75.0, langchain-core 1.8.5
- `node --test node/*.test.mjs`
  - does: includes `node/ai_sdk.test.mjs`, the AI SDK's mock model
  - result: exit 0, `ℹ pass 4`
  - checked: 2026-11-26, sample, ai 7.0.183

## Pitfalls

**HTTP stubs built for httpx miss current SDKs.** `anthropic` 2.x and
`openai` 3.x send requests through httpx2, a fork of httpx. Under
`respx.mock`, the SDK's request went past the stub, and the route showed
`called: False`. With the default base URL, that request reached the live
API and came back 401 for the fake key. pytest-httpx also pins httpx 0.28.
Use pytest-httpx2, httpx2's `MockTransport`, or a fake server. Checked
2026-11-26.

**A stub test can still make a live call.** A missed route, or a SUT that
ignores the base URL, sends the request to the provider. On the host, devbox
passed 2 API keys from the host environment into the tests. Run tests with
`--block-network`, a fake key and `devbox run --pure`. Under `--pure` the
count was 0. To prove a tool stays local, wrap its command in
`unshare -rn sh -c 'ip link set lo up && ...'`. A fetch to example.com then
failed with `ENETUNREACH`, and every stub and eval record here still passed.
Checked 2026-11-26 on the host. The VM has no host keys, [claude] unverified.

**A stub's "not mocked" error reaches the SUT as a connection error.** With
no matching route, pytest-httpx2 raised `RESPX: <Request('POST', ...)> not
mocked!`. The SDK wrapped it as `APIConnectionError`, and the SUT turned that
into its own `TriageError`. msw did the same in Node, where the SDK raised
`APIConnectionError`. A SUT that retries or falls back on connection errors
would hide the missing route. Assert the route was called. Checked
2026-11-26.

**msw misses a request to a port that `fetch` blocks.** msw 3 in Node
intercepts at the socket, after `fetch` checks the URL. With the base URL
`http://127.0.0.1:9`, the request failed with `bad port` and never reached
the handler, because Node's `fetch` refuses port 9. Point the client at a
host under `.invalid`, such as `http://model.invalid`. msw caught that before
any DNS lookup, and without msw it fails to resolve. Checked 2026-11-26.

**Eval tools reach for a live judge with whatever key they find.** promptfoo's
`llm-rubric` failed with `API key is not set. Set the OPENAI_API_KEY
environment variable` under `--pure` with the network off. Its docs say it
picks a grader from the provider keys in the environment, so under plain
`devbox run` a host key would grade with a live model. DeepEval's
`JsonCorrectnessMetric` builds a judge when it's created. It failed with
`OpenAI API key is not configured`, though its docs say it uses no model.
Use deterministic assertions, run under `--pure`, and give the SUT a fake
key. Checked 2026-11-26.

**pydantic-ai wants a key before a fake replaces the model.**
`Agent("anthropic:claude-opus-5-5")` built its provider on creation. It
raised `UserError: Set the ANTHROPIC_API_KEY environment variable` before
`agent.override` could swap in `TestModel`. Set a fake key in the test. Set
`models.ALLOW_MODEL_REQUESTS = False` too, and a run with no override raised
`RuntimeError` instead of calling the provider. Checked 2026-11-26.

**DeepEval changes every pytest run in its venv.** Its group adds its own
pytest plugin plus pytest-asyncio, pytest-xdist, pytest-repeat and
pytest-rerunfailures, and pytest loads all 5 in every session. The fakes run
printed `Running teardown with pytest sessionfinish...` and a pytest-asyncio
deprecation warning. Its pins also moved click from 8.5.1 to 8.3.3 and rich
from 15.0.0 to 14.3.4 for every group, since uv resolves all groups together.
Inspect AI still ran. Keep DeepEval in its own group. Checked 2026-11-26.

**The SDK retries, which slows failure tests.** With the fake returning 500,
one SUT call made 3 requests and took 3.8 s, the slowest test in the sample.
Both SDKs retry twice by default, and a timeout is retried too. Pass
`max_retries=0` where the test builds the client. A CLI run as a subprocess
keeps the default. Checked 2026-11-26.

**The SDK sends the key as `Authorization: Bearer`.** `anthropic` 2.14.0
sent no `x-api-key` header. A fake server or cassette filter that looks for
`x-api-key` alone misses the key. Filter both. Checked 2026-11-26.

**`temperature` can't make a current Claude model repeat itself.** API
version `2026-10-21`, which `anthropic` 2.14.0 sends, returns 400 for any
request that sets `temperature`, `top_p` or `top_k`. The migration guide says
no other setting replaces it. Tests must tolerate variation. The 400 comes
from the guide, [claude] unverified.

**A missing cassette fails the test, it doesn't record.** With no cassette,
the replay run exited 1 with `CannotOverwriteExistingCassetteException: Can't
play back this request: the cassette doesn't exist, and record_mode 'none'
doesn't record new ones`. Record with `--record-mode=rewrite` or `once`. Under
`--block-network`, pytest-recording allows the network only while a `vcr`
test records. Checked 2026-11-26.

**Devbox joins a multi-line command into one line.** A Python program passed
to `python -c` inside `devbox run -- '...'` failed with `IndentationError`,
because its newlines came through as spaces. Put the program in a file.
Checked 2026-11-26.

**A local model server on the host isn't reachable from the VM.** The VM's
network blocks host loopback services, and the sandbox spike measured that on
port 11434. A SUT that expects a local model there needs one inside the VM.
A local model still varies, so the stub tools here suit tests better. Checked
2026-11-25 by the sandbox spike in `docs/decisions/sandbox.md`.

**Eval output dirties the tree.** Inspect writes `.eval` files to `logs/`
in `sut/`. promptfoo wrote `.promptfoo/` and `results.json`, and DeepEval
wrote `.deepeval/`. A cassette recorded by mistake lands beside its test. Add
these to the working repo's `.gitignore`, with `node_modules/`, and review
new cassettes before commit. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store, the uv cache and the
npm cache, including Inspect AI, DeepEval, respx and promptfoo. Then it
installs once from each cache with `--offline`.

- `profiles/samples/llm/check.sh`
  - does: re-runs every record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, 2 min 2 s with the Node, promptfoo and DeepEval checks. An earlier run took 2 min 0 s.
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 76 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `uv sync -q --locked --offline --all-groups && uv run --offline pytest -q`
  - does: installs every group from the uv cache alone, in a fresh copy
  - result: exit 0, `25 passed in 7.15s`
  - checked: 2026-11-26, sample copy, uv 0.12.22
- `npm ci --offline --no-audit --no-fund && node --test node/*.test.mjs`
  - does: installs from the npm cache alone, in a fresh copy
  - result: exit 0, `ℹ pass 4`, 5.8 s wall
  - checked: 2026-11-26, sample copy, npm 11.6.2

## Sources

- Anthropic Messages API: https://platform.claude.com/docs/en/api/messages (read 2026-11-26)
- Anthropic streaming events: https://platform.claude.com/docs/en/build-with-claude/streaming (read 2026-11-26)
- Anthropic API version 2026-10-21 migration: https://platform.claude.com/docs/en/api/migration-2026-10-21 (read 2026-11-26)
- Anthropic Python SDK: https://platform.claude.com/docs/en/cli-sdks-libraries/sdks/python (read 2026-11-26)
- Anthropic Python SDK migration guide: https://github.com/anthropics/anthropic-sdk-python/blob/main/MIGRATION.md (read 2026-11-26)
- Anthropic TypeScript SDK: https://platform.claude.com/docs/en/cli-sdks-libraries/sdks/typescript (read 2026-11-26)
- Anthropic TypeScript SDK client source: https://github.com/anthropics/anthropic-sdk-typescript/blob/main/src/client.ts (read 2026-11-26)
- OpenAI Python SDK: https://github.com/openai/openai-python/blob/main/README.md (read 2026-11-26)
- OpenAI Python SDK constants: https://github.com/openai/openai-python/blob/main/src/openai/_constants.py (read 2026-11-26)
- OpenAI Node SDK client source: https://github.com/openai/openai-node/blob/master/src/client.ts (read 2026-11-26)
- httpx2 transports: https://github.com/pydantic/httpx2/blob/main/docs/advanced/transports.md (read 2026-11-26)
- httpx2 migration: https://github.com/pydantic/httpx2/blob/main/docs/migration.md (read 2026-11-26)
- respx changelog: https://github.com/lundberg/respx/blob/master/CHANGELOG.md (read 2026-11-26)
- pytest-httpx2: https://github.com/lundberg/pytest-httpx2 (read 2026-11-26)
- pytest-recording: https://github.com/kiwicom/pytest-recording (read 2026-11-26)
- vcrpy changelog, httpx2 support: https://github.com/kevin1024/vcrpy/blob/master/docs/changelog.rst (read 2026-11-26)
- vcrpy advanced, `filter_headers`: https://github.com/kevin1024/vcrpy/blob/master/docs/advanced.rst (read 2026-11-26)
- Inspect AI eval CLI: https://inspect.aisi.org.uk/reference/inspect_eval.html (read 2026-11-26)
- Inspect AI logs: https://inspect.aisi.org.uk/eval-logs.html (read 2026-11-26)
- Inspect AI mockllm source: https://github.com/UKGovernmentBEIS/inspect_ai/blob/main/src/inspect_ai/model/_providers/mockllm.py (read 2026-11-26)
- promptfoo command line: https://github.com/promptfoo/promptfoo/blob/main/site/docs/usage/command-line.md (read 2026-11-26)
- promptfoo assertions: https://github.com/promptfoo/promptfoo/blob/main/site/docs/configuration/expected-outputs/index.md (read 2026-11-26)
- promptfoo telemetry: https://github.com/promptfoo/promptfoo/blob/main/site/docs/configuration/telemetry.md (read 2026-11-26)
- promptfoo custom scripts, `exec:`: https://github.com/promptfoo/promptfoo/blob/main/site/docs/providers/custom-script.md (read 2026-11-26)
- promptfoo model-graded assertions: https://github.com/promptfoo/promptfoo/blob/main/site/docs/configuration/expected-outputs/model-graded/index.md (read 2026-11-26)
- DeepEval metrics: https://github.com/confident-ai/deepeval/blob/main/docs/content/docs/metrics-introduction.mdx (read 2026-11-26)
- DeepEval JSON correctness: https://github.com/confident-ai/deepeval/blob/main/docs/content/docs/(non-llm)/metrics-json-correctness.mdx (read 2026-11-26)
- msw Node integration: https://mswjs.io/docs/integrations/node (read 2026-11-26)
- msw 2.x to 3.x migration: https://github.com/mswjs/mswjs.io/blob/main/src/content/docs/migrations/2.x-to-3.x.md (read 2026-11-26)
- pydantic-ai testing: https://github.com/pydantic/pydantic-ai/blob/main/docs/testing.md (read 2026-11-26)
- LangChain unit testing: https://docs.langchain.com/oss/python/langchain/test/unit-testing (read 2026-11-26)
- LiteLLM mock requests: https://docs.litellm.ai/docs/completion/mock_requests (read 2026-11-26)
- AI SDK testing: https://ai-sdk.dev/docs/ai-sdk-core/testing (read 2026-11-26)
- PyPI JSON metadata for versions: https://pypi.org/pypi/<package>/json (read 2026-11-26)
- npm registry metadata for versions: https://registry.npmjs.org/<package> (read 2026-11-26)

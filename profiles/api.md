---
profile: api
kind: cross-language
origin: preset
checked: 2026-11-26
devbox: [python@3.13, uv@latest, hurl@8.0.1]
---
# HTTP API profile

Covers HTTP API tests that drive a stood-up service from outside, whatever
language it's in. Schemathesis fuzzes it from its schema, and Hurl runs
request files against it. In-process API clients, such as
WebApplicationFactory, supertest or REST Assured, live in the language
profiles. Browser flows live in `browser.md`, and faults between services in
`chaos.md`.

Every record below ran on 2026-11-26 in `profiles/samples/api/` on a NixOS
host with devbox 0.17.2. The sample's SUT is a 68-line Python service with
an OpenAPI 3.0 spec and two planted bugs. An empty `total` raises a 500, and
one person gets a bare string where the spec says an array. `check.sh`
beside the sample stands the service up on port 8765, re-runs every record,
and stops it.

## Detection

| Signal | Means |
|---|---|
| `openapi.json`, `openapi.yaml`, `swagger.json`, `swagger.yaml` in the tree | OpenAPI spec written by people. See Tools, Schemathesis. |
| `/openapi.json`, `/swagger/v1/swagger.json`, `/v3/api-docs` served by the running SUT | OpenAPI spec generated from code. As an oracle it ranks with characterization. |
| `*.graphql`, `schema.graphql`, a `/graphql` endpoint | GraphQL API. Schemathesis takes it, [claude] unverified here. |
| `schemathesis.toml`, `schemathesis` in dev dependencies | existing: Schemathesis (API, Property) |
| `*.hurl` | existing: Hurl (API, E2E) |
| `pacts/*.json`, `pact` in dependencies, `PactNet`, `au.com.dius.pact` | existing: Pact (API) |
| `*.postman_collection.json` | Postman collection. Newman runs it. No preset. |
| `*.http`, `*.rest` | editor request files. No preset runner. |

## Environment

The service has to be running first. The working repo's SUT lifecycle
capability stands it up. The tools here need only its base URL and, for
Schemathesis, the spec as a file or URL.

| Package | Add when | Version checked |
|---|---|---|
| `python@3.13` and `uv@latest` | Schemathesis, whatever the SUT's language | Python 3.13.15, uv 0.12.22 |
| `hurl@<version>` | Hurl | 8.0.1, the newest devbox listed. Upstream is at 8.1.0. |

`uvx` runs Schemathesis from the uv cache without adding it to the SUT. Keep
uv off its own Python downloads, as in the python profile.

```json
"env": {
  "UV_PYTHON_DOWNLOADS": "never",
  "UV_PYTHON_PREFERENCE": "only-system"
}
```

### devbox

- `hurl --version`
  - does: shows which Hurl devbox gave
  - result: exit 0, `hurl 8.0.1 (x86_64-pc-linux-gnu) libcurl/8.22.0`
  - checked: 2026-11-26, sample, Hurl 8.0.1
- `curl -s "<base>/split?total=10.00&people=3"`
  - does: checks the stood-up service answers before the tools run
  - result: exit 0, `{"shares": ["3.34", "3.33", "3.33"]}`
  - checked: 2026-11-26, sample, curl from the host

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | Hurl | a user flow over HTTP against the stood-up stack, with captures between steps | 2 requests in 73 ms. One devbox package. |
| E2E | `browser.md` | the flow goes through a web UI | see that profile |
| API | Schemathesis | the SUT has an OpenAPI or GraphQL schema | 126 cases in 1.7 s. uvx fetched 27 packages on the first run. |
| API | Hurl | hand-written requests and asserts, in any SUT language | as the E2E row |
| API | Pact | the SUT's teams share consumer contracts | not run |
| Component | None. | Tools here drive a running service. Component tests come from the language profile. | none |
| Unit | None. | Unit tests come from the language profile. | none |
| Coverage | None. | Wrap the stood-up service in the language profile's coverage tool. | none |
| Property | Schemathesis | the schema's types, patterns and bounds define the inputs | same run as API |
| Mutation | None. | Mutation tools belong to the language profile. | none |
| Chaos | `chaos.md` | faults between the service and what it calls | see that profile |

## Tools

### Schemathesis

- jobs: API, Property
- package: `schemathesis`, run with `uvx schemathesis@<version>`
- version: 4.34.2
- docs: https://schemathesis.readthedocs.io/en/stable/reference/cli/

It generates requests from the spec, valid and invalid, and checks each
response against the spec and against rules such as "no 5xx". Each failure
prints a check code, a `curl` line that reproduces it and a `st replay <id>`
hint. Exit codes are 0 for a pass, 1 for a failed check and 2 when it
couldn't run.

- `uvx schemathesis@4.34.2 --version`
  - does: fetches it into the uv cache on first use
  - result: exit 0, `schemathesis, version 4.34.2`. The first run printed `Installed 27 packages`.
  - checked: 2026-11-26, sample, Schemathesis 4.34.2
- `uvx schemathesis@4.34.2 run openapi.json --url <base> --max-examples 50 --seed 1`
  - does: one run with the defaults, which stop an operation at its first failure
  - result: exit 1, `ST108 Response violates schema`, `curl -X GET 'http://127.0.0.1:8765/split?total=0&people=1'`, `1 found 1 unique failure`. It generated 4 cases in one run and 13 in another.
  - checked: 2026-11-26, sample, Schemathesis 4.34.2
- `uvx schemathesis@4.34.2 run openapi.json --url <base> --checks response_schema_conformance --max-examples 50 --seed 1`
  - does: checks only that responses match the schema, the API's written contract
  - result: exit 1 in 2.5 s, `ST108 Response violates schema: 1`, `{"shares": "0.00"}` where the spec says an array, `13 generated, 1 found 1 unique failure`
  - checked: 2026-12-04, sample, Schemathesis 4.34.2
- `uvx schemathesis@4.34.2 run openapi.json --url <base> --continue-on-failure --seed 1`
  - does: keeps testing an operation after a failure
  - result: exit 1, `126 generated, 3 found 5 unique failures`: ST101 Server error twice, ST108, ST103 Undocumented status code for the 500, and ST204 for a `TRACE` request
  - checked: 2026-11-26, sample, Schemathesis 4.34.2
- `uvx schemathesis@4.34.2 replay <test case id>`
  - does: resends one saved failure
  - result: exit 1, `ST101 Server error`, `[500] Internal Server Error`, `curl -X GET 'http://127.0.0.1:8765/split?total=&people=1'`
  - checked: 2026-11-26, sample, Schemathesis 4.34.2
- `uvx schemathesis@4.34.2 run openapi.json --url <base> --continue-on-failure --report junit --report-dir reports`
  - does: writes a JUnit file for CI or the recon report
  - result: exit 1, `reports/junit-<timestamp>.xml` with `failures="1" skipped="0" tests="1"`
  - checked: 2026-11-26, sample, Schemathesis 4.34.2

### Hurl

- jobs: API, E2E
- package: `hurl`, from devbox
- version: 8.0.1
- docs: https://hurl.dev/docs/running-tests.html

A `.hurl` file lists requests, each followed by the expected status and
`[Asserts]` lines such as `jsonpath "$.shares[0]" == "3.34"`. The sample's
`split.hurl` takes the base URL as a variable, so the same file runs against
any stack. Exit 3 means a request couldn't run and exit 4 means an assert
failed, which tells a down SUT from a wrong one.

The gate reads a `.hurl` file as one test. Put its `Driver:`, `Proves:`,
`Oracle:` and `Kind:` comment lines above the first request. Each status
line and `[Asserts]` line counts as an assertion, and `[Captures]` lines
don't.

- `python3 skills/framer-gate/provenance.py list . profiles/samples/api/sut`
  - does: reads the sample's `split.hurl` as the gate will
  - result: exit 0, one row for `split.hurl` at line 2 with 5 asserts and empty fields, since the sample has no block
  - checked: 2026-12-04, sample, rig HEAD 6d968b8 plus .129

- `hurl --test --variable base=<base> split.hurl`
  - does: runs the file as a test
  - result: exit 0, `Success split.hurl (2 request(s) in 1 ms)`, 73 ms wall
  - checked: 2026-11-26, sample, Hurl 8.0.1
- `hurl --test --variable base=http://127.0.0.1:8766 split.hurl`
  - does: shows the SUT down
  - result: exit 3, `Failed files:      1 (100.0%)`
  - checked: 2026-11-26, sample, Hurl 8.0.1
- `hurl --test --variable base=<base> <file with a wrong expected value>`
  - does: shows an assert failing
  - result: exit 4, `Failure ... (1 request(s) in 1 ms)`
  - checked: 2026-11-26, sample, Hurl 8.0.1

### Pact

- jobs: API
- package: the language's Pact library, such as `pact-python`, `PactNet` or `au.com.dius.pact`
- version: [claude] unverified
- docs: https://docs.pact.io/

Consumer tests run against a Pact mock and write a contract file. The
provider then replays the contract against itself. It fits when the people
who own the consumers take part, which a 90-minute run rarely has. Nothing
here ran.

## Pitfalls

**Schemathesis stops an operation at its first failure.** With the
defaults, the run found only the schema violation and missed the 500. With
`--continue-on-failure` it found both planted bugs and three more failures.
Checked 2026-11-26.

**Test case IDs change between runs.** The same `--seed 1` gave the same
failures with new IDs each time. `replay` reads saved cases from
`.schemathesis/` under the folder it ran in, so run `replay` from there.
Checked 2026-11-26.

**A JUnit report counts operations, not cases.** The report said
`tests="1"` and `failures="1"` for a run with 5 unique failures. Read the
console summary for the count. Checked 2026-11-26.

**Schemathesis tests methods the spec doesn't list.** A `TRACE` request
drew a 501 from the sample's server, reported as ST101 and ST204. Real
servers often answer the same way. Whether that's in scope is Frank's call,
and `--exclude-checks` drops it. Checked 2026-11-26.

**Schemathesis writes into the folder it runs in.** It left `.schemathesis/`
and `.hypothesis/` in `sut/`, plus `reports/` when asked for one. Add them to
the working repo's `.gitignore`. Checked 2026-11-26.

**Devbox's Hurl lags upstream.** Devbox listed 8.0.1 as its newest while
upstream had released 8.1.0. The sample's files ran on 8.0.1. Checked
2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store with Hurl and the uv
cache with Schemathesis, then runs Schemathesis from the cache offline.

- `profiles/samples/api/check.sh`
  - does: re-runs every record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, 11 s
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `uvx --offline schemathesis@4.34.2 --version`
  - does: runs Schemathesis from the uv cache alone
  - result: exit 0, `schemathesis, version 4.34.2`, 336 ms
  - checked: 2026-11-26, sample, uv from devbox

## Sources

- Schemathesis CLI reference: https://schemathesis.readthedocs.io/en/stable/reference/cli/ (read 2026-11-26)
- Schemathesis CLI tutorial: https://schemathesis.readthedocs.io/en/stable/tutorials/cli/ (read 2026-11-26)
- Schemathesis quick start: https://schemathesis.readthedocs.io/en/latest/quick-start/ (read 2026-11-26)
- Schemathesis stateful testing: https://schemathesis.readthedocs.io/en/stable/guides/stateful-testing/ (read 2026-11-26)
- Hurl, running tests: https://hurl.dev/docs/running-tests.html (read 2026-11-26)
- Hurl, asserting responses: https://hurl.dev/docs/asserting-response.html (read 2026-11-26)
- Hurl, templates and variables: https://hurl.dev/docs/templates.html (read 2026-11-26)
- Hurl manual, exit codes: https://hurl.dev/docs/manual.html (read 2026-11-26)
- Pact docs: https://docs.pact.io/ (read 2026-11-26)
- Pact CLI tools: https://docs.pact.io/implementation_guides/cli (read 2026-11-26)

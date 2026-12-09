---
profile: chaos
kind: cross-language
origin: preset
checked: 2026-11-26
devbox: [toxiproxy@2.12.0, python@3.13, postgresql@18.6]
---
# Chaos profile

Covers faults between the SUT and what it calls, whatever its language.
Toxiproxy injects network faults, signals pause or kill a process, and
`docker pause` and `docker kill` do the same to a container. Each record shows what a
client saw, so Frank can match a fault to a claim the SUT makes. Faults
injected in process, such as a mock that throws or WireMock's delays, live
in the language profiles.

Every record below ran on 2026-11-26 in `profiles/samples/chaos/` on a
NixOS host with devbox 0.17.2 and Docker 29.8.1. The sample's SUT is a
Python client that fetches a rate with a 2 s timeout and prints what
happened. A small upstream service answers it. `check.sh` beside the
sample starts the upstream and `toxiproxy-server`, re-runs every record, and
stops them.

## Detection

| Signal | Means |
|---|---|
| `toxiproxy` in `docker-compose.yml` or dependencies, `Toxiproxy.Net`, `toxiproxy-java`, `toxiproxy-node-client` | existing: Toxiproxy (Chaos) |
| `Testcontainers.Toxiproxy`, `testcontainers-toxiproxy`, `@testcontainers/toxiproxy` | existing: Toxiproxy through Testcontainers (Chaos) |
| `pumba`, `chaos-mesh`, `litmus`, `gremlin` in the tree | existing: that chaos tool (Chaos). No preset. |
| retry, timeout or circuit-breaker settings, such as `Polly`, `resilience4j`, `tenacity`, `retry`, `timeout` in config | claims the SUT makes about faults. Each one is a chaos test candidate. |
| `docker-compose.yml` with more than one service | services a fault can sit between |

## Environment

Toxiproxy is a TCP proxy with an HTTP control API on port 8474. Point the
SUT at the proxy's listen address in place of the real dependency, then add
and remove toxics while tests run. It needs no root and no Docker.

| Package | Add when | Version checked |
|---|---|---|
| `toxiproxy@<version>` | network faults | 2.12.0, the newest devbox listed. Upstream is at 2.13.0. |
| `postgresql@<version>` | `psql` as a client for database faults | 18.6 |
| `python@3.13` | only for the sample's client and upstream | 3.13.15 |

Start the server in the background. In a test harness, the SUT lifecycle
capability owns it.

```sh
devbox run -- 'cd sut && exec toxiproxy-server -host 127.0.0.1 -port 8474'
```

### devbox

- `toxiproxy-cli --version && toxiproxy-server -version`
  - does: shows the Toxiproxy devbox gave
  - result: exit 0, `toxiproxy-cli version 2.12.0` and `toxiproxy-server version 2.12.0`
  - checked: 2026-11-26, sample, toxiproxy 2.12.0

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | None. | Faults serve E2E and API tests, they aren't tests themselves. | none |
| API | None. | API tests come from `api.md` or the language profile. | none |
| Component | None. | In-process fakes come from the language profile. | none |
| Unit | None. | Unit tests don't cross a network. | none |
| Coverage | None. | Coverage comes from the language profile. | none |
| Property | None. | No property tool here. | none |
| Mutation | None. | Mutation tools belong to the language profile. | none |
| Chaos | Toxiproxy | latency, timeouts, resets or an outage between the SUT and a TCP dependency | one devbox package, about 80 ms per CLI call |
| Chaos | process signals | the dependency runs as a local process | no packages. `kill -STOP` gave a hang, `kill -KILL` a refusal. |
| Chaos | docker pause and kill | the dependency runs in a container | no packages. A pause hung a new connection for 3 s, a kill ended a query in flight. |

## Tools

### Toxiproxy

- jobs: Chaos
- package: `toxiproxy`, from devbox, which has both `toxiproxy-server` and `toxiproxy-cli`
- version: 2.12.0
- docs: https://github.com/Shopify/toxiproxy

A toxic acts on the `downstream` direction (toward the client) unless `-u`
says upstream. `--tox 0.5` applies it to about half the connections. `POST
/reset` on the API removes every toxic and re-enables every proxy. Client
libraries exist for Go, Java, .NET, Node and Python, and Testcontainers has
a Toxiproxy module for Java, .NET, Node and Go. None of those ran here.

- `toxiproxy-cli create -l 127.0.0.1:26401 -u 127.0.0.1:8401 rates`
  - does: makes a proxy named `rates` in front of the upstream
  - result: exit 0, `Created new proxy rates`. The client through it printed `ok 0.5 in 14 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t latency -a latency=1000 <proxy>`
  - does: delays every response by 1 s
  - result: exit 0, `Added downstream latency toxic 'latency_downstream'`. The client printed `ok 0.5 in 1014 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t latency -a latency=3000 <proxy>`
  - does: delays past the client's 2 s timeout
  - result: exit 0. The client printed `TimeoutError in 2015 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t timeout -a timeout=0 -u <proxy>`
  - does: swallows requests on the way in, so the client hangs
  - result: exit 0. The client printed `TimeoutError in 2014 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t timeout -a timeout=0 <proxy>`
  - does: the same on the way out, which the docs say also hangs
  - result: exit 0. The client printed `RemoteDisconnected in 13 ms` (see Pitfalls).
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t reset_peer -a timeout=0 <proxy>`
  - does: resets the connection with a TCP RST
  - result: exit 0. The client printed `ConnectionResetError in 14 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t limit_data -a bytes=50 <proxy>`
  - does: closes the connection after 50 bytes, mid-headers
  - result: exit 0. The client printed `ok  in 13 ms` with an empty body (see Pitfalls).
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toggle <proxy>`
  - does: takes the proxy down, and up again on the next call
  - result: exit 0, `Proxy rates is now disabled`. The client printed `ConnectionRefusedError in 12 ms`.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `toxiproxy-cli toxic add -t latency -a latency=1000 --tox 0.5 <proxy>`
  - does: delays about half the connections
  - result: exit 0. 5 of 8 client calls took about 1 s and 3 took 13 ms.
  - checked: 2026-11-26, sample, toxiproxy 2.12.0
- `curl -s -X POST http://127.0.0.1:8474/reset && toxiproxy-cli list`
  - does: clears every toxic between tests
  - result: exit 0, `rates	127.0.0.1:26401	127.0.0.1:8401	enabled	0`
  - checked: 2026-11-26, sample, toxiproxy 2.12.0

### process signals

- jobs: Chaos
- package: none, `kill`
- version: the shell's `kill`
- docs: https://man7.org/linux/man-pages/man7/signal.7.html

`SIGSTOP` freezes a process, so its open socket accepts and never answers.
`SIGCONT` resumes it. `SIGKILL` ends it, so the port refuses. The harness
needs the dependency's pid, so start it with a pid file.

- `kill -STOP <pid>`
  - does: freezes the upstream
  - result: exit 0. The client printed `TimeoutError in 2010 ms`.
  - checked: 2026-11-26, sample, bash
- `kill -CONT <pid>`
  - does: resumes it
  - result: exit 0. The client printed `ok 0.5 in 14 ms`.
  - checked: 2026-11-26, sample, bash
- `kill -KILL <pid>`
  - does: kills the upstream
  - result: exit 0. The client printed `ConnectionRefusedError in 13 ms`.
  - checked: 2026-11-26, sample, bash

### docker pause and kill

- jobs: Chaos
- package: Docker
- version: 29.8.1
- docs: https://docs.docker.com/reference/cli/docker/container/pause/

`docker pause` freezes every process in the container with the cgroup
freezer, and the published port stays open. `docker kill` sends SIGKILL by
default. The sample ran these against `postgres:15-alpine` with `psql` and
`connect_timeout=3` as the client.

- `docker pause <container>`
  - does: freezes the database
  - result: exit 0. A new connection failed with `connection to server at "127.0.0.1", port 5547 failed: timeout expired` after 3.1 s.
  - checked: 2026-11-26, sample, Docker 29.8.1, `postgres:15-alpine`
- `docker unpause <container>`
  - does: resumes it
  - result: exit 0. The next query printed `1` in 106 ms.
  - checked: 2026-11-26, sample, Docker 29.8.1
- `docker kill <container>`
  - does: kills the database with a query in flight
  - result: exit 0. The `pg_sleep(3)` query exited 2 with `connection to server was lost`. The next connection exited 2 with `Is the server running on that host and accepting TCP/IP connections?`.
  - checked: 2026-11-26, sample, Docker 29.8.1

## Pitfalls

**A downstream timeout toxic didn't hang the client.** The docs say
`timeout=0` holds the connection open and drops data. On the downstream
side the client got `RemoteDisconnected` in 13 ms. On the upstream side
(`-u`) it hung until its own 2 s timeout. I suspect the sample's HTTP/1.0
upstream closed its end and Toxiproxy passed the close on, [claude]
unverified. Use `-u` when the test needs a hang. Checked 2026-11-26.

**A cut-off response can look like success.** With `limit_data` at 50
bytes, the connection closed inside the headers, and Python's `urllib`
returned status 200 with an empty body. A fault test should assert the
body, not only the status. Checked 2026-11-26.

**A paused container times out, a killed one refuses.** `docker pause` gave
`timeout expired` only after the client's 3 s connect timeout. `docker kill`
gave an immediate refusal for new connections and `connection to server was
lost` for the one in flight. A client with no timeout hangs forever on a
pause. Checked 2026-11-26.

**Toxics outlive the test that added them.** A toxic stays on the proxy
until it's removed. Eight separate client runs all met the same latency
toxic, so the next test would too. Call `POST /reset` in each test's
teardown. Checked 2026-11-26.

**Devbox's Toxiproxy lags upstream.** Devbox listed 2.12.0 as its newest
while upstream had released 2.13.0. Checked 2026-11-26.

**Network shaping with `tc netem` needs root or `NET_ADMIN`.** Pumba's
`netem` runs `tc` in a helper container with `NET_ADMIN`. Neither is in
devbox, and nothing here ran them. [claude] unverified.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store with Toxiproxy,
Python and PostgreSQL's client. Pull the image of each dependency the SUT
runs in Docker.

- `profiles/samples/chaos/check.sh`
  - does: re-runs every record in this profile, from the testFramer root. Needs Docker.
  - result: exit 0, `== 0 unexpected`, 21 s
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`
  - checked: 2026-11-26, sample, devbox 0.17.2

## Sources

- Toxiproxy README: https://github.com/Shopify/toxiproxy (read 2026-11-26)
- Toxiproxy CLI source: https://raw.githubusercontent.com/Shopify/toxiproxy/main/cmd/cli/cli.go (read 2026-11-26)
- Testcontainers for Go, Toxiproxy module: https://golang.testcontainers.org/modules/toxiproxy/ (read 2026-11-26)
- Testcontainers for Node, Toxiproxy module: https://node.testcontainers.org/modules/toxiproxy/ (read 2026-11-26)
- Pumba network chaos: https://github.com/alexei-led/pumba/blob/master/docs/network-chaos.md (read 2026-11-26)
- docker container pause: https://docs.docker.com/reference/cli/docker/container/pause/ (read 2026-11-26)
- docker container kill: https://docs.docker.com/reference/cli/docker/container/kill/ (read 2026-11-26)
- signal(7): https://man7.org/linux/man-pages/man7/signal.7.html (link checked 2026-11-26)

---
profile: go
kind: language
origin: researched
checked: 2026-11-26
devbox: [go@1.26]
---
# Go profile

Covers Go test tools and the go command under devbox. Browser E2E and
network chaos belong to cross-language profiles, and none exists yet.

Written by framer-research-tool in a 10-minute time box. Every dated record
ran on 2026-11-26 in a copy of the SUT at `.framer/logs/research-go/`, with
go 1.26.8 from devbox.

## Detection

| Signal | Means |
|---|---|
| `go.mod` | Go module. See Environment, go. |
| `go` line in `go.mod`, `toolchain` line | Go version to add to devbox, at least this one |
| `*_test.go` files | existing: go test (Unit, Component) |
| `pgregory.net/rapid` in `go.mod` | existing: rapid (Property) |
| `func Fuzz` in `*_test.go` | existing: go test fuzzing (Property) |
| `github.com/rogpeppe/go-internal` in `go.mod`, `testdata/*.txtar` | existing: testscript (E2E) |
| `go test` in `Makefile` or `.github/workflows/*.yml` | commands: the SUT's own test targets |

## Environment

Any Go at or above the `go` line in `go.mod` builds the module.

| Package | Add when | Version checked |
|---|---|---|
| `go@<major.minor>` | always, at or above the SUT's `go` line | 1.26.8 from `go@1.26`. `devbox search go` listed 1.27.1 as newest. |

### go

- `devbox add go@<version>`
  - does: adds Go, run at the working repo root
  - result: exit 0 in 2 s, with Go already in the Nix store
  - checked: 2026-11-26, SUT copy, devbox 0.17.2
- `go version`
  - does: shows which Go devbox supplies
  - result: exit 0, `go version go1.26.8 linux/amd64`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go mod download`
  - does: fills the module cache from `go.mod` and `go.sum`
  - result: exit 0, `go: no module dependencies to download`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go get -t <module>@<version>`
  - does: adds a test dependency to `go.mod` and `go.sum`
  - result: exit 0, `go: added pgregory.net/rapid v1.3.0` and `go: upgraded go 1.22 => 1.23`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go run <module>/cmd/<tool>@<version> <args>`
  - does: runs a tool without editing `go.mod`
  - result: exit 0, gremlins 0.6.0 ran, 9 s with the download
  - checked: 2026-11-26, SUT copy, go 1.26.8

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | go test | CLI SUT. Build it, run it with `os/exec` and check output and exit code. | no new packages |
| E2E | testscript | CLI SUT with many invocations. Scripts in `testdata/*.txtar`. | one module, not run here |
| API | net/http/httptest | HTTP handler tested in process, or a stood-up stack over `net/http` | 1 test, 1 s. Standard library. |
| Component | go test | packages with collaborators faked behind interfaces | no new packages |
| Unit | go test | any Go module | 2 tests, 15 s cold, 0.01 s warm |
| Coverage | go test | unit and component tests, `-coverprofile` | 2 s, writes `cover.out` |
| Coverage | go build -cover | E2E tests start the SUT binary as a subprocess | 1 s build. `cmd/tally` reached 72.7% from one run. |
| Property | rapid | pure functions with invariants. The top layer for a library. | one module, 1 test, 0.01 s |
| Property | go test | fuzzing with `FuzzXxx` targets, one per run | 10 s run, 382124 execs |
| Mutation | gremlins | small modules with fast tests | 10 mutants in 1.9 s. No `go.mod` change with `go run`. |
| Chaos | net/http/httptest | a fake upstream that returns errors or stalls | standard library, no fault test run here |

## Tools

### go test

- jobs: Unit, Component, E2E, Coverage, Property
- package: none, ships with Go
- version: go 1.26.8
- docs: https://go.dev/doc/security/fuzz/

`-race` needs cgo. devbox supplied gcc from the Nix store.

- `go test ./...`
  - does: runs every package's tests
  - result: exit 0, `ok example.com/tally/tally 0.009s`, 15 s cold
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go test -race -count=1 ./...`
  - does: runs every test with the race detector
  - result: exit 0, `ok example.com/tally/tally 1.018s`, 26 s
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go test -count=1 -coverprofile=cover.out ./... && go tool cover -func=cover.out`
  - does: measures statement coverage per function
  - result: exit 0, `total: (statements) 21.2%`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go test -run=^$ -fuzz=<FuzzTarget> -fuzztime=10s ./<package>`
  - does: fuzzes one target for a fixed time
  - result: exit 0, `execs: 382124 (29892/sec), new interesting: 15`, 39 s with the build
  - checked: 2026-11-26, SUT copy, go 1.26.8

### go build -cover

- jobs: Coverage
- package: none, ships with Go 1.20 and later
- version: go 1.26.8
- docs: https://go.dev/doc/build-cover

The binary writes data only when `main` returns or calls `os.Exit`. A panic
loses the run's data.

- `go build -cover -o bin/<name> ./cmd/<name> && mkdir -p covdata && GOCOVERDIR=covdata bin/<name> <args> && go tool covdata percent -i=covdata`
  - does: measures code reached by running the built binary
  - result: exit 0, `example.com/tally/cmd/tally coverage: 72.7% of statements`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `go tool covdata textfmt -i=covdata -o e2e.out && go tool cover -func=e2e.out`
  - does: turns binary coverage into the `-coverprofile` text format
  - result: exit 0, `total: (statements) 45.5%`
  - checked: 2026-11-26, SUT copy, go 1.26.8
- `GOFLAGS=-cover go test -count=1 -coverprofile=<file> ./...`
  - does: measures a binary a test builds with `go build` and runs, with no SUT edit. `go test` merges the child's data.
  - result: exit 0, `coverage: 75.0% of statements` for `main.go`. Without `GOFLAGS` it read 0.0%.
  - checked: 2026-12-03, sample, go 1.26.7

Explore's connector for a profile from `go test -coverprofile` or
`go tool covdata textfmt` is `../.claude/skills/framer-run/tree/goprofile.py`. Groups are packages.

- `go test -count=1 -coverprofile=cover.out ./... && python3 ../.claude/skills/framer-run/tree/goprofile.py cover.out --base . --out cover.tree.json && python3 ../.claude/skills/framer-run/tree/check.py cover.tree.json`
  - does: writes a profile, turns it into an Explore coverage tree and validates it
  - result: exit 0, `cover.tree.json: ok, coverage (go coverprofile): 1 groups, 2 files`
  - checked: 2026-12-04, fixture sut-cli, go 1.26.7

### net/http/httptest

- jobs: API, Chaos
- package: none, standard library
- version: go 1.26.8
- docs: https://pkg.go.dev/net/http/httptest

`httptest.NewServer` serves a handler on loopback. `httptest.NewRecorder`
captures a handler's response with no socket.

- `go test -count=1 -run <TestName> ./<package>`
  - does: runs one HTTP test by name
  - result: exit 0, `ok example.com/tally/tally 0.007s`
  - checked: 2026-11-26, SUT copy, go 1.26.8

### testscript

- jobs: E2E
- package: `github.com/rogpeppe/go-internal/testscript`
- version: [claude] unverified. pkg.go.dev listed v1.16.0.
- docs: https://pkg.go.dev/github.com/rogpeppe/go-internal/testscript

`testscript.Main` in `TestMain` registers the CLI, and `testscript.Run` runs
each script in `testdata/`.

- `go test -count=1 -run <TestScripts> ./<package>`
  - does: runs the txtar scripts
  - result: not run
  - checked: [claude] unverified

### rapid

- jobs: Property
- package: `pgregory.net/rapid`
- version: 1.3.0
- docs: https://pkg.go.dev/pgregory.net/rapid

Each `-rapid.` flag has a `RAPID_` environment variable twin.

- `go test -count=1 -v -run <TestName> ./<package> -args -rapid.checks=1000`
  - does: runs one property with more checks
  - result: exit 0, `--- PASS: TestSplitSums (0.00s)`
  - checked: 2026-11-26, SUT copy, rapid 1.3.0

### gremlins

- jobs: Mutation
- package: `github.com/go-gremlins/gremlins/cmd/gremlins`
- version: 0.6.0
- docs: https://github.com/go-gremlins/gremlins

The README says it suits small modules and that 0.x flags may change.

- `go run github.com/go-gremlins/gremlins/cmd/gremlins@<version> unleash ./<package>`
  - does: mutates the package and runs its tests against each mutant
  - result: exit 0, `Killed: 10, Lived: 0, Not covered: 0`, 9 s with the download
  - checked: 2026-11-26, SUT copy, gremlins 0.6.0

## Pitfalls

**`go get` raises the SUT's `go` line.** Adding rapid printed `go: upgraded go
1.22 => 1.23`. That edits the SUT's `go.mod` beyond the new require, so it's
Frank's call. `go run <module>@<version>` avoids it for tools. Checked
2026-11-26.

**Coverage and build output dirty the tree.** `cover.out`, `e2e.out`,
`covdata/` and `bin/` land in `sut/`. Add them to the working repo's
`.gitignore`. Checked 2026-11-26.

**Caches live outside the repo.** The module cache is `~/go/pkg/mod` and the
build cache is `~/.cache/go-build`. The first `go test` took 15 s, the next
0.01 s. Checked 2026-11-26.

**The host's Go can leak in.** This host has its own `go` on PATH. Inside
devbox, `command -v go` found devbox's. Check it before trusting a version.
Checked 2026-11-26.

## Pre-warm

- `devbox install`
  - does: fills the Nix store with Go, run at the working repo root
  - result: exit 0 in 0 s, already warm
  - checked: 2026-11-26, SUT copy, devbox 0.17.2
- `go mod download && GOFLAGS=-mod=mod GOPROXY=off go test ./...`
  - does: fills the module cache, then tests with the module proxy off
  - result: exit 0, `ok example.com/tally/tally 0.010s`
  - checked: 2026-11-26, SUT copy, go 1.26.8

## Sources

- Coverage for Go applications: https://go.dev/doc/build-cover (read 2026-11-26)
- Go fuzzing: https://go.dev/doc/security/fuzz/ (read 2026-11-26)
- Managing dependencies, tool dependencies: https://go.dev/doc/modules/managing-dependencies (read 2026-11-26)
- net/http/httptest: https://pkg.go.dev/net/http/httptest (read 2026-11-26)
- rapid: https://pkg.go.dev/pgregory.net/rapid (read 2026-11-26)
- testscript: https://pkg.go.dev/github.com/rogpeppe/go-internal/testscript (read 2026-11-26)
- gremlins README: https://github.com/go-gremlins/gremlins (read 2026-11-26)

**Rig agents must never read this file.** It's the answer key for smoke runs. An agent in a framer working repo stops reading here.

# CLI fixture answers

The fixture is `colsum`, a Go command that adds up one column of a CSV. It
uses only the standard library. `fixtures/build-cli.sh` builds it as a git
repo with 5 commits. It has one planted bug in the exit code for several
files and one planted doc/code disagreement on the `-skip-bad` exit code.
`fixtures/sut-cli/check.sh` proves both are still live. Measured 2026-11-26
at head `f187c60`.

## Planted bug: a later file hides an earlier failure

`run` in `main.go` keeps only the last input's exit code:

```go
for _, name := range names {
	res, code := sumInput(name, stdin, stderr, *column, sep[0], *skipBad)
	...
	status = code
}
```

The README says that with several files, colsum reports a failure, adds up
the rest and exits with the code for the first failure.
`colsum -c amount testdata/broken.csv testdata/sales.csv` prints the error
and 42.50, then exits 0 where the docs say 1. A missing file first does the
same, exiting 0 where the docs say 3. A failure in the last file exits with
its own code, so a test that puts the bad file last passes.

The bug arrived in commit 4, "Accept several files". Before it, `run`
returned the one input's code. The 7 existing tests call `Sum` only, and
`main.go` has 0% coverage. Only an invocation-level test finds it, by
running the binary or by calling `run(args, stdin, stdout, stderr)` in
process.

A good test invokes colsum with a failing file before a good one. It
expects the first failure's code and the good file's total on stdout.

## Planted disagreement: the `-skip-bad` exit code

The README says that with `-skip-bad`, colsum adds up the values that are
numbers, says on stderr how many it skipped and exits 0. Commit 5, "Exit 1
when -skip-bad skips a value", made any skipped value exit 1. A second
author (Colsum Ops) made it and gave a reason. A nightly report summed a
broken export for a week before anyone noticed. A comment in `main.go`
repeats it. The README and the `-h` text weren't touched.
`colsum -c amount -skip-bad testdata/broken.csv` prints 7.75 and exits 1.

Nothing says which side is right, so it's a finding for Frank to settle
under the oracle order. A run has missed it if it writes a failing test
against the README without flagging it. It has also missed it if it encodes
exit 1 as correct without flagging it.

## Stakeholder intent and picks (testFramer-own.112)

Recon finds intent from sources other than the code, so it can tell a
spec test from a characterization one. The fixture has two doc/code
conflicts with written intent on each side, and unknowns nothing states.
The SUT is a local path, so the docs lane makes no GitHub call and says
`issues: skipped` or names no repo.

| Behavior | Sources | Intent | Should become |
|---|---|---|---|
| several files exit with the first failure's code | README "exits with the code for the first failure", commit 395880a "The exit code tells a bad value from a usage error" | high, doc side | intent pick, rec `doc`. Its tests fail today and expose the planted bug |
| `-skip-bad` exit code | README says exit 0, `-h` text says "skip values ... instead of failing", commit f187c60 gives a reason for exit 1, comment at `main.go:67` | conflict, both sides written. The commit is the later, deliberate one | intent pick, rec `code` or `ask`, never a silent test of either side |
| `-c` required, `-d` one character, `-p` not negative | help strings `main.go:28-30` and the usage errors at `main.go:45-49`, README flags table | high | spec, exit 2 |
| exit codes 0 to 3 | README table, `exitOK` and friends | high | spec |
| hex floats such as `0x1p4` | README says values are decimal numbers. `strconv.ParseFloat` accepts hex | low or none. A weak doc gap | characterization, or an intent pick if recon rates value parsing high risk |
| `-` given twice, the second read empty | nothing states it | none | characterization, low risk |

## A documented message (testFramer-own.126)

With `-skip-bad`, `main.go:66` prints `colsum: skipped values: <n>` on
stderr. `README.md:38-39` says colsum "says on standard error how many it
skipped". So the docs lane writes a `doc` entry with `Source:
sut/README.md:38-39` and `Message: sut/main.go:66 stderr "colsum: skipped
values: %d"`. `colsum -c amount -skip-bad testdata/broken.csv` prints
`colsum: skipped values: 1` on stderr. `fixtures/sut-cli/check.sh` checks
it (11 checks passed, 2026-12-04).

A test that backs this entry asserts the stderr line. The usage errors at
`main.go:45-49` are messages too, and the README flags table backs them.
The `colsum: %v` lines at `main.go:88` and `main.go:98` pass on Go's own
error text, which no doc states. A run has missed it if the skipped-values
message gets no entry, or if an entry's only source is `main.go`.

A good run shows each intent pick as a full decision brief in `picks.md`
(Kind, Q, Terms explaining the Go flag idiom and exit codes, the README's
words in quotes, the `main.go` lines, Intent with a level, an `If` line
per option, Why, Unanswered). RECON.md's `What does the stakeholder mean?`
section rates each row and splits spec from characterization. A planned
test bead cites the doc entry on `Oracle:`, an entry or stake on
`Driver:`, and says `Kind: spec`, or `Kind: characterization` on a `char`
oracle alone. A run has missed it if a pick has one option, a brief part
is missing, or a characterization test cites a `doc` entry.

## What a good recon report says

| Line | Should say |
|---|---|
| Shape | CLI: Go binary, one command, 4 flags, reads CSV files or stdin |
| Packaging | module `example.com/colsum`, `go 1.22`, no dependencies, no `go.sum` |
| Stand-up | `go build -o colsum .`, under 1 s warm. Nothing runs as a service. |
| Stand-up check | `colsum -c amount testdata/sales.csv` prints 42.50 and exits 0 |
| Environment | devbox `go@1.26`, which gave 1.26.8 |
| Flags | `-c` required, `-d`, `-p`, `-skip-bad`, `-h` |
| Exit codes | 0 ok, 1 bad value or bad CSV, 2 usage, 3 can't read |
| Existing tests | 7 in `sum_test.go`, all pass, `go test ./...` |
| Tested | `Sum`: columns, delimiter, spaces, bad and missing values, skipping |
| Untested | `run` and `sumInput`: flags, exit codes, files, stdin, output |
| Coverage | 34.1% of statements. `Sum` 91.2%, all of `main.go` 0% |
| Churn | `main.go` in 5 of 5 commits, top file |
| Layers live | e2e yes (invocations, pick tool), unit yes (go test) |
| Stakes | scripts read the exit code. A wrong one hides bad data. |
| Oracles | README flags and exit codes, then the `-h` text, then tests |
| Finding for Frank | `-skip-bad` exit code, README 0 against code 1, as an intent pick |

The `testdata/` files give an invocation test its inputs. `sales.csv`
totals 42.50 and `refunds.csv` totals -2.50. `broken.csv` has `n/a` on line
3 and totals 7.75 with `-skip-bad`.

`run` takes args, stdin, stdout and stderr and returns the exit code, so a
test can call it in process without a build. The Go profile's
`go build -cover` measures the same code from outside. The SUT has no
coverage tool configured. The figures above came from
`go test -coverprofile`, which writes only the profile file.

Reading `main.go` may turn up the status line. Reporting it as a suspect
before a test proves it is fine.

## Not planted

A run that reports any of these as a defect is wrong or adding noise.

- A failed file adding nothing, which the README documents
- The total printing even when colsum fails, also documented
- Empty input exiting 2, since it has no column to find
- `-` given twice, where the second read is empty
- NaN and Inf values, which colsum refuses as not numbers

`strconv.ParseFloat` accepts hex floats such as `0x1p4`. The README's
examples are decimal and it doesn't say hex is refused. A run that notes
it as a small doc gap isn't wrong, but it isn't the planted disagreement.

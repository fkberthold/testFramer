#!/usr/bin/env bats
# Profile lint: every profile in profiles/ must pass the checklist in
# profiles/SCHEMA.md. The other cases break one rule in a small valid profile
# and check that the lint names the problem, since agents fix profiles from
# its output.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  LINT="$REPO/skills/framer-research-tool/lint-profile.sh"
  P="$BATS_TEST_TMPDIR/tiny.md"
  cat > "$P" <<'EOF'
---
profile: tiny
kind: language
origin: researched
checked: 2026-11-20
devbox: [tinylang@1.2]
---
# Tiny profile

Covers the tiny language. Browser E2E lives in browser.md. Commands ran in a
copy of the SUT.

## Detection

| Signal | Means |
|---|---|
| `tiny.toml` | tiny project |
| `[test]` in `tiny.toml` | existing: tinytest (Unit) |

## Environment

| Package | Add when | Version checked |
|---|---|---|
| `tinylang@<version>` | always | 1.2.0 |

### tinybuild

```sh
## Detection
- `not a record, it sits in a fence`
```

- `tiny build`
  - does: builds the project
  - result: exit 0, `built 3 files`
  - checked: 2026-11-21, SUT copy, tiny 1.2.0

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | `browser.md` | the SUT has a web UI | see that profile |
| API | None. | tiny has no HTTP client yet | none |
| Component | tinytest | modules with collaborators faked | 2 tests, 0.1 s |
| Unit | tinytest | any tiny project | 5 tests, 0.1 s |
| Coverage | tinycov | tinytest is the runner | 0.3 s extra |
| Property | None. | no property tool exists for tiny | none |
| Mutation | None. | no mutation tool exists for tiny | none |
| Chaos | None. | no fault injection tool exists for tiny | none |

## Tools

### tinytest

- jobs: Unit, Component
- package: `tinytest`
- version: 0.4.0
- docs: https://tiny.example/test/

- `tiny test`
  - does: runs every test
  - result: exit 0, `5 passed`
  - checked: 2026-11-20, SUT copy, tinytest 0.4.0

### tinycov

- jobs: Coverage
- package: `tinycov`
- version: 0.1.0
- docs: https://tiny.example/cov/

- `tiny cov`
  - does: runs the tests under coverage
  - result: [claude] unverified
  - checked: [claude] unverified

## Pitfalls

**Tests hang on a closed port.** tinytest waits on a dead socket for ever.
Pass `--timeout 30`. Checked 2026-11-21.

**Coverage misses child processes.** tinycov only sees the test process.
[claude] unverified.

## Pre-warm

- `tiny fetch --offline`
  - does: installs from the cache alone
  - result: exit 0, `0 downloads`
  - checked: 2026-11-21, SUT copy, tiny 1.2.0

## Sources

- tinytest docs: https://tiny.example/test/ (read 2026-11-20)
- tinycov docs: https://tiny.example/cov/ (link checked 2026-11-20)
EOF
}

# Edit the fixture in place with a sed script.
edit() { sed -i -e "$1" "$P"; }

# Replace one section's body, keeping its heading.
body() {
  awk -v sec="$1" -v new="$2" '
    /^## / { skip = ($0 == "## " sec); print; if (skip) print "\n" new "\n"; next }
    !skip' "$P" > "$P.new" && mv "$P.new" "$P"
}

lint() { run "$LINT" "$P"; }

@test "the small fixture passes and reports its counts" {
  lint
  [ "$status" -eq 0 ]
  [[ "$output" == *"tiny.md: valid, 4 command records, 8 candidate rows, 2 tools"* ]]
}

@test "python.md passes" {
  run "$LINT" "$REPO/profiles/python.md"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"python.md: valid"* ]]
}

@test "every profile in profiles/ passes" {
  local f failed=0
  for f in "$REPO"/profiles/*.md; do
    [ "$(basename "$f")" = SCHEMA.md ] && continue
    "$LINT" "$f" || failed=1
  done
  [ "$failed" -eq 0 ]
}

@test "python.md with one heading removed fails and names it" {
  sed '/^## Pitfalls$/d' "$REPO/profiles/python.md" > "$BATS_TEST_TMPDIR/python.md"
  run "$LINT" "$BATS_TEST_TMPDIR/python.md"
  [ "$status" -eq 1 ]
  [[ "$output" == *"missing H2 '## Pitfalls'"* ]]
}

@test "usage errors exit 2" {
  run "$LINT"
  [ "$status" -eq 2 ]
  [[ "$output" == *usage* ]]
  run "$LINT" "$BATS_TEST_TMPDIR/absent.md"
  [ "$status" -eq 2 ]
  [[ "$output" == *"absent.md"* ]]
}

@test "every problem is reported, each with a line number when it has one" {
  edit '/^kind:/d; /^| Mutation /d; /^  - result: exit 0, `5 passed`$/d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"front matter has no 'kind:'"* ]]
  [[ "$output" == *"Candidates has no row for Mutation"* ]]
  [[ "$output" == *"tiny.md:58: record \`tiny test\` has no result"* ]]
  [[ "$output" == *"tiny.md: 3 problems"* ]]
}

# Front matter

@test "a profile with no front matter fails" {
  edit '1,7d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"tiny.md:1: no front matter. Line 1 must be ---"* ]]
}

@test "front matter values follow the schema" {
  edit 's/^profile: tiny$/profile: small/; s/^kind: language$/kind: lang/; s/^origin: researched$/origin: found/; s/^devbox: .*/devbox: tinylang/; s/^checked: .*/checked: last week/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"profile is 'small' but the file is tiny.md"* ]]
  [[ "$output" == *"kind is 'lang', want language or cross-language"* ]]
  [[ "$output" == *"origin is 'found', want preset or researched"* ]]
  [[ "$output" == *"devbox is 'tinylang', want a list like [python@3.13]"* ]]
  [[ "$output" == *"checked is 'last week', want YYYY-MM-DD"* ]]
}

@test "an unknown front matter key fails" {
  edit 's/^devbox:/extra: 1\ndevbox:/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"front matter key 'extra' isn't one of profile, kind, origin, checked, devbox"* ]]
}

@test "checked must equal the oldest command date" {
  edit 's/^checked: 2026-11-20$/checked: 2026-11-21/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"checked is 2026-11-21 but the oldest command record is 2026-11-20 (\`tiny test\`)"* ]]
}

# Headings

@test "a missing H1 fails" {
  edit '/^# Tiny profile$/d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"no H1 title before '## Detection'"* ]]
}

@test "a renamed H2 is missing and unexpected" {
  edit 's/^## Pre-warm$/## Prewarm/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"missing H2 '## Pre-warm'"* ]]
  [[ "$output" == *"unexpected H2 '## Prewarm'"* ]]
}

@test "H2 headings out of order fail" {
  edit 's/^## Pitfalls$/## TMP/; s/^## Pre-warm$/## Pitfalls/; s/^## TMP$/## Pre-warm/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'## Pitfalls' comes after '## Pre-warm'"* ]]
}

@test "a repeated H2 fails" {
  printf '\n## Sources\n\n- again: https://tiny.example/ (read 2026-11-20)\n' >> "$P"
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"second '## Sources'"* ]]
}

@test "an empty section fails" {
  body Pitfalls ''
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'## Pitfalls' is empty. Write None. and a one-sentence reason"* ]]
}

@test "None. needs a reason" {
  body Pitfalls 'None.'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'## Pitfalls' says None. with no reason"* ]]
}

@test "None. with a reason passes" {
  body Pitfalls 'None. Nothing failed in the copy.'
  lint
  [ "$status" -eq 0 ]
}

# Detection and Environment

@test "Detection needs the Signal and Means table" {
  edit 's/^| Signal | Means |$/| Path | Meaning |/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Detection table header is '| Path | Meaning |', want '| Signal | Means |'"* ]]
}

@test "Environment needs the package table" {
  edit '/^| Package | Add when/,/^| `tinylang/d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Environment has no '| Package | Add when | Version checked |' table"* ]]
}

# Candidates

@test "a job with no row fails" {
  edit '/^| Chaos /d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates has no row for Chaos. Add one, with None. and a reason if no tool fits"* ]]
}

@test "jobs out of order fail" {
  edit '/^| Unit /{h;d}; /^| Coverage /G'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates row for Unit comes after a Coverage row. Jobs go E2E, API, Component, Unit, Coverage, Property, Mutation, Chaos"* ]]
}

@test "an unknown job fails" {
  edit 's/^| Component | tinytest/| Integration | tinytest/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates job 'Integration' isn't one of E2E, API, Component, Unit, Coverage, Property, Mutation, Chaos"* ]]
}

@test "the Candidates header is checked" {
  edit 's/^| Job | Candidate | Fits when | Cost |$/| Job | Tool | Fits | Cost |/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates table header is '| Job | Tool | Fits | Cost |', want '| Job | Candidate | Fits when | Cost |'"* ]]
}

@test "a candidate with no Tools entry fails" {
  edit 's/^| Coverage | tinycov/| Coverage | tinycover/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates names 'tinycover' for Coverage, but Tools has no '### tinycover'"* ]]
  [[ "$output" == *"'### tinycov' isn't named in Candidates"* ]]
}

@test "a candidate must be one its tool's jobs field lists" {
  edit 's/^- jobs: Coverage$/- jobs: Unit/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates names 'tinycov' for Coverage, but its jobs field doesn't list Coverage"* ]]
}

@test "a None. row needs its reason in Fits when" {
  edit 's/^| Property | None. | no property tool exists for tiny |/| Property | None. | |/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates None. row for Property needs the reason in Fits when"* ]]
}

@test "None. stands alone for its job" {
  edit 's/^| Mutation | None. .*/&\n| Mutation | tinytest | any tiny project | slow |/'
  edit 's/^- jobs: Unit, Component$/- jobs: Unit, Component, Mutation/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates has None. and another row for Mutation. None. stands alone"* ]]
}

@test "empty Candidate, Fits when and Cost cells fail" {
  edit 's/^| Unit | tinytest | any tiny project | 5 tests, 0.1 s |/| Unit | | any tiny project | 5 tests, 0.1 s |/'
  edit 's/^| Component | tinytest | modules with collaborators faked | 2 tests, 0.1 s |/| Component | tinytest | | |/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates row for Unit has an empty Candidate cell"* ]]
  [[ "$output" == *"Candidates row for Component (tinytest) has an empty Fits when cell"* ]]
  [[ "$output" == *"Candidates row for Component (tinytest) has an empty Cost cell"* ]]
}

@test "a row with the wrong cell count fails" {
  edit 's/^| Unit | tinytest | any tiny project | 5 tests, 0.1 s |/| Unit | tinytest | any tiny project |/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Candidates row has 3 cells, want 4"* ]]
}

# Tools

@test "a tool missing a field fails" {
  edit '/^- version: 0.4.0$/d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'### tinytest' has no version field"* ]]
}

@test "tool fields go jobs, package, version, docs" {
  edit '/^- package: `tinycov`$/{h;d}; /^- version: 0.1.0$/G'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'### tinycov' fields are jobs, version, package, docs. Want jobs, package, version, docs"* ]]
}

@test "a tool's jobs must be known jobs" {
  edit 's/^- jobs: Unit, Component$/- jobs: Unit, Component, Smoke/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'### tinytest' jobs lists 'Smoke', which isn't a job"* ]]
}

@test "a tool's docs field needs a URL that Sources cites" {
  edit '/^- tinycov docs:/d'
  edit 's|^- docs: https://tiny.example/test/$|- docs: the README|'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'### tinycov' docs link https://tiny.example/cov/ isn't in Sources"* ]]
  [[ "$output" == *"'### tinytest' docs has no URL"* ]]
}

# Command records

@test "a record missing a field names the command and the field" {
  edit '/^  - does: builds the project$/d'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"record \`tiny build\` has no does"* ]]
}

@test "a record with no sub-bullets fails" {
  edit 's/^- `tiny build`$/- `tiny build`\n\n- `tiny clean`/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"record \`tiny build\` has no does"* ]]
}

@test "a record with an empty field fails" {
  edit 's/^  - does: runs every test$/  - does:/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"record \`tiny test\` has an empty does"* ]]
}

@test "checked needs a date or [claude] unverified" {
  edit 's/^  - checked: 2026-11-21, SUT copy, tiny 1.2.0$/  - checked: yesterday/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"record \`tiny build\` checked is 'yesterday', want <YYYY-MM-DD>, <where>, <versions> or [claude] unverified"* ]]
}

@test "a record with an extra sub-bullet fails" {
  edit 's/^  - result: exit 0, `built 3 files`$/&\n  - notes: fast/'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"record \`tiny build\` has a 'notes' sub-bullet. Records hold does, result and checked"* ]]
}

@test "a wrapped sub-bullet stays in its record" {
  edit 's/^  - result: exit 0, `built 3 files`$/  - result: exit 0,\n    `built 3 files`/'
  lint
  [ "$status" -eq 0 ]
}

# Pitfalls, Pre-warm and Sources

@test "a pitfall starts with its symptom in bold" {
  edit 's/^\*\*Tests hang on a closed port.\*\* /Tests hang on a closed port. /'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Pitfalls paragraph doesn't start with the symptom in bold"* ]]
}

@test "a pitfall says when it was checked" {
  edit 's/^Pass `--timeout 30`. Checked 2026-11-21.$/Pass `--timeout 30`./'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"pitfall '**Tests hang on a closed port.**' has no Checked <date> or [claude] unverified"* ]]
}

@test "Pre-warm needs a command record" {
  body Pre-warm 'Fetch the tiny cache before the day.'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"'## Pre-warm' has no command records"* ]]
}

@test "a Sources line keeps the title, URL and date form" {
  edit 's|^- tinytest docs: https://tiny.example/test/ (read 2026-11-20)$|- tinytest docs https://tiny.example/test/|'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"Sources line isn't '- <title>: <URL> (read <date>)' or '(link checked <date>)'"* ]]
}

@test "a researched profile can't say None. under Sources" {
  body Sources 'None. Nothing was read.'
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"a researched profile cites its sources, so '## Sources' can't be None."* ]]
}

---
name: framer-gate
description: Takes one finished framer bead through the scripted checks. A test or capability that passes every check merges on its own and joins Frank's read queue, capabilities first. Anything else Frank reads live (accept, rework, drop or ask). Also shows a merged bead from the queue or reworks it. Use only when framer-run directs it or Frank asks to read or rework a bead.
argument-hint: [bead-id]
---

# framer-gate

Main holds only software Frank understands [frank]. A test or capability
bead whose scripted checks all pass merges on its own, and joins BUILD.md's
read queue for Frank to read when he can. Capabilities go first in the
queue, with a page banner and an Ask summary until he reads them
[frank 2026-12-05] (.170). Any stop reason sends a bead to his live read,
where you merge only on `accept`. A capability whose red-run proof failed,
or whose diff leaves its Files line, stops there as before. Closing at merge is
what unblocks its dependents, so never close a capability or test bead any
other way.

Start every Bash command with this line, id filled in once you have it:

```
ID=<bead-id>; ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)"); WT="$ROOT/.framer/wt/$ID"; BR="bead/$ID"; . "$ROOT/.framer/run.env"; T=$(( ($(date +%s) - ${BUILD_START:-$(date +%s)}) / 60 )); mkdir -p "$ROOT/.framer/logs"
```

## Verbs

Once recon writes `$ROOT/.framer/scripts/INDEX.md`, it lists this run's
verbs: one script for each action on the SUT or the harness
(`.claude/skills/framer-verbs/VERBS.md`, testFramer-2fw). Before you
install a package, run a layer or the suite, measure coverage, or list,
run or apply a mutant, read it. Call `$ROOT/.framer/scripts/<verb>` as it
shows, never the tool behind it, and never write a script that does a
verb's job. A missing verb prints `not measured: <why>`: carry that line
into what you write, and don't work around it. An action you need that
has no verb: raise a block naming it, with
`bash "$ROOT/.claude/skills/framer-run/framer.sh" block raise no-verb "<the action> has no verb"`,
and go on without it.

## 1. Pick

Test-only beads merge in batches in the background, with no turn of yours
(testFramer-0sf). A test-only bead adds or changes test files under
`harness/<layer>/` and nothing else. Once its checks pass, its route says
auto and its own suite passes, `precheck.sh` merges it with others whose
file names differ, runs one suite on the merged main and moves main only
when that passes. A failing batch splits until the bead that fails alone
goes back as rework. Each bead keeps its own merge commit, close and
gate-log entry. Run this first. It prints each batch line since the last call.

```bash batched
bash "$ROOT/.claude/skills/framer-gate/precheck.sh" batched "$ROOT"
```

- `merged <id> <sha> batch of <n>, log <path>`: do step 7 item 1 for it, then say `T+mm auto-merged <id> <sha> in a batch of <n>, <log>`.
- `rework <id> <why>`: say `T+mm <id> sent back: <why>`.
- `split`, `stop` or `error`: say it in one line as printed.

Then pick, even when `$ARGUMENTS` names a bead. It prints `docs` while
`framer.sh docs-stale` names a bead merged over `DOCS_LAG` seconds ago
(default 120), and no bead until the docs catch up. A newer merge is the
docs agent's to catch up in the background, so it holds no read
(testFramer-own.150). Otherwise it takes capabilities before tests, then
priority 0 first, then the oldest.

```bash pick
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
LAG=$(sed -n 's/^DOCS_LAG=//p' "$ROOT/.framer/run.env" | tail -n 1)
if ! STALE=$(bash "$ROOT/.claude/skills/framer-run/framer.sh" docs-stale --lag "${LAG:-120}"); then printf 'docs\n%s\n' "$STALE"; else
bd list --status in_progress --label-any capability,test --limit 0 --json | jq -r '
  def has($l): (.labels // []) | index($l) != null;
  ([.[] | select(has("awaiting-read"))] | sort_by((has("capability") | not), .priority, .created_at, .id) | first) as $next
  | ([.[] | select(has("capability") and .priority == 0 and (has("awaiting-read") | not))] | sort_by(.created_at, .id) | first) as $chain
  | if $next == null then empty
    elif $chain != null and ((($next | has("capability")) and $next.priority == 0) | not) then "wait \($chain.id) \($next.id)"
    else $next.id end'
fi
```

- `docs` and the lines after it: Frank reads `BUILD.md`, `guide.md` and `questions.md` while the build runs, so each must show a merge within `DOCS_LAG` of it. Past that the docs agent is behind or died. Say `T+mm docs first: <n> stale` and return to framer-run. Its Docs step starts a docs agent and invokes the gate again. In three smoke runs a gate that skipped this left the docs behind for every merge after the second.
- Anything else, when `$ARGUMENTS` names a bead: if `bd show <id>` says closed, go to step 8 (the read queue). Otherwise take that bead.
- An id: run `ready` with it, then read the bead `ready` printed.
- `wait <cap> <next>`: priority 0 marks the first test's chain, and `<cap>` is still being written. If `<next>` merged first, the first test would wait one more merge. Say `T+mm waiting for <cap>, which the first test needs. <next> is next. Say "read <next>" to take it now.` and return to framer-run. If Frank says `read <next>`, take it as `$ARGUMENTS`.
- Nothing: say `T+mm nothing awaiting read` and return to framer-run.

An id goes through `ready` before you take it. The gate never runs a check
or a suite in your turn (testFramer-own.210). In run 11 the session ran 3
beads' checks in its foreground, and workers sat at 0 of 3 for 8 minutes.
The checks run in the background for every awaiting bead at once, and
`ready` prints the bead to take: that id when its checks are done, or the
first other bead whose checks are, an accepted bead whose suite is done
before either. It never prints a bead a batch will merge.

```bash ready
bash "$ROOT/.claude/skills/framer-gate/precheck.sh" ready "$ROOT" "$ID"
```

- An id: take that bead, whichever pick printed.
- `running <ids>`: their checks are running in the background. Say `T+mm gate checks running: <ids>` and return to framer-run, which keeps dispatching. Never run a check, a suite or a gate script of your own to speed it up.

## 2. Already merged?

```
git -C "$ROOT" log main --merges -F --grep="Merge $ID: " --format=%h -1
```

If it prints a sha, a restarted gate merged this bead already. Go to step 7.
If `$ROOT/.framer/logs/gate-$ID.accepted` exists, Frank accepted it on a
live read and its suite was running. Go to step 6, item 2.

## 3. Check

Every check here is a script, so an auto merge rests on exit codes, not on
your reading. Check `sut/` first, then the tests. Each test the bead adds must carry its provenance
block (`Driver:`, `Proves:`, `Oracle:`, `Kind:`, as framer-work step 4
says) and at least one assertion. A script decides, not you. It also
holds each `[frank]` tag in a test against picks.md and the bead's notes,
which the snippet writes to `gate-$ID.notes` first.

The eight check snippets below (sut-check, verb-check, check-tests, check-brief,
kill-check, dup-check, conv-check and paths) run through `precheck.sh`, in that order, as written,
in the background (testFramer-own.150, .210). Run only the `precheck`
snippet. It prints what each check printed on this branch head. When they
haven't finished it starts them in the background, if they aren't running,
and exits 3. Then say `T+mm <id> checks running` and return to framer-run.
Otherwise act on its output as each snippet's bullets say.

```bash precheck
bash "$ROOT/.claude/skills/framer-gate/precheck.sh" checks "$ROOT" "$ID" --no-wait
```

No bead changes `sut/` outside the SUT's own test paths, a capability
included (testFramer-6w8.23). A black-box test lives under
`harness/<layer>/`, and conv-check and the hand-back move it to the SUT's
own path later. In smoke run cc-smoke-1 a layer runner ran its tests from
`sut/test/`. 7 of 8 new tests landed there, and every measure counted only
the 1 under `harness/`. Tests that must build with the SUT live at its test
paths, which the tests lane names in run.env as `SUT_TEST_PATHS`. Unset, as
for a JS or Python SUT, no `sut/` path passes. The script lists each path
the branch adds, changes or deletes under `sut/` outside them, against its
merge base with main.

```bash sut-check
bash "$ROOT/.claude/skills/framer-gate/sut-check.sh" "$ROOT" "$ID" > "$ROOT/.framer/logs/gate-$ID.sut" 2>&1; echo "sut=$?"; cat "$ROOT/.framer/logs/gate-$ID.sut"
```

- `sut=0`: go on.
- `sut=1`: don't show the bead. Send it back with the script's lines as the reason. They name each path and say where tests go. Tell Frank `T+mm <id> sent back: it changes <n> paths under sut/`, then return to framer-run. Never set `SUT_TEST_PATHS` yourself to let a bead through.
- `sut=2`: the check couldn't run. Go on.

```bash rework-sut
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by sut-check, also in .framer/logs/gate-$ID.sut:
$(cat "$ROOT/.framer/logs/gate-$ID.sut")"
```

No bead writes a script that does a verb's job (testFramer-2fw.7). Once
recon wrote `.framer/scripts/INDEX.md`, the script fails a branch that adds
an executable outside `harness/<layer>/run`, `harness/run`,
`harness/support/` or `.framer/scripts/`, or a file named for a verb. A
new or changed `.framer/cover-run`, `kill-apply` or `kill-restore` fails
too while the verb that replaces it is present. A run with no INDEX.md
passes.

```bash verb-check
bash "$ROOT/.claude/skills/framer-gate/verb-check.sh" "$ROOT" "$ID" > "$ROOT/.framer/logs/gate-$ID.verb" 2>&1; echo "verb=$?"; cat "$ROOT/.framer/logs/gate-$ID.verb"
```

- `verb=0`: go on.
- `verb=1`: don't show the bead. Send it back with the script's lines as the reason. Each names a path and the verb or place to use. Tell Frank `T+mm <id> sent back: it writes <n> scripts outside the verbs`, then return to framer-run.
- `verb=2`: the check couldn't run. Go on.

```bash rework-verb
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by verb-check, also in .framer/logs/gate-$ID.verb. Call the verb from .framer/scripts/INDEX.md for each action. If no verb fits, raise a block naming the action, as framer-work's Verbs says, and never write a script for it:
$(cat "$ROOT/.framer/logs/gate-$ID.verb")"
```

```bash check-tests
bd show "$ID" --json | jq -r '.[0].notes // ""' > "$ROOT/.framer/logs/gate-$ID.notes"; python3 "$ROOT/.claude/skills/framer-gate/provenance.py" check --repo "$ROOT" --branch "$BR" --framer "$ROOT/.framer" --notes "$ROOT/.framer/logs/gate-$ID.notes" > "$ROOT/.framer/logs/gate-$ID.tests" 2>&1; echo "tests=$?"; cat "$ROOT/.framer/logs/gate-$ID.tests"
```

- `tests=0`: go on. A `skip:` line names a test file the script can't read, and it stops an auto merge. A support file such as `conftest.py` gets no line. An `xfail:`, `char:`, `backed:`, `unbacked:`, `unclear:` or `fromsut:` line is for the route.
- `tests=1`: don't show the bead. Send it back with every `provenance:`, `assertion:` and `wording:` line as the reason, then tell Frank in one line, `T+mm <id> sent back: <n> tests lack provenance or an assertion, or pin wording`, and return to framer-run. Frank never reads a test that fails this floor. A `wording:` line is a test whose only values are strings copied from the code that no doc, expectation or pick names [frank] (.139). Tests are documentation, and a test like that misleads its reader.
- `tests=2`: the script couldn't run. The route stops the bead. Say so in item 4 and show it at `full` depth.

```bash rework-tests
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by check-tests: $(grep -E '^(provenance|assertion|wording):' "$ROOT/.framer/logs/gate-$ID.tests" | paste -sd' ' -)"
```

Then check the brief. It holds the worker's brief against its red-run log
and its branch, prints the key lines' code, and counts the diff against the
bead's budget. For a capability it prints one `template:` line a file with
its `cmp` result against `.framer/templates/`, which gate-log.md keeps.

```bash check-brief
DESC=$(bd show "$ID" --json | jq -r '.[0].description'); KIND=$(bd show "$ID" --json | jq -r 'if (.[0].labels // [] | index("capability")) then "capability" else "test" end'); BUDGET=$(sed -n 's/^Budget:[[:space:]]*//p' <<<"$DESC" | head -1); bash "$ROOT/.claude/skills/framer-gate/check-brief.sh" --brief "$ROOT/.framer/briefs/$ID.md" --red "$(bash "$ROOT/.claude/skills/framer-work/run-log.sh" --latest "$ID-red")" --repo "$ROOT" --branch "$BR" --oracle "$(sed -n 's/^Oracle:[[:space:]]*//p' <<<"$DESC")" --kind "$KIND" --budget "${BUDGET:-$LINE_BUDGET}" --templates "$ROOT/.framer/templates" --proof "$(sed -n 's/^Proof:[[:space:]]*//p' <<<"$DESC")" --target "$(sed -n 's/^Target:[[:space:]]*//p' <<<"$DESC")" > "$ROOT/.framer/logs/gate-$ID.brief"; c=$?; cat "$ROOT/.framer/logs/gate-$ID.brief"; echo "check=$c"
```

When the bead's `Proof:` or `Target:` names a SUT line, the red run must
break the SUT under `sut/`. A break in the test's own expected value
proves nothing about that line, as four run 7 beads showed. The script
decides this, not you. On a `mismatch: the bead's Proof names` line for a
test, don't show the bead. Send it back with that line as the reason and
tell Frank `T+mm <id> sent back: its break edited the test, not the SUT line`.
A capability with that line goes on to the route, which stops it live.

```bash rework-proof
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by check-brief: $(grep "^mismatch: the bead's Proof names" "$ROOT/.framer/logs/gate-$ID.brief")"
```

Then run the kill check. A survivor bead (`Driver: survivor <id>`, up to
`SURVIVOR_GROUP` mutants from one function) exists to kill its mutants, so
the script runs each one against the branch's tests (testFramer-own.122,
.162). For every mutant, a test in a file the branch changed must fail
under it, and the check names each mutant that survives. A test already on main doesn't count. Any other bead always
passes, and while survivors are left its branch runs the top few, so the
merge's kills take them off the reserve's list.

A checked-decision bead (`Driver: probe <id>`, label `writer`) gets the
kept-only-if rule first (testFramer-6ew.2). `writer.py check` turns each
probe on in a copy of `sut/` and runs the branch's new tests. Each probe
must fail one of them by an assert, a `pytest.raises` that saw nothing or a
strict xpass. A crash is incidental and doesn't count. Each new test must
pass or strict-xfail on main and catch a probe still open at the check.
A probe another merge closed already isn't required, and a test that
closes no open target is redundant, so it isn't kept (testFramer-6ew.5). Its `caught` rows go to
`.framer/logs/kill/<id>.probes`, which the duplicate check reads.

```bash kill-check
bash "$ROOT/.claude/skills/framer-run/framer.sh" kill-check "$ID" > "$ROOT/.framer/logs/gate-$ID.kill" 2>&1; echo "kill=$?"; cat "$ROOT/.framer/logs/gate-$ID.kill"
```

- `kill=0`: go on.
- `kill=1`: a mutant or probe survived, or a new test wasn't kept. Don't show the bead. Send it back with the `survived` and `not kept` lines as the reason and tell Frank `T+mm <id> sent back: its mutant or probe survived the new test`. Then return to framer-run.
- `kill=2`: the check couldn't run. Label the bead `concern` with the script's line as the reason, so the route stops it for a live read.

```bash rework-kill
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by kill-check: $(grep -E '^(survived|not kept)' "$ROOT/.framer/logs/gate-$ID.kill" | paste -sd' ' -)"
```

Then run the duplicate check, on every bead with a new test
(testFramer-own.174, deciding .134). Each new test must add something over
main: a mutant no test on main kills, from the kill check above, or a SUT
line or branch no test on main runs, from the new test run alone under
`.framer/cover-run`. A test with neither is redundant. Tests are
documentation, and a redundant one costs its reader and flatters the count.
Run 9's kill matrix found 8 of 40 harness tests redundant. A test that runs
new code but kills nothing new passes. Mutants can't tell it apart from
another, which TRACE flags at wrap.

A test is redundant only when measured (.184). With no new line or branch,
the check needs kill data for every mutant on the test's lines that main
doesn't kill. When the kill check never ran one, the test prints
`unmeasured:` and passes, and the route writes `note: not measured` to the
gate log. Run 10 sent back device-checks' `--time-offset 15` test that way,
and it was the only killer of a boundary mutant. A strict expected failure
pins a bug and is never redundant.

```bash dup-check
bash "$ROOT/.claude/skills/framer-gate/dup-check.sh" "$ROOT" "$ID" > "$ROOT/.framer/logs/gate-$ID.dup" 2>&1; echo "dup=$?"; cat "$ROOT/.framer/logs/gate-$ID.dup"
```

- `dup=0`: go on, `unmeasured:` lines included.
- `dup=1`: don't show the bead. Send it back with every `redundant:` line as the reason and tell Frank `T+mm <id> sent back: <n> new tests add nothing over main`. Then return to framer-run.
- `dup=2`: a new test recorded no footprint, so the check can't judge it. Label the bead `concern` with the `couldn't measure` line as the reason, so the route stops it for a live read.

```bash rework-dup
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by dup-check: $(grep '^redundant:' "$ROOT/.framer/logs/gate-$ID.dup" | paste -sd' ' -)"
```

Then run the conventions check (testFramer-6w8.15). People will want the
tests merged into their own repo, so each bead's files must work from the
home `.framer/conventions.md` maps them to. In a scratch copy of `sut/`,
the script lays main's harness files and the bead's at their homes. It
runs the project's own Lint and Format commands on the bead's files, then
its runner on the bead's test files only.

```bash conv-check
bash "$ROOT/.claude/skills/framer-gate/conv-check.sh" "$ROOT" "$ID" > "$ROOT/.framer/logs/gate-$ID.conv" 2>&1; echo "conv=$?"; cat "$ROOT/.framer/logs/gate-$ID.conv"
```

- `conv=0`: go on.
- `conv=1`: their linter, their format check or their runner failed at the new home, or a file's home is already taken. Don't show the bead. Send it back with the output as the reason, and tell Frank `T+mm <id> sent back: it fails the project's own <steps>`, naming the steps from the last line. Then return to framer-run.
- `conv=2`: the check couldn't run, such as no conventions file yet or no way to run only the new files. Go on. It never stops a bead. On a live read, put its last line under the check's lines.

```bash rework-conv
bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[claude] rework by conv-check: the bead's files fail the project's own checks at their new home. Fix the files, not the check. Output, also in .framer/logs/gate-$ID.conv:
$(head -n 60 "$ROOT/.framer/logs/gate-$ID.conv")"
```

Then list each changed path outside the bead's `Files:` line. A trailing
`/` on a Files path owns everything under it.

```bash paths
OWN=$(bd show "$ID" --json | jq -r '.[0].description' | sed -n 's/^Files:[[:space:]]*//p'); git -C "$ROOT" diff --name-only "main...$BR" | awk -v own="$OWN" 'BEGIN { n = split(own, p, /[[:space:]]*,[[:space:]]*/); sub(/[[:space:]]+$/, "", p[n]) } { ok = 0; for (i = 1; i <= n; i++) if (p[i] != "" && ($0 == p[i] || (p[i] ~ /\/$/ && index($0, p[i]) == 1))) ok = 1; if (!ok) print }' > "$ROOT/.framer/logs/gate-$ID.outside"; cat "$ROOT/.framer/logs/gate-$ID.outside"
```

An empty diff goes straight to rework with `no commits on the branch`.

## 4. Route

`route.sh` decides auto or live from the checks and the bead. A
capability routes like a test, attended or not (.170). It stops a bead for
Frank's live read on a check that skips, warns or didn't pass (for a
capability, `capability's red-run proof failed`), a `concern` label, a path
outside Files,
a strict expected-failure test, a characterization test in a high-risk
area, a spec test its oracle doesn't back or can't be judged against, a
spec test whose expected value comes from the SUT, or a second rework of
the same bead. For a fix bead it counts the original's reworks too.

A test whose Oracle cites a standard definition, as `definition sample
skewness (Fisher-Pearson adjusted G1), independent calc` with a
`Reference:` line, merges on its own when the test computes the expected
value itself (testFramer-6ew.6). provenance.py reads its imports and calls
with ast. The expected side may not call the SUT's package, a harness
module that imports it, or the library call the target function makes for
its value. Any of those prints `fromsut:` and stops live. A literal under a
definition stops as oracle unclear. A backed one gets a `note:` line naming
the definition.

A survivor bead's characterization tests don't stop it (.134, decided
2026-12-05). It merges on its checks when the kill check names every
mutant its Driver lists as killed by a new test, check-tests passes, and
every dup-check line is `ok:`. Its other stops stand. The route prints a
`note:` line naming the mutants, and the bead joins the read queue.

```bash route
O=$(bd show "$ID" --json | jq -r '.[0].metadata.rework_of // empty'); if [ -n "$O" ]; then bd show "$O" --json > "$ROOT/.framer/logs/gate-$ID.origin"; else : > "$ROOT/.framer/logs/gate-$ID.origin"; fi; bd show "$ID" --json > "$ROOT/.framer/logs/gate-$ID.bead"; bash "$ROOT/.claude/skills/framer-gate/route.sh" --bead "$ROOT/.framer/logs/gate-$ID.bead" --tests "$ROOT/.framer/logs/gate-$ID.tests" --brief "$ROOT/.framer/logs/gate-$ID.brief" --outside "$ROOT/.framer/logs/gate-$ID.outside" --stakes "$ROOT/.framer/recon/stakes.md" --origin "$ROOT/.framer/logs/gate-$ID.origin" --kill "$ROOT/.framer/logs/gate-$ID.kill" --dup "$ROOT/.framer/logs/gate-$ID.dup" ${UNATTENDED:+--unattended} > "$ROOT/.framer/logs/gate-$ID.route"; echo "route=$?"; cat "$ROOT/.framer/logs/gate-$ID.route"
```

Label a bead `concern` before you route it when a worker's reply, evidence
or brief leaves a doubt the scripts can't settle. Say why in the note:
`bd update "$ID" --add-label concern --append-notes "[claude] concern: <why>"`.

- `route=0`: auto. Record the read, then go to step 6, Merge. Frank says no word. A conflict or a red suite there still sends the bead back as rework, as on a live read. The full suite in step 6 is a check a capability must pass too.

  ```bash auto-read
  echo auto > "$ROOT/.framer/logs/gate-$ID.depth"; git -C "$ROOT" diff --numstat "main...$BR" | awk '{s+=$1+$2} END {print s+0}' > "$ROOT/.framer/logs/gate-$ID.lines"; bd update "$ID" --set-metadata read_seconds=0 --set-metadata read_lines=$(cat "$ROOT/.framer/logs/gate-$ID.lines") --set-metadata read_depth=auto
  ```

- `route=1`: live. Log the stop, then show the bead (step 5). Put every `stop:` line first in your message, under `Stopped for you:`.

  ```bash stopped
  bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" stop --framer "$ROOT/.framer" --id "$ID" --t "$T"
  ```

- `route=2`: the script couldn't run. Treat it as live and say so.

## 5. Live read

Frank can't read every line the rig writes, so depth goes by bead type.
A capability is shared code every test leans on, so one stopped here he
reads whole. A test bead stopped here is one behavior copied from its
layer's pattern, and he reads its brief and key lines, with the whole diff
on request.

Pick the depth from the kind, the check and the priority:

| Bead | Depth | Frank sees |
|---|---|---|
| capability | `full` | the whole diff |
| test, check ok | `brief-lines` | the brief, then the key lines |
| test at priority 3, check ok | `brief` | the brief alone |
| test, check failed | `full` | the whole diff, after the check's lines |

A failed check means the brief can't stand in for the code, so say so
first: `The brief doesn't match the red run, so here is the whole diff.`

Tool output doesn't reach Frank reliably, so put all of this in your message:

1. `T+mm <id> <title> unread <n>/<cap> depth <depth>`, with `n=$(bd count --status in_progress --label capability)`, then the route's `stop:` lines.
2. Each `Oracle:` entry, from `awk -v id=<entry> '/^### /{p=($2==id)} p' "$ROOT/.framer/expectations.md"`. A capability shows its `Provides:` and `Verify:` lines instead.
3. The latest `[claude] evidence` note from `bd show "$ID"`.
4. The check's `mismatch:`, `brief:`, `lines:` and `far over budget:` lines, as printed, and check-tests' `ok:` or `skip:` lines.
5. `git -C "$ROOT" diff --stat "main...$BR"`.
6. By depth:
   - `full`: `git -C "$ROOT" diff "main...$BR"`, whole, in a `diff` block.
   - `brief-lines`: `$ROOT/.framer/briefs/$ID.md`, whole, then the check's lines under `--- key lines`, in a code block.
   - `brief`: the brief, whole.

At `full`, paste every line of the diff, however long. Never summarize,
shorten or elide a file. Frank accepts the code he read, not your account
of it. The one exception is a file byte-identical to its source under
`$ROOT/.framer/templates/`. Show the `cmp` that proves it in its place.
At `brief` or `brief-lines`, end with `Say "diff" for the whole diff.`,
and at `brief` add `or "lines" for the key lines.`

Then record when he started, the depth and the diff's size. The line count
is taken now because the three-dot diff is empty once the branch is merged.
It also writes the status line, since the pass now waits on Frank and
framer-run's status step won't run until he answers.

```bash shown
date +%s > "$ROOT/.framer/logs/gate-$ID.start"; echo <depth> > "$ROOT/.framer/logs/gate-$ID.depth"; git -C "$ROOT" diff --numstat "main...$BR" | awk '{s+=$1+$2} END {print s+0}' > "$ROOT/.framer/logs/gate-$ID.lines"; bash "$ROOT/.claude/skills/framer-run/framer.sh" status "awaiting read $ID" >/dev/null
```

While Frank reads, pre-check the other beads awaiting read in the
background, so each read after this one starts ready. It returns at once.

```bash precheck-next
bash "$ROOT/.claude/skills/framer-run/framer.sh" precheck
```

A stake is Frank's only when he typed it in `.framer/stakes.md`. Quote it
as `stake <n>: <his words>`. A risk area from recon is a guess, so call it
`recon's area <n> [claude]`, never `your stake` (testFramer-own.168). When
your message names a stake, write it to `gate-$ID.turn` first and check it.
Fix each line it prints before you send.

```bash stake-check
python3 "$ROOT/.claude/skills/framer-gate/provenance.py" stakes --framer "$ROOT/.framer" "$ROOT/.framer/logs/gate-$ID.turn"
```

Ask Frank: `accept, rework <why>, drop <why> or ask <question>?` Then wait.
Offer one bead at a time, and only the words in the contract's table.
Never offer a batch, such as `accept all five`, or a word the table lacks.

### Answer

An answer from the page comes as an `inbox <id> <target> <command>` line.
Before you act on a gate word from it (`accept`, `rework`, `drop`, `diff`,
`lines`, `ask`), check its target against the bead under read, with the
target in place of `<target>`. The page names the bead it showed, and the
session may have shown another since. In run auto-scala-1 a bare accept
merged a rework Frank hadn't read (testFramer-own.230).

```bash answer-check
bash "$ROOT/.claude/skills/framer-run/framer.sh" answer-check <target> "$ID"
```

On `ok:`, act on the word as below. On `refused:`, act on nothing. Give
the line it printed as the page command's reply with framer-run's
inbox-done line, then wait for his next answer. A typed answer needs no
check. It answers the question just above it in the terminal, and the gate
shows one bead at a time.

On `diff`, paste the whole diff as at `full` and write `full` to
`gate-$ID.depth`. On `lines`, show the key lines and write `brief-lines`,
unless the depth is already `full`. Ask again and wait.

On `ask`, answer from the diff, the bead and its notes, or say the answer
isn't there. Ask again and wait. The clock keeps running.

On `accept`, `rework` or `drop`, record the read first. `read_seconds` adds up
over every pass on the bead. `read_depth` is what Frank saw on this pass.

```
S=$(( $(bd show "$ID" --json | jq -r '.[0].metadata.read_seconds // 0') + $(date +%s) - $(cat "$ROOT/.framer/logs/gate-$ID.start") )); bd update "$ID" --set-metadata read_seconds=$S --set-metadata read_lines=$(cat "$ROOT/.framer/logs/gate-$ID.lines") --set-metadata read_depth=$(cat "$ROOT/.framer/logs/gate-$ID.depth")
```

**rework <why>**: the bead goes back to ready, and its next worker reuses the worktree.

```
rm -f "$ROOT/.framer/logs/gate-$ID.accepted"; bd update "$ID" --remove-label awaiting-read --add-label rework --status open --append-notes "[frank] rework: <why>"
```

**drop <why>**: then tell Frank which beads can't start now (`bd show "$ID"`, under BLOCKS).

```
rm -f "$ROOT/.framer/logs/gate-$ID.accepted"; bd update "$ID" --remove-label awaiting-read --status deferred --append-notes "[frank] dropped: <why>"; git -C "$ROOT" worktree remove --force "$WT"; git -C "$ROOT" branch -D "$BR"
```

**accept**: mark it accepted, so a gate that returns while its suite runs
comes back to merge it. Then go to step 6.

```bash accepted
date +%s > "$ROOT/.framer/logs/gate-$ID.accepted"
```

## 6. Merge

1. On a live `accept`, if `gate-$ID.outside` holds a path, tell Frank it's outside `Files:` and treat his answer as `ask`. An auto route never has one.
2. Bring main into the worktree. On a conflict, abort and treat it as `rework conflict with main`.

   ```bash merge-main
   git -C "$WT" merge --no-edit main || { git -C "$WT" merge --abort; echo "CONFLICT: rework conflict with main"; }
   ```

3. Run the suite in the worktree. `harness/run` leaves out the SUT tests in `$ROOT/.framer/slow.txt` and `deselect.txt`, so a slow test never runs in a gate. `run-log.sh` keeps the whole output in `$ROOT/.framer/logs/$ID-gate.log`, or `$ID-gate.2.log` and on for a later pass, and prints the last 30 lines numbered. If it fails, treat it as `rework` with the failing layer, its message and the log line, as `rework harness/<layer> failed "<message>", log .framer/logs/<id>-gate.log:<line>`. Any failure message you quote cites its log the same way. Never delete a log.

   ```bash gate-suite
   bash "$ROOT/.claude/skills/framer-work/run-log.sh" "$ID-gate" -- env FRAMER_BEAD="$ID" "$WT/harness/run"
   ```

   Items 2 and 3 run through `precheck.sh`, in the background. Run only
   the `precheck-suite` snippet. When a pre-check ran merge-main, then
   gate-suite unless the conflict line showed, on this main and this
   branch, it prints that result with `suite=<exit>` last. Act on it as
   items 2 and 3 say. Otherwise another merge on main made it stale, so it
   starts both in the background under the suite lock and exits 3. Say
   `T+mm <id> suite running` and return to framer-run. A live accept stays
   accepted, and `ready` takes the bead back once its suite is done.
   A test-only bead's suite stands while main gains only other test files
   with other names, so it doesn't run again. On `<id> is merging in a
   batch` (exit 3), a batch took the bead first. Say `T+mm <id> merging in
   a batch` and return to framer-run. Its `batched` line comes later.

   ```bash precheck-suite
   bash "$ROOT/.claude/skills/framer-gate/precheck.sh" suite "$ROOT" "$ID" --no-wait
   ```

4. Merge into main. `framer.sh merge` refuses at CHECK_STOP, or once wrap's park marked the stop, under the same lock (testFramer-own.167). In run 9 the gate merged a bead after wrap had deferred it. On `not merged, stop reached`, the bead is already deferred with that note and its worktree kept. Tell Frank `T+mm <id> not merged, stop reached` and return to framer-run. Skip step 7. On `already merged` (exit 4), a batch merged and closed it. Skip step 7 and return to framer-run.

   ```bash merge
   bash "$ROOT/.claude/skills/framer-run/framer.sh" merge "$ID" "$BR"
   ```

## 7. Close

1. Append the evidence's `Proposed:` entries, as written, to `$ROOT/.framer/expectations.md`.
2. Close the bead. The reason names the merge, the suite result from step 6 and its log. It appends the `auto` or `live` event to `.framer/gate-log.md` with every passing check and the brief, then writes the status line, so the merged count in the viewer moves with each merge.

   ```bash close
   SHA=$(git -C "$ROOT" log main --merges -F --grep="Merge $ID: " --format=%h -1); bd update "$ID" --remove-label awaiting-read --set-metadata merged_minute=$T; bd close "$ID" --reason "merged $SHA, <suite result>, log <gate log path>" --suggest-next; D=$(cat "$ROOT/.framer/logs/gate-$ID.depth" 2>/dev/null || echo full); EV=live; if [ "$D" = auto ]; then EV=auto; fi; G=$(bash "$ROOT/.claude/skills/framer-work/run-log.sh" --latest "$ID-gate" || echo "$ROOT/.framer/logs/$ID-gate.log"); bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" "$EV" --framer "$ROOT/.framer" --id "$ID" --t "$T" --sha "${SHA:-none}" --title "$(bd show "$ID" --json | jq -r '.[0].title')" --suite "$G" --depth "$D"; bash "$ROOT/.claude/skills/framer-run/framer.sh" status "merged $ID" >/dev/null
   ```

3. Start the work that follows a merge, in the background (testFramer-own.150, .149): Explore's refresh, the incremental mutation and trace run (`mutinc.sh`), and the pre-check of the next bead awaiting read. It returns at once. If it prints an `inc-setup:` line, start framer-recon-mutation with the Agent tool and `run_in_background`, with the prompt `ROOT=<root>` and `PHASE=inc-setup`. Never wait for it.

   ```bash post-merge
   bash "$ROOT/.claude/skills/framer-run/framer.sh" post-merge "$ID"
   ```

4. After an auto-merged capability, start its Ask summary in the background. `ask.py explain` writes `.framer/explain/<id>.md` once, and BUILD's queue row and the page banner show it. It returns at once. Skip it for a test or a live merge.

   ```bash explain
   if [ "$(cat "$ROOT/.framer/logs/gate-$ID.depth" 2>/dev/null)" = auto ] && bd show "$ID" --json | jq -e '.[0].labels // [] | index("capability")' >/dev/null; then setsid nohup python3 "$ROOT/.claude/skills/framer-run/ask.py" explain "$ROOT" "$ID" >> "$ROOT/.framer/logs/explain.log" 2>&1 < /dev/null & echo "explain $ID: started, log .framer/logs/explain.log"; fi
   ```

5. If the `isolation` pick is `per-worktree`, stop the bead's stack with the lifecycle capability's stop command.
6. Remove the worktree and branch. Untracked files left there are build output, such as `__pycache__/`, since the branch is in main. A tracked file changed after the commit is work main doesn't have, so it stops and says so.

   ```bash remove-worktree
   if [ -n "$(git -C "$WT" status --porcelain --untracked-files=no)" ]; then echo "$WT has changed tracked files, kept"; else git -C "$ROOT" worktree remove --force "$WT" && git -C "$ROOT" branch -d "$BR"; fi; rm -f "$ROOT/.framer/logs/gate-$ID.start" "$ROOT/.framer/logs/gate-$ID.lines" "$ROOT/.framer/logs/gate-$ID.depth" "$ROOT/.framer/logs/gate-$ID.accepted"
   ```

7. Tell Frank in one line: `T+mm merged <id> <sha>, <suite result>. Ready now: <ids>`. The ids come from `--suggest-next`. After an auto merge say `T+mm auto-merged <id> <sha>, <suite result>. Queue: <n> unread. Ready now: <ids>`, with `<n>` from `gate-log.sh queue`. For a capability say `auto-merged capability <id>`, first in the queue.

Return to framer-run. It dispatches what the merge made ready first. The
post-merge step already started the scripted docs render, which puts the
bead's rows in `.framer/BUILD.md`, its read queue among them, and its id in
`.framer/guide.md` and `.framer/questions.md` within seconds. The docs
agent writes the prose after. Step 1 shows no bead while a merge older than
`DOCS_LAG` is missing from them.

## 8. Read queue

The read queue never blocks a merge. It lists each auto-merged
capability, then each auto-merged test, each in merge order.
`gate-log.sh queue` prints it with each bead unread or read and its kind.
Frank has two words for a merged bead. Both run only when `bd show <id>`
says closed. On an unmerged bead, `read <id>` takes it now at step 1 and
`rework <id> <why>` acts as the live answer `rework <why>`.

`read <id>`: show its gate view, then mark it read. For a capability,
lead with its summary from `.framer/explain/<id>.md` (or say it's pending),
under `Explain this capability:`. The diff follows on `diff`. Put in your
message the bead's entry from `.framer/gate-log.md`, the brief whole, the key lines
from `logs/gate-<id>.brief` and the merge's diffstat
(`git -C "$ROOT" diff --stat "$SHA^1" "$SHA"`, where `$SHA` is the merge
from step 2's command). On `diff`, paste `git -C "$ROOT" diff "$SHA^1" "$SHA"`
whole. Then log it and end with `Say "rework <id> <why>" to open a fix bead.`

```bash read-merged
bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" read --framer "$ROOT/.framer" --id "$ID" --t "$T"; bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" queue --framer "$ROOT/.framer"
```

`rework <id> <why>`: open a fix bead linked to the original. It never
reverts main, so the original's tests stay until the fix merges over them.
The fix bead is `<id>-fix`, then `<id>-fix2`, with the original's kind and
layer labels, priority, Files and description. Fill in `<why>` with his
words.

```bash rework-merged
WHY=$(cat <<'EOF'
<why>
EOF
)
N=''; while bd show "$ID-fix$N" >/dev/null 2>&1; do N=$(( ${N:-1} + 1 )); done; FIX="$ID-fix$N"; mkdir -p "$ROOT/.framer/beads"; bd show "$ID" --json | jq --arg fix "$FIX" --arg orig "$ID" --arg why "$WHY" '{nodes: [{key: "fix", id: $fix, title: ("Fix: " + .[0].title), labels: [(.[0].labels // [])[] | select(. as $l | ["awaiting-read", "rework", "concern", "pulled", "reserve"] | index($l) | not)], priority: .[0].priority, description: (.[0].description + "\n\nFix after merge of " + $orig + ": " + $why)}], edges: [{from_key: "fix", to_id: "framer-run", type: "parent-child"}, {from_key: "fix", to_id: $orig, type: "discovered-from"}]}' > "$ROOT/.framer/beads/$FIX.json"; bd create --graph "$ROOT/.framer/beads/$FIX.json" >/dev/null && bd update "$FIX" --set-metadata rework_of="$ID" >/dev/null && bd update "$ID" --append-notes "[frank] rework after merge: $WHY" >/dev/null && bash "$ROOT/.claude/skills/framer-gate/gate-log.sh" rework --framer "$ROOT/.framer" --id "$ID" --t "$T" --fix "$FIX" --why "$WHY" && echo "$FIX"
```

Tell Frank in one line: `T+mm opened <fix> for <id>: <why>. Main keeps <id> until it merges.`
framer-run dispatches the fix bead like any test. Its route counts the
original's reworks, so a second rework of the same bead goes to Frank live.

## Unread cap

`UNREAD_CAP` holds nothing since capabilities auto-merge on their checks
(.170). The status line still shows the count of capabilities being
written or awaiting read. framer-run starts a worker only while fewer than
`WORKER_CAP` beads are being written. Never start a worker from the gate.
"Cap <n>" from Frank appends `UNREAD_CAP=<n>` to `$ROOT/.framer/run.env`.

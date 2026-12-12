#!/usr/bin/env bats
# Wording checks for bead .88. On procrastinate the tests lane called 10 CLI
# failures and 47 migration errors "the environment" and moved on. The rig
# built that environment, so recon fixes those and reruns.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

holds() {
  grep -qiE "$2" "$REPO/$1" && return 0
  tr '\n' ' ' < "$REPO/$1" | tr -s ' ' | grep -qiE "$2" || { echo "$1 lacks: $2"; return 1; }
}

@test "tests lane classifies each failure as rig, sut-config or real" {
  holds agents/framer-recon-tests.md '\| rig \|'
  holds agents/framer-recon-tests.md '\| sut-config \|'
  holds agents/framer-recon-tests.md '\| real \|'
  holds agents/framer-recon-tests.md 'Fixed: <n> by <how>'
  holds agents/framer-recon-tests.md 'never a class'
  ! grep -qE 'needs a service, a real bug, or the environment' "$REPO/agents/framer-recon-tests.md"
}

@test "tests lane runs the CI command with sut-env.sh after READY" {
  holds agents/framer-recon-tests.md 'way the SUT.s CI runs it'
  holds agents/framer-recon-tests.md 'sut-env\.sh "\$ROOT"'
  holds agents/framer-recon-tests.md 'until bash "\$R" "\$F"'
  holds agents/framer-recon-coverage.md 'sut-env\.sh "\$ROOT"'
}

# testFramer-own.95: every lane that runs the SUT's tests goes through one
# lock, waits on ready.sh rather than a bare READY: line, and coverage
# classes from its own full run.
@test "every suite run goes through suite-lock.sh" {
  holds agents/framer-recon-tests.md 'suite-lock\.sh "\$ROOT" tests -- timeout'
  holds agents/framer-recon-coverage.md 'suite-lock\.sh "\$ROOT" coverage -- timeout'
  holds agents/framer-recon-mutation.md 'suite-lock\.sh" "\$ROOT" mutation --wait'
}

@test "mutation finds its baseline failures in one call, through deselect-loop.sh" {
  holds agents/framer-recon-mutation.md 'deselect-loop\.sh" "\$L/deselect\.txt"'
  holds agents/framer-recon-mutation.md 'leave\s+`--maxfail` and deselect flags out'
  holds agents/framer-recon-mutation.md 'failed to collect stats\|Failed to\s+run clean test'
}

@test "the stand-up starts READY as pending, and coverage waits on ready.sh" {
  holds agents/framer-recon-standup.md '^READY: pending \|'
  holds agents/framer-recon-standup.md 'Never write `none` as a placeholder'
  holds agents/framer-recon-coverage.md 'ready\.sh'
  holds agents/framer-recon-standup.md "Never run the SUT's tests"
}

@test "coverage classes from its own run, with the degraded-run guard" {
  holds agents/framer-recon-coverage.md 'maturity\.sh --expect <tests lane ran> --errors <rig errors>'
  holds agents/framer-recon-coverage.md 'Never class it from the numbers'
  holds agents/framer-recon-tests.md '^   `Ran: <passed \+ failed>'
  holds skills/framer-recon/report.md 'unknown, degraded run'
  holds skills/framer-recon/SKILL.md 'rerun the coverage lane after it'
}

@test "stand-up writes READY after its services answer, and test.env" {
  holds agents/framer-recon-standup.md '^READY: '
  holds agents/framer-recon-standup.md 'pg_isready'
  holds agents/framer-recon-standup.md '.framer/test.env'
}

@test "report EXISTING carries the fixed count and never blames the environment" {
  holds skills/framer-recon/report.md '<n> fixed by <how>'
  holds skills/framer-recon/report.md 'Never write "environment"'
}

# testFramer-d72. On Rehearsal 1 a test failed on a package the SUT's CI
# installs by hand. The lane called it sut-config, fixed nothing, and no
# pick asked Frank about it.
@test "a package the CI installs by hand is a rig cause, installed and recorded" {
  holds agents/framer-recon-tests.md '\| rig \|[^|]*a package the SUT.s CI installs by hand'
  holds agents/framer-recon-tests.md '^INSTALL: <command> \(<CI file>:<line>\)'
  holds agents/framer-recon-tests.md 'never by editing `sut/`'
  holds agents/framer-recon-coverage.md 'INSTALL:'
  holds agents/framer-recon-mutation.md 'INSTALL:'
}

# Rehearsal 1 re-run: nuitka compiled, then its onefile binary died on
# libz.so.1. CI's ubuntu-latest ships zlib, and NixOS keeps libraries off
# the loader path. What the CI runner's OS provides is the rig's to supply.
@test "what the CI runner's OS provides is rig, added through devbox and the loader path" {
  holds agents/framer-recon-tests.md '\| rig \|[^|]*anything the CI runner.s OS or image provides'
  holds agents/framer-recon-tests.md 'devbox add zlib'
  holds agents/framer-recon-tests.md 'LD_LIBRARY_PATH="\$FRAMER_ROOT/\.devbox/nix/profile/default/lib'
  holds agents/framer-recon-tests.md '\| sut-config \|[^|]*only what can.t be installed'
  holds docs/design/skills.md "anything the CI runner's OS or image provides"
  holds docs/manual.md "the CI runner's OS"
}

@test "no rig text keeps a compiler or system library as sut-config" {
  run grep -rniE --exclude='*.bats' 'no C compiler|such as a C compiler|piece the run lacks' \
    "$REPO/agents" "$REPO/skills" "$REPO/docs" "$REPO/templates" "$REPO/PLAN_B.md" "$REPO/fixtures/ANSWERS-ci.md"
  [ "$status" -eq 1 ]
}

@test "every failure left after the fix rounds becomes a fail- pick" {
  holds agents/framer-recon-tests.md '^FAILED: <test id> \| <class> \| <cause> \| <option>, <option> \(rec <option>\)'
  holds skills/framer-recon/report.md 'fail-<test>'
  holds skills/framer-recon/report.md 'Test: <test id>'
  holds skills/framer-recon/SKILL.md 'FAILED'
  holds templates/framer/picks.md 'fail-<test>'
  holds docs/design/skills.md 'fail-<test>'
  holds docs/manual.md 'fail-'
}

@test "a deselect pick reaches every later suite run through sut-env.sh" {
  holds skills/framer-recon/sut-env.sh 'deselect\.txt'
  holds agents/framer-recon-tests.md '.framer/deselect.txt'
  holds agents/framer-recon-coverage.md '.framer/deselect.txt'
  holds agents/framer-recon-mutation.md '.framer/deselect.txt'
  holds skills/framer-run/SKILL.md 'fail-'
}

@test "the suite's RECON row reads Risk when only sut-config failures are left" {
  holds skills/framer-run/docs.md 'Risk when every failure left is `sut-config`'
  ! grep -qE '^  - ' "$REPO/skills/framer-run/docs.md"
}

# testFramer-own.102. Rehearsal 1 run 4 ran the suite 5 times. Two fix
# rounds each ran the whole 140 s suite to check one test, and coverage ran
# it a third time.
@test "a fix round reruns only the failing tests, then one full run counts" {
  holds agents/framer-recon-tests.md 'Each fix round reruns only the failing tests'
  holds agents/framer-recon-tests.md 'Stop after three rounds'
  holds agents/framer-recon-tests.md 'run the whole suite once as the final count'
  holds agents/framer-recon-tests.md "Don't run the whole suite between rounds"
  holds agents/framer-recon-tests.md '`Ran:` comes from the final full run'
  holds agents/framer-recon-tests.md 'tests-run-<n>\.log'
  holds agents/framer-recon-tests.md 'Run: <n> \| full or <test ids> \| exit <code> \| <seconds>s'
  holds agents/framer-recon-tests.md 'rerun only that test'
  ! grep -qE 'Rerun the failing tests, then the whole suite once' "$REPO/agents/framer-recon-tests.md"
  ! grep -qE 'logs/tests-run\.log' "$REPO/agents/framer-recon-tests.md"
}

@test "the tests lane's full runs carry coverage, and coverage then runs no suite" {
  holds agents/framer-recon-coverage.md '^RUN: <coverage command> \| none <why>'
  holds agents/framer-recon-tests.md '`RUN:` line from `recon/coverage\.md`'
  holds agents/framer-recon-tests.md 'Coverage: <report> from run <n>'
  holds agents/framer-recon-coverage.md 'Coverage: <report> from run <n>'
  holds agents/framer-recon-coverage.md "that run is yours. Don't run a suite"
  holds agents/framer-recon-tests.md 'Command: <test command>'
  holds agents/framer-recon-tests.md 'The coverage lane builds its `RUN:` line from it'
  holds agents/framer-recon-coverage.md 'tests lane.s `Command:` line with the configured method'
  holds agents/framer-recon-tests.md 'without coverage'
  holds agents/framer-recon-tests.md 'Never run the whole suite again only to add\s+coverage'
  holds skills/framer-recon/SKILL.md 'runs no suite of its own'
  holds docs/design/skills.md 'only the failing tests'
  holds docs/design/skills.md 'RUN:'
  holds docs/manual.md 'only the failing tests'
}

# testFramer-own.118. Run 7's after phase deselected a harness test with no
# reason, its LINE kept the before numbers, and it said "blind to
# subprocess tests" while the mutsub hook had loaded.
@test "mutation after phase: reasons for deselects, a fresh LINE, hook wording" {
  holds agents/framer-recon-mutation.md 'deselect-why\.txt'
  holds agents/framer-recon-mutation.md 'hook loaded, <n> child hits'
  holds agents/framer-recon-mutation.md 'child-hits\.txt'
  holds agents/framer-recon-mutation.md 'never from `hits\.txt`'
  holds agents/framer-recon-mutation.md 'Rewrite `LINE:` with the after numbers'
  holds agents/framer-recon-mutation.md 'MUTATION: <k>/<n> killed \(<s>%\) after the harness, <k0>/<n> before'
  holds agents/framer-recon-mutation.md 'FRAMER_SUT'
  holds templates/harness/README.md 'through `\$FRAMER_SUT`, never a path relative to the test file'
}

# testFramer-own.125. The .118 and .119 rules reach the worker, the python
# profile and report.md's example brief.
@test "workers find SUT files through FRAMER_SUT, and current claims quote a run" {
  awk '/^## intent-doc-4/{p=1} p&&/^Pick:/{exit} p' "$REPO/skills/framer-recon/report.md" | grep -q '^Evidence: ran `'
  awk '/^## intent-doc-4/{p=1} p&&/^Pick:/{exit} p' "$REPO/skills/framer-recon/report.md" | grep -q '^If code: .*-a -i'
  holds skills/framer-work/SKILL.md 'through `\$FRAMER_SUT`, never `parents\[\]`'
  holds profiles/python.md 'through `\$FRAMER_SUT`, never `Path\(__file__\)\.parents\[\]`'
  holds skills/framer-work/SKILL.md 'A `char` entry under `Proposed:` quotes one run on a `Ran:` line'
}

# ts-smoke-2 (2026-12-12): StrykerJS's verb keeps each --tests set's
# statuses apart. INC_RESULTS named no set, read the empty sut one, and
# every per-merge job ran its mutants and counted none (testFramer-2fw.13).
@test "StrykerJS's per-merge and after results name the harness set their runs used" {
  holds agents/framer-recon-mutation.md "INC_RESULTS='\"\\\$ROOT/\.framer/scripts/mutate\" \"\\\$ROOT/\.framer/logs/mutation/inc/work\" --tests harness --results'"
  holds agents/framer-recon-mutation.md 'Its results, `mutate <copy> --tests harness --results`'
  ! grep -qE "^INC_RESULTS='\"\\\$ROOT/\.framer/scripts/mutate\" [^ ]+ --results'" "$REPO/agents/framer-recon-mutation.md"
}

# java-smoke-2 (2026-12-12): the written PIT mutate found harness tests only
# under harness/<layer>/src/test/java, but the harness lays them flat, so
# every kill check read not measured (testFramer-2fw.14).
@test "a written JVM mutate takes a test's class from its package line, wherever the harness lays it" {
  holds agents/framer-recon-mutation.md 'each its package line and file name'
  holds agents/framer-recon-mutation.md 'never find it by a path pattern'
  holds agents/framer-recon-mutation.md 'a copy of one SUT test at `harness/unit/<Name>Test\.java`'
  holds skills/framer-verbs/VERBS.md 'class is its package line and its file name, not its path'
  ! grep -q 'harness/unit/src/test/java/a/BTest.java' "$REPO/skills/framer-verbs/VERBS.md"
}

# java-smoke-2 (2026-12-12): the written judge read killingTests' child
# elements, found none, and called every kill survived. Its proof used a
# survived id, so it couldn't tell (testFramer-2fw.14).
@test "a written PIT judge reads killingTests' text, and the mutate proof wants an id read killed" {
  holds agents/framer-recon-mutation.md "the element's text, the tests joined by \`\|\`, not child elements"
  holds agents/framer-recon-mutation.md 'Pick an id the suite kills, so the proof wants `killed`'
}

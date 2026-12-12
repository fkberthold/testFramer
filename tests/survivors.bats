#!/usr/bin/env bats
# Survivor beads (testFramer-own.122): when the reserve runs dry with time
# left, framer.sh turns surviving mutants into reserve beads and pulls them,
# accepts wording-only and likely-equivalent ones, and the gate's kill check
# runs each bead's mutant against its new test.

bats_require_minimum_version 1.5.0

setup_file() {
  local root base
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR isolate_home
  BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR make_fixture_sut
  base="$BATS_FILE_TMPDIR/base"
  "$root/setup_framer.sh" "$base" "$BATS_FILE_TMPDIR/fixture" >/dev/null 2>&1
  mkdir -p "$base/.claude/skills"
  cp -R "$root/skills/framer-run" "$root/skills/framer-plan" "$root/skills/framer-gate" "$root/skills/framer-recon" "$base/.claude/skills/"
  cp "$root/templates/framer/run.env" "$root/templates/framer/stakes.md" "$root/templates/framer/expectations.md" "$base/.framer/"
  printf 'wt/\nlogs/\nrun.env\nstatus\n' >> "$base/.framer/.gitignore"
  # A Python module with a guard that picks between two logs, a compare,
  # and a message no doc gives. The README gives the warning's advice.
  mkdir -p "$base/sut/app" "$base/harness/component" "$base/.framer/gain" "$base/.framer/recon"
  cat > "$base/sut/app/contacts.py" <<'PY'
import logging
logger = logging.getLogger(__name__)


def enrich(contacts, vcards=None):
    if not contacts:
        if vcards is not None:
            logger.info("Enriching contacts from the vCard file")
        else:
            logger.warning("No contacts found, consider using --enrich-from-vcards")
        return False
    return len(contacts) > 2
PY
  cat > "$base/sut/app/util.py" <<'PY'
def clip(n):
    if n > 10:
        print("clipping the value down")
        return 10
    return n
PY
  printf '# Tool\n\nWhen the export finds no contacts, consider using --enrich-from-vcards to add names.\n' > "$base/sut/README.md"
  printf 'def test_seed():\n    """Driver: stake 1\n    Proves: x\n    Oracle: doc-1\n    Kind: spec\n    """\n    assert True\n' > "$base/harness/component/test_seed.py"
  printf 'STATUS: done\nRISK: sut/app/contacts.py\n---\n' > "$base/.framer/recon/stakes.md"
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/app/util.py\t3\t1\t9\t1\t2026-01-01\n2\tsut/app/contacts.py\t1\t1\t4\t1\t2026-01-01\n' > "$base/.framer/recon/hotspots.tsv"
  cat >> "$base/.framer/expectations.md" <<'EOF'

### doc-1 (rank 2) [claude]
Claim: the tool counts more than 2 contacts as a group.
Source: sut/README.md:1
Layer: component
Area: sut/app/contacts.py
Confidence: low, a stand-in for the fixture
EOF
  git -C "$base" add -f .claude .framer sut harness
  git -C "$base" commit -qm "install rig"
  export HOME XDG_CONFIG_HOME GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  export BASE=$base SKILLS="$root/skills"
}

setup() {
  W="$BATS_TEST_TMPDIR/work"
  cp -a "$BASE" "$W"
  cd "$W" || return 1
}

fr() { bash "$W/.claude/skills/framer-run/framer.sh" "$@"; }
ago() { echo $(( $(date +%s) - $1 * 60 - 20 )); }
envset() { echo "$1=$2" >> .framer/run.env; }
status_of() { bd show "$1" --json </dev/null | jq -r '.[0].status'; }
desc_of() { bd show "$1" --json </dev/null | jq -r '.[0].description'; }

# Survivors as mutants.sh triage writes them: a behavior survivor in the
# hotspot util.py, a documented message and a behavior one in the risk
# module, a wording-only one and a likely-equivalent one.
survivors() {
  cat > .framer/gain/survivors-before.tsv <<'EOF'
# id	file	line	change	class	equivalent	why
app.util.x_clip__mutmut_1	sut/app/util.py	2	> -> >=	behavior	no	boundary change the tests run but don't check
app.contacts.x_enrich__mutmut_10	sut/app/contacts.py	7	is not -> is	documented-message	no	changes a message the docs give at sut/README.md:3
app.contacts.x_enrich__mutmut_12	sut/app/contacts.py	12	> -> >=	behavior	no	boundary change the tests run but don't check
app.util.x_clip__mutmut_3	sut/app/util.py	3	"clipping the value down" -> "XXclipping the value downXX"	wording-only	no	changes only report text the docs don't give
app.contacts.x_enrich__mutmut_2	sut/app/contacts.py	8	"utf-8" -> "UTF-8"	behavior	likely	codec names ignore case, utf-8 and UTF-8 name one codec
EOF
}

# The run with go: the epic and framer-cap-entry merged, the one planned
# test merged, clock at T+$1. Nothing is ready, and the reserve is empty.
dry() {
  printf 'STATUS: final 9/9 lanes 14:12\n' > .framer/report.md
  printf '## cut\nQ: which layers?\nOptions: component\nRec: component [claude]\nPick: component [frank]\n' > .framer/picks.md
  envset BUILD_START "$(ago "$1")"
  cat > .framer/plan.json <<'EOF'
{"nodes": [
  {"key": "run", "id": "framer-run", "title": "Run", "type": "epic", "priority": 2, "description": "run"},
  {"key": "entry", "id": "framer-cap-entry", "title": "Capability: entry", "labels": ["capability"], "priority": 1, "description": "x\n\nFiles: harness/run"},
  {"key": "seed", "id": "framer-component-seed", "title": "Component seed", "labels": ["test", "layer:component"], "priority": 0, "description": "x\n\nFiles: harness/component/test_seed.py"},
  {"key": "open", "id": "framer-component-open", "title": "Component open", "labels": ["test", "layer:component"], "priority": 2, "status": "deferred", "description": "Skipped. x\n\nFiles: harness/component/test_survivor_util_clip_1.py"}],
 "edges": [
  {"from_key": "entry", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "run", "type": "parent-child"},
  {"from_key": "open", "to_key": "run", "type": "parent-child"},
  {"from_key": "seed", "to_key": "entry", "type": "blocks"}]}
EOF
  bd create --graph .framer/plan.json >/dev/null </dev/null
  bd close framer-cap-entry framer-component-seed --force --reason x >/dev/null </dev/null
  envset PLAN_GO "$(date +%s)"
}

@test "survivors: a dry reserve with time left turns survivors into reserve beads and pulls them" {
  survivors
  dry 10
  run fr dispatch
  [ "$status" -eq 0 ]
  ids=$(grep '^framer-' <<<"$output")
  # Risk module first, then the hotspot's, two a refill. The documented
  # message sits in enrich too, so it waits for enrich's bead to close.
  [ "$ids" = "$(printf 'framer-component-surv-contacts-enrich-12\nframer-component-surv-util-clip-1')" ]
  [ "$(status_of framer-component-surv-contacts-enrich-12)" = in_progress ]
  [ "$(bd show framer-component-surv-contacts-enrich-12 --json </dev/null | jq -r '.[0].labels | sort | join(",")')" = "layer:component,pulled,survivor,test" ]
  bd close framer-component-surv-contacts-enrich-12 --force --reason x >/dev/null </dev/null
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-component-surv-contacts-enrich-10 ]
  run desc_of framer-component-surv-contacts-enrich-10
  [[ $output == *"Driver: survivor app.contacts.x_enrich__mutmut_10"* ]]
  [[ $output == *"Kind: spec"* ]]
  [[ $output == *"Files: harness/component/test_survivor_contacts_enrich_10.py"* ]]
  [[ $output == *"Proof: apply mutant app.contacts.x_enrich__mutmut_10 (sut/app/contacts.py:7, is not -> is)"* ]]
  [[ $output == *'the message "No contacts found, consider using --enrich-from-vcards" at sut/app/contacts.py:10'* ]]
  # The doc behind the message had no entry, so a doc entry cites it and the line.
  oracle=$(sed -n 's/^Oracle: //p' <<<"$output")
  [ "$oracle" = doc-2 ]
  grep -qF 'Message: sut/app/contacts.py:10 logging warning "No contacts found, consider using --enrich-from-vcards"' .framer/expectations.md
  grep -q '^Source: sut/README.md:3$' .framer/expectations.md
  # A behavior survivor no entry backs gets a char entry and Kind characterization.
  run desc_of framer-component-surv-contacts-enrich-12
  [[ $output == *"Kind: characterization"* ]]
  [[ $output == *"Oracle: char-1"* ]]
  grep -q '^### char-1 (rank 4) \[claude\]$' .framer/expectations.md
  run cat .framer/reserve.log
  [[ ${lines[0]} == "from survivor app.contacts.x_enrich__mutmut_12: what sut/app/contacts.py:12 \`return len(contacts) > 2\` decides" ]]
  [[ ${lines[1]} == "from survivor app.util.x_clip__mutmut_1: "* ]]
  [[ ${lines[2]} == "pulled in Survivor (characterization): contacts.py:12 > -> >= at T+10, estimate 10 min, 1 left" ]]
  grep -q '^from survivor app.contacts.x_enrich__mutmut_10: the message' .framer/reserve.log
}

@test "survivors: wording-only and likely-equivalent survivors are accepted with their reason and never become beads" {
  survivors
  dry 10
  fr dispatch >/dev/null 2>&1
  envset WORKER_CAP 9
  fr dispatch >/dev/null 2>&1
  run cat .framer/gain/survivors-accepted.tsv
  [[ $output == *$'app.util.x_clip__mutmut_3\tsut/app/util.py\t3\t'*$'\twording-only\twording-only: changes only report text the docs don\'t give'* ]]
  [[ $output == *$'app.contacts.x_enrich__mutmut_2\t'*$'\tlikely equivalent: codec names ignore case'* ]]
  run bd list --all --label survivor --limit 0 --json </dev/null
  [[ $output != *"x_clip__mutmut_3"* ]]
  [[ $output != *"x_enrich__mutmut_2"* ]]
  [[ $output == *"x_clip__mutmut_1"* ]]
}

@test "survivors: each draft passes check-plan, and its Files dodge a bead not closed" {
  survivors
  dry 10
  envset WORKER_CAP 9
  envset SURVIVOR_BATCH 3
  fr dispatch >/dev/null 2>&1
  g=.framer/beads/survivors/T10/graph.json
  run bash .claude/skills/framer-plan/check-plan.sh "$g" "$(dirname "$g")/expectations.md"
  [ "$status" -eq 0 ]
  [[ $output == "ok: 2 nodes, 0 capability, 0 test, 2 reserve"* ]]
  # The deferred bead owns test_survivor_util_clip_1.py, so the draft takes another name.
  run desc_of framer-component-surv-util-clip-1
  [[ $output == *"Files: harness/component/test_survivor_util_clip_1_2.py"* ]]
}

@test "survivors: no bead is made when it wouldn't finish before CHECK_STOP, and the stage goes to wrap" {
  survivors
  dry 64
  [ "$(fr stage)" = wrap ]
  run fr dispatch
  [ -z "$(grep '^framer-' <<<"$output")" ]
  [ -z "$(bd list --all --label survivor --json </dev/null | jq -r '.[].id')" ]
}

@test "survivors: the stage stays build while a survivor bead would fit, and hold stops it" {
  survivors
  dry 10
  [ "$(fr stage)" = build ]
  fr hold >/dev/null
  [ "$(fr stage)" = wrap ]
  run fr dispatch
  [ -z "$(grep '^framer-' <<<"$output")" ]
}

@test "survivors: a survivor a merged bead's kill check killed, or one a bead names, is skipped" {
  survivors
  dry 10
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\napp.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\tframer-component-seed\tharness.component.test_seed::test_seed\t8\tkilled\n' > .framer/gain/survivor-kills.tsv
  envset WORKER_CAP 1
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-component-surv-contacts-enrich-10 ]
  bd close framer-component-surv-contacts-enrich-10 --force --reason x >/dev/null </dev/null
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-component-surv-util-clip-1 ]
}

@test "survivors: a survivor bead not ready yet keeps the reserve from running dry, so no second refill" {
  survivors
  dry 10
  bd reopen framer-cap-entry >/dev/null </dev/null
  bd update framer-cap-entry --claim >/dev/null </dev/null
  fr dispatch >/dev/null 2>&1
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
  [ "$(fr stage)" = build ]
}

# testFramer-own.162: run 9 made one bead a mutant, and 18 waited for a read
# at once. A bead holds a function's candidates that one entry backs.
@test "survivors: survivors in one function make one bead, and its brief keeps log text out" {
  survivors
  printf 'app.contacts.x_enrich__mutmut_13\tsut/app/contacts.py\t12\t2 -> 3\tbehavior\tno\tarith change the tests run but don\x27t check\n' >> .framer/gain/survivors-before.tsv
  dry 10
  envset WORKER_CAP 9
  envset SURVIVOR_BATCH 9
  fr dispatch >/dev/null 2>&1
  run desc_of framer-component-surv-contacts-enrich-12
  [[ $output == *"Driver: survivor app.contacts.x_enrich__mutmut_12, survivor app.contacts.x_enrich__mutmut_13"* ]]
  [[ $output == *"Don't assert log or message text unless the Oracle entry gives it."* ]]
  [[ $output == *"kill-check framer-component-surv-contacts-enrich-12 runs them all"* ]]
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
  # The documented message needs its own doc entry, so it gets its own bead
  # once enrich's first one closes.
  bd close framer-component-surv-contacts-enrich-12 --force --reason x >/dev/null </dev/null
  fr dispatch >/dev/null 2>&1
  [[ $(desc_of framer-component-surv-contacts-enrich-10) == *"Driver: survivor app.contacts.x_enrich__mutmut_10"$'\n'* ]]
  grep -q '^from survivor app.contacts.x_enrich__mutmut_12: what `enrich` decides at sut/app/contacts.py:12, with app.contacts.x_enrich__mutmut_13$' .framer/reserve.log
}

@test "survivors: refill keeps at most SURVIVOR_QUEUE survivor beads not closed, awaiting read included" {
  survivors
  dry 10
  envset WORKER_CAP 9
  envset SURVIVOR_BATCH 9
  envset SURVIVOR_QUEUE 2
  envset SURVIVOR_READS 0
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
  bd update framer-component-surv-contacts-enrich-12 --add-label awaiting-read >/dev/null </dev/null
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
  bd close framer-component-surv-contacts-enrich-12 --force --reason x >/dev/null </dev/null
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-component-surv-contacts-enrich-10 ]
}

# testFramer-own.185: in run 10 three survivor beads awaiting a read filled
# SURVIVOR_QUEUE, and from T+29 to T+60 workers averaged 0.4 of 3.
@test "survivors: survivor beads awaiting read don't hold idle workers, up to SURVIVOR_READS of them" {
  survivors
  dry 10
  envset WORKER_CAP 9
  envset SURVIVOR_BATCH 9
  envset SURVIVOR_QUEUE 1
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 1 ]
  first=$(bd list --all --label survivor --json </dev/null | jq -r '.[0].id')
  bd update "$first" --add-label awaiting-read >/dev/null </dev/null
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
  # With no reads allowed, the one awaiting read holds the queue.
  envset SURVIVOR_READS 0
  second=$(bd list --all --label survivor --json </dev/null | jq -r --arg f "$first" '[.[] | select(.id != $f)][0].id')
  bd update "$second" --add-label awaiting-read >/dev/null </dev/null
  fr dispatch >/dev/null 2>&1
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 2 ]
}

@test "survivors: refill makes only the beads the time left can finish" {
  survivors
  # T+50: 75 - 5 - 3 - 50 leaves 17 minutes, one 10-minute bead.
  dry 50
  envset WORKER_CAP 9
  envset SURVIVOR_BATCH 9
  run fr dispatch
  [ "$(grep -c '^framer-' <<<"$output")" -eq 1 ]
  [ "$(bd list --all --label survivor --json </dev/null | jq length)" -eq 1 ]
}

@test "survivors report: each survivor's state, with accepted reasons and kills, in survivors.tsv" {
  survivors
  dry 10
  envset WORKER_CAP 1
  fr dispatch >/dev/null 2>&1
  printf '# mutant\tfile\tbead\ttest\tminute\tresult\napp.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\tframer-component-surv-contacts-enrich-12\tharness.component.test_x::test_y\t20\tkilled\n' > .framer/gain/survivor-kills.tsv
  bd close framer-component-surv-contacts-enrich-12 --force --reason x >/dev/null </dev/null
  run fr survivors
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "survivors: 5 in all, 2 turned into tests (1 killed, 0 survived the kill check), 2 accepted, 0 killed by other tests, 1 left, 2 still survive" ]
  [[ $output == *"app.util.x_clip__mutmut_1 test, open: in reserve, not pulled (framer-component-surv-util-clip-1)"* ]]
  [[ $output == *"app.contacts.x_enrich__mutmut_12 test, killed: merged, the mutant dies under harness.component.test_x::test_y (framer-component-surv-contacts-enrich-12)"* ]]
  [[ $output == *"app.util.x_clip__mutmut_3 accepted: wording-only: changes only report text the docs don't give"* ]]
  [ "$(awk -F'\t' '$1 == "app.contacts.x_enrich__mutmut_2" { print $6 }' .framer/survivors.tsv)" = accepted ]
  [ "$(awk -F'\t' '$1 == "app.contacts.x_enrich__mutmut_10" { print $6 }' .framer/survivors.tsv)" = left ]
}

@test "survivors report: after wrap it still lists every survivor from before, and one the harness killed says so" {
  survivors
  dry 10
  grep -v x_clip__mutmut_1 .framer/gain/survivors-before.tsv > .framer/gain/survivors-after.tsv
  printf 'app.util.x_clip__mutmut_1\tsut/app/util.py\t2\tkilled\t> -> >=\tboundary\n' > .framer/gain/mutants-harness.tsv
  run fr survivors
  [[ ${lines[0]} == "survivors: 5 in all,"*"1 killed by other tests"* ]]
  [[ $output == *"app.util.x_clip__mutmut_1 killed: killed by the mutation run"* ]]
}

# A fake harness on main: test_seed always passes. A survivor bead's branch
# adds test_kill, which fails when sut/app/contacts.py holds MUTATED. The
# clock starts at T+10, and dispatch can take over a minute under a parallel
# suite, so the tests take any minute from 10 to 19.
kill_repo() {
  survivors
  dry 10
  envset WORKER_CAP 1
  fr dispatch >/dev/null 2>&1
  cat > harness/run <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
k=''
s='<testcase classname="harness.component.test_seed" name="test_seed"/>'
[ -f "$H/component/seedkills" ] && grep -q MUTATED "$H/../sut/app/contacts.py" && s='<testcase classname="harness.component.test_seed" name="test_seed"><failure/></testcase>'
if [ -f "$H/component/test_kill.py" ]; then
  k='<testcase classname="harness.component.test_kill" name="test_kill"/>'
  grep -q MUTATED "$H/../sut/app/contacts.py" "$H/../sut/app/util.py" && k='<testcase classname="harness.component.test_kill" name="test_kill"><failure/></testcase>'
fi
echo "<testsuite>$s$k</testsuite>" > "$H/results/component.xml"
SH
  chmod +x harness/run
  printf 'results/\n' > harness/.gitignore
  git add harness && git commit -qm harness
  printf '#id\tfile\tline\tstatus\tmutation\napp.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\t12\tsurvived\tx\napp.contacts.x_enrich__mutmut_10\tsut/app/contacts.py\t7\tsurvived\tx\napp.util.x_clip__mutmut_1\tsut/app/util.py\t2\tsurvived\tx\n' > .framer/gain/mutants-before.tsv
  # shellcheck disable=SC2016
  printf 'echo MUTATED >> "$TREE/$MUTANT_FILE"; echo "$MUTANT" >> "$ROOT/applied"\n' > .framer/kill-apply
  printf 'true\n' > .framer/kill-restore
}

@test "kill-check: a survivor bead whose new test fails under its mutant passes, and the kill joins the ledger" {
  kill_repo
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  run fr kill-check "$B"
  [ "$status" -eq 0 ]
  [[ ${lines[-1]} == "killed app.contacts.x_enrich__mutmut_12 by harness.component.test_kill::test_kill" ]]
  grep -qP "^app.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\t$B\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
  [ "$(head -1 applied)" = app.contacts.x_enrich__mutmut_12 ]
  # Main's SUT is untouched and the kill worktree is gone.
  ! grep -q MUTATED sut/app/contacts.py
  [ ! -d ".framer/wt/kill-$B" ]
  # The wrap trace's logs stay as they were.
  [ ! -d .framer/logs/trace/kills ]
}

@test "kill-check: a mutant no test kills fails the check, so the gate reworks the bead" {
  kill_repo
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  echo x > harness/component/other && git add harness/component/other && git commit -qm other
  git checkout -q main
  run fr kill-check "$B"
  [ "$status" -eq 1 ]
  [[ $output == *"survived app.contacts.x_enrich__mutmut_12: no test failed with it applied"* ]]
  grep -qP "^app.contacts.x_enrich__mutmut_12\t.*\t$B\t-\t1[0-9]\tsurvived$" .framer/gain/survivor-kills.tsv
  run fr survivors
  [[ $output == *"app.contacts.x_enrich__mutmut_12 test, survived the kill check"* ]]
}

@test "kill-check: a mutant only a test already on main kills fails the check, since the new test must kill it" {
  kill_repo
  touch harness/component/seedkills && git add harness/component/seedkills && git commit -qm seedkills
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  echo x > harness/component/other && git add harness/component/other && git commit -qm other
  git checkout -q main
  run fr kill-check "$B"
  [ "$status" -eq 1 ]
  [[ $output == *"survived app.contacts.x_enrich__mutmut_12: only tests already on main kill it (harness.component.test_seed::test_seed), not the new test"* ]]
}

@test "kill-check: a planned test bead's merge logs the survivors it kills, and never fails" {
  kill_repo
  git checkout -qb bead/framer-component-seed
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  run fr kill-check framer-component-seed
  [ "$status" -eq 0 ]
  [[ $output == *"not a survivor bead"* ]]
  [[ $output == *"1 survivor dies under bead/framer-component-seed"* ]]
  grep -qP "^app.contacts.x_enrich__mutmut_10\tsut/app/contacts.py\tframer-component-seed\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
}

# A planned bead's Driver can cite a survivor by file and line, as a planner
# writes it, not by mutant id. One stalled the gate (testFramer-own.156).
@test "kill-check: a planned bead citing a survivor by file:line runs that line's mutant, and never fails" {
  kill_repo
  bd update framer-component-seed -d "$(printf 'Driver: stake 1, survivor sut/app/contacts.py:12\nProves: x\n\nFiles: harness/component/test_seed.py')" >/dev/null </dev/null
  git checkout -qb bead/framer-component-seed
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check framer-component-seed
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"kill-check: framer-component-seed cites survivor sut/app/contacts.py:12, mutant app.contacts.x_enrich__mutmut_12"* ]]
  [ "$(head -1 applied)" = app.contacts.x_enrich__mutmut_12 ]
  ! grep -q : applied
  grep -qP "^app.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\tframer-component-seed\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
}

@test "kill-check: a file:line no survivor sits on is skipped with a line, and the check still passes" {
  kill_repo
  bd update framer-component-seed -d "$(printf 'Driver: survivor sut/app/contacts.py:99\nProves: x\n\nFiles: harness/component/test_seed.py')" >/dev/null </dev/null
  git checkout -qb bead/framer-component-seed
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check framer-component-seed
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"kill-check: framer-component-seed cites survivor sut/app/contacts.py:99, which matches no mutant in the survivors files, so it's skipped"* ]]
  ! grep -q : applied
}

@test "kill-check: a bead with no survivor driver passes, and a missing apply command can't run" {
  kill_repo
  run fr kill-check framer-component-seed
  [ "$status" -eq 0 ]
  [[ $output == *"not a survivor bead"* ]]
  rm .framer/kill-apply
  B=framer-component-surv-contacts-enrich-12
  git branch "bead/$B"
  run fr kill-check "$B"
  [ "$status" -eq 2 ]
  [[ $output == *"no apply command"* ]]
}

# testFramer-6w8.21: a StrykerJS lane leaves mte reports and no kill-apply.
# In smoke run cc-smoke-1 every test bead then waited on a live read. With
# no kill-apply and no mutmut copy, the check applies each mutant from the
# lane's reports with stryker.py, by its stable id.
@test "kill-check: with no kill-apply, a StrykerJS mutant applies from the lane's reports by its stable id" {
  kill_repo
  rm .framer/kill-apply .framer/kill-restore
  J=$BATS_TEST_DIRNAME/fixtures/strykerjs M=.framer/logs/mutation
  mkdir -p sut/lib "$M/work/reports"
  cp "$J"/lib/*.js sut/lib/
  cp "$J"/m-*.json "$M/"
  cp "$J/work/reports/m.json" "$M/work/reports/"
  # test_kill fails when lib/a.js compares with >=.
  cat > harness/run <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
k=''
if [ -f "$H/component/test_kill.py" ]; then
  k='<testcase classname="harness.component.test_kill" name="test_kill"/>'
  grep -qF 'n >= 10' "$H/../sut/lib/a.js" && k='<testcase classname="harness.component.test_kill" name="test_kill"><failure/></testcase>'
fi
echo "<testsuite><testcase classname=\"harness.component.test_seed\" name=\"test_seed\"/>$k</testsuite>" > "$H/results/component.xml"
SH
  git add -f sut harness && git commit -qm 'a JS module'
  printf 'lib/a.js#2:7:EqualityOperator:4\tsut/lib/a.js\t2\tsurvived\tn > 10 => n >= 10\n' >> .framer/gain/mutants-before.tsv
  B=framer-component-surv-contacts-enrich-12
  bd update "$B" -d "$(desc_of "$B" | sed 's|^Driver: .*|Driver: survivor lib/a.js#2:7:EqualityOperator:4|')" >/dev/null </dev/null
  git checkout -qb "bead/$B"
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output != *"no apply command"* ]]
  [[ $output == *"killed lib/a.js#2:7:EqualityOperator:4 by harness.component.test_kill::test_kill"* ]]
  grep -qP "^lib/a.js#2:7:EqualityOperator:4\tsut/lib/a.js\t$B\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
  # Two EqualityOperators sit at 2:7, so the id's counter picked one.
  grep -qF 'It took "n >= 10"' ".framer/logs/kill/$B/kills/1.log"
  ! grep -qF 'n >= 10' sut/lib/a.js
}

# testFramer-2fw.14: PIT mutates bytecode, so its lane writes apply-mutant
# missing, and java-smoke-1 read every kill check not measured. Here the
# lane's verbs have apply-mutant missing and a stub mutate, which BODY
# gives. The stub logs each call and kills mutant 12 under test_kill when
# the bead's test_kill.py reached its copy and keepsalive didn't. The
# per-merge copy holds the SUT and main's harness, without test_kill.py.
pit_lane() {
  local V=.claude/skills/framer-verbs D=.framer/scripts W=.framer/logs/mutation/inc/work
  rm -f .framer/kill-apply .framer/kill-restore
  bash "$V/verbs.sh" missing apply-mutant "$D" "PIT mutates bytecode, so no source edit puts a mutant in a file" > /dev/null
  bash "$V/verbs.sh" new mutate "$D" > /dev/null
  awk -v b="$BATS_TEST_TMPDIR/mutate.body" '/^  verb_not_measured "no body for / { while ((getline l < b) > 0) print l; next } { print }' "$D/mutate" > "$D/mutate.new"
  mv "$D/mutate.new" "$D/mutate" && chmod +x "$D/mutate"
  bash "$V/verbs.sh" manifest mutate "$D" status=present tool=pit body=written
  bash "$V/verbs.sh" index "$D" > /dev/null
  mkdir -p "$W/app" "$W/harness/component"
  cp sut/app/*.py "$W/app/"
  cp harness/component/test_seed.py "$W/harness/component/"
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  printf 'def test_kill():\n    assert True\n' > harness/component/test_kill.py
  [ -z "${1:-}" ] || touch "harness/component/$1"
  git add harness/component && git commit -qm kill
  git checkout -q main
  git worktree add -q ".framer/wt/$B" "bead/$B"
}

# The stub that narrows: it reads V_TEST_IDS, as a written PIT body must.
pit_body() {
  cat > "$BATS_TEST_TMPDIR/mutate.body" <<'SH'
  t=$(cat "$V_TEST_IDS")
  printf '%s|%s|%s|%s\n' "${V_COPY##*/}" "$V_TESTS" "$t" "${V_MUTANTS[*]}" >> "$ROOT/mutate-calls"
  for m in "${V_MUTANTS[@]}"; do
    s=survived
    [[ $m == *_12 && $t == harness/component/test_kill.py::test_kill && -f $V_COPY/harness/component/test_kill.py && ! -e $V_COPY/harness/component/keepsalive ]] && s=killed
    printf '%s\t%s\n' "$m" "$s"
  done
SH
}

@test "kill-check: with apply-mutant missing and mutate present, mutate runs the mutant against the new test in a copy, and the kill joins the ledger" {
  kill_repo
  pit_body
  pit_lane
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[-1]} == "killed app.contacts.x_enrich__mutmut_12 by harness.component.test_kill::test_kill" ]]
  # The same ledger row the apply path writes.
  grep -qP "^app.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\t$B\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
  # One call, for the one new test, from the kill copy, with every candidate.
  [ "$(grep -c . mutate-calls)" -eq 1 ]
  [[ $(cat mutate-calls) == "kill-$B-copy|harness|harness/component/test_kill.py::test_kill|app.contacts.x_enrich__mutmut_12"* ]]
  grep -qx "harness/component/test_kill.py::test_kill" ".framer/logs/kill/$B.tests"
  grep -qx app.contacts.x_enrich__mutmut_12 ".framer/logs/kill/$B/kills-ran.txt"
  grep -qP "^app.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\tharness.component.test_kill\ttest_kill\tkilled\t$" ".framer/logs/kill/$B/kill-results.tsv"
  # The bead's test reached the kill copy, never the per-merge copy, and
  # main's SUT and the trace worktree are as they were.
  [ -f ".framer/wt/kill-$B-copy/harness/component/test_kill.py" ]
  [ ! -e .framer/logs/mutation/inc/work/harness/component/test_kill.py ]
  [ ! -d ".framer/wt/kill-$B" ]
  [ ! -e applied ]
}

@test "kill-check: a mutant mutate reads survived under the new test reworks the bead, as the apply path does" {
  kill_repo
  pit_body
  pit_lane keepsalive
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check "$B"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"survived app.contacts.x_enrich__mutmut_12: no test failed with it applied"* ]]
  grep -qP "^app.contacts.x_enrich__mutmut_12\t.*\t$B\t-\t1[0-9]\tsurvived$" .framer/gain/survivor-kills.tsv
}

@test "kill-check: a mutate body that can't narrow to the new tests is not run, never a kill or a survival" {
  kill_repo
  # A body written before --test-ids: it runs every test and reads no ids.
  printf '%s\n' '  for m in "${V_MUTANTS[@]}"; do printf "%s\tkilled\n" "$m"; done' > "$BATS_TEST_TMPDIR/mutate.body"
  pit_lane
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"not run app.contacts.x_enrich__mutmut_12: not measured: this mutate body can't run mutants against chosen tests (--test-ids)"* ]]
  ! grep -qP "^app.contacts.x_enrich__mutmut_12\t" .framer/gain/survivor-kills.tsv
}

@test "kill-check: with apply-mutant present the apply path runs, and mutate isn't called" {
  kill_repo
  pit_body
  pit_lane
  bash .claude/skills/framer-verbs/verbs.sh new apply-mutant .framer/scripts > /dev/null
  # shellcheck disable=SC2016
  sed -i 's|^  verb_not_measured "no body for apply-mutant.*|  echo MUTATED >> "$V_TREE/$V_MUTANT_FILE"; echo "$V_MUTANT" >> "$ROOT/applied"|' .framer/scripts/apply-mutant
  bash .claude/skills/framer-verbs/verbs.sh manifest apply-mutant .framer/scripts status=present tool=pit body=written
  bash .claude/skills/framer-verbs/verbs.sh index .framer/scripts > /dev/null
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[-1]} == "killed app.contacts.x_enrich__mutmut_12 by harness.component.test_kill::test_kill" ]]
  [ "$(head -1 applied)" = app.contacts.x_enrich__mutmut_12 ]
  [ ! -e mutate-calls ]
  [ ! -d ".framer/wt/kill-$B-copy" ]
}

# testFramer-own.193: with per-test coverage, a bead's kill check runs the
# live mutants on the lines its new tests run, only the new tests' layers,
# and pytest only the new tests by name. Run 10's check ran 3 survivor
# candidates with the whole harness each, 1 of 1019 for one test.
@test "kill-check: a planned bead runs the live mutants on its new tests' lines, with only those tests" {
  kill_repo
  sed -i "2a echo \"\${PYTEST_ADDOPTS:-}|\$*\" >> \"$W/args\"" harness/run
  git commit -qam 'record args'
  printf 'app.contacts.x_enrich__mutmut_3\tsut/app/contacts.py\t6\tno-tests\tx\napp.contacts.x_enrich__mutmut_4\tsut/app/contacts.py\t12\tkilled\tx\n' >> .framer/gain/mutants-before.tsv
  # shellcheck disable=SC2016
  printf '%s\n' 'printf "{\"files\": {\"app/contacts.py\": {\"executed_lines\": [5, 6, 12], \"missing_lines\": [7, 8, 9, 10]}}}" > "$OUT"' > .framer/cover-run
  git checkout -qb bead/framer-component-seed
  printf 'def test_kill():\n    assert True\n' > harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
  git worktree add -q .framer/wt/framer-component-seed bead/framer-component-seed
  run timeout 120 bash "$W/.claude/skills/framer-run/framer.sh" kill-check framer-component-seed
  echo "$output"
  [ "$status" -eq 0 ]
  # Lines 6 and 12 ran. 12's survivor and 6's no-tests mutant run, the
  # killed one and the unreached ones don't.
  [ "$(sort applied | paste -sd' ')" = "app.contacts.x_enrich__mutmut_12 app.contacts.x_enrich__mutmut_3" ]
  [[ $output == *"kill-check: ran 2 of 2 mutants on bead/framer-component-seed's new tests, 2 of them live on their lines."* ]]
  grep -qx "\-k 'test_kill'|component" args
  [ -s .framer/logs/dup/framer-component-seed/covers.head ]
}

# A grouped bead's kill check runs every mutant it names and names each one
# that survives (testFramer-own.162).
group_kill_repo() {
  printf 'app.contacts.x_enrich__mutmut_13\tsut/app/contacts.py\t12\t2 -> 3\tbehavior\tno\tarith change the tests run but don\x27t check\n' >> .framer/gain/survivors-before.tsv
  printf 'app.contacts.x_enrich__mutmut_13\tsut/app/contacts.py\t12\tsurvived\tx\n' >> .framer/gain/mutants-before.tsv
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  touch harness/component/test_kill.py && git add harness/component/test_kill.py && git commit -qm kill
  git checkout -q main
}

@test "kill-check: a grouped bead passes when its new test kills every mutant it names" {
  kill_repo
  group_kill_repo
  bd update "$B" -d "$(desc_of "$B" | sed 's/^Driver: .*/Driver: survivor app.contacts.x_enrich__mutmut_12, survivor app.contacts.x_enrich__mutmut_13/')" >/dev/null </dev/null
  run fr kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"killed app.contacts.x_enrich__mutmut_12 by harness.component.test_kill::test_kill"* ]]
  [[ $output == *"killed app.contacts.x_enrich__mutmut_13 by harness.component.test_kill::test_kill"* ]]
  [ "$(grep -cP "\t$B\tharness.component.test_kill::test_kill\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv)" -ge 2 ]
}

@test "kill-check: a grouped bead fails and names the mutant its new test doesn't kill" {
  kill_repo
  group_kill_repo
  bd update "$B" -d "$(desc_of "$B" | sed 's/^Driver: .*/Driver: survivor app.contacts.x_enrich__mutmut_12, survivor app.contacts.x_enrich__mutmut_13/')" >/dev/null </dev/null
  # shellcheck disable=SC2016
  printf 'case $MUTANT in *_13) ;; *) echo MUTATED >> "$TREE/$MUTANT_FILE" ;; esac; echo "$MUTANT" >> "$ROOT/applied"\n' > .framer/kill-apply
  run fr kill-check "$B"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"killed app.contacts.x_enrich__mutmut_12 by harness.component.test_kill::test_kill"* ]]
  [[ $output == *"survived app.contacts.x_enrich__mutmut_13: no test failed with it applied"* ]]
  [[ $output != *"survived app.contacts.x_enrich__mutmut_12"* ]]
  grep -qP "^app.contacts.x_enrich__mutmut_13\t.*\t$B\t-\t1[0-9]\tsurvived$" .framer/gain/survivor-kills.tsv
}

# testFramer-6w8.26. node:test's JUnit names a case by its it() title, with
# classname "test" and no file, so the kill check called a new JS test's
# kill one by a test already on main. A fake node:test harness: main's seed
# test fails under the mutant when seedkills exists, and the branch's
# po-dup-test.js fails under it unless keepsalive exists.
js_kill_repo() {
  kill_repo
  cat > harness/run <<'SH'
#!/usr/bin/env bash
H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$H/results"
m=''; grep -q MUTATED "$H/../sut/app/contacts.py" && m=1
s='<testcase name="seed" classname="test"/>'
[ -n "$m" ] && [ -f "$H/component/seedkills" ] && s='<testcase name="seed" classname="test"><failure/></testcase>'
k=''
if [ -f "$H/component/po-dup-test.js" ]; then
  k='<testcase name="keeps the last translation" classname="test"/>'
  [ -n "$m" ] && [ ! -f "$H/component/keepsalive" ] && k='<testcase name="keeps the last translation" classname="test"><failure/></testcase>'
fi
echo "<testsuites>$s<testsuite name=\"PO Parser\">$k</testsuite></testsuites>" > "$H/results/component.xml"
SH
  git add harness && git commit -qm 'node:test harness'
  B=framer-component-surv-contacts-enrich-12
  git checkout -qb "bead/$B"
  cat > harness/component/po-dup-test.js <<'JS'
import { describe, it } from 'node:test';
import assert from 'node:assert';

describe('PO Parser', () => {
  /*
   * Driver: survivor app.contacts.x_enrich__mutmut_12
   * Proves: a group needs more than 2 contacts
   * Oracle: doc-1
   * Kind: spec
   */
  it('keeps the last translation', () => {
    assert.strictEqual(enrich([1, 2, 3]), true);
  });
});
JS
  git add harness/component/po-dup-test.js && git commit -qm po
  git checkout -q main
}

@test "kill-check: a new node:test test is credited with the mutant it kills, though its JUnit names no file" {
  js_kill_repo
  run fr kill-check "$B"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ ${lines[-1]} == "killed app.contacts.x_enrich__mutmut_12 by po-dup-test::keeps the last translation" ]]
  grep -qP "^app.contacts.x_enrich__mutmut_12\tsut/app/contacts.py\t$B\tpo-dup-test::keeps the last translation\t1[0-9]\tkilled$" .framer/gain/survivor-kills.tsv
}

@test "kill-check: a node:test test already on main that kills the mutant still isn't the new test's kill" {
  js_kill_repo
  git checkout -q "bead/$B"
  touch harness/component/seedkills harness/component/keepsalive
  git add harness && git commit -qm 'seed kills'
  git checkout -q main
  run fr kill-check "$B"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"survived app.contacts.x_enrich__mutmut_12: only tests already on main kill it (test::seed), not the new test"* ]]
}

@test "gate snippet: kill-check runs for every bead and a survivor reworks it" {
  run grep -c 'framer.sh" kill-check "$ID"' "$SKILLS/framer-gate/SKILL.md"
  [ "$output" -ge 1 ]
  grep -q '^```bash rework-kill$' "$SKILLS/framer-gate/SKILL.md"
}

# testFramer-own.145: Frank's "hold survivors" stops survivor beads only,
# and "resume" lifts it.
@test "survivors: hold survivors stops refills and survivor pulls, resume lets them go again" {
  survivors
  dry 10
  fr hold survivors >/dev/null
  [ "$(fr stage)" = wrap ]
  run fr dispatch
  [ -z "$(grep '^framer-' <<<"$output")" ]
  [ -z "$(bd list --all --label survivor --json </dev/null | jq -r '.[].id')" ]
  fr unhold >/dev/null
  [ "$(fr stage)" = build ]
  envset WORKER_CAP 1
  run fr dispatch
  [ "$(grep '^framer-' <<<"$output")" = framer-component-surv-contacts-enrich-12 ]
  # One survivor bead is left in reserve. Under hold survivors it stays there.
  bd close framer-component-surv-contacts-enrich-12 --force --reason x >/dev/null </dev/null
  fr hold survivors >/dev/null
  run fr dispatch
  [ -z "$(grep '^framer-' <<<"$output")" ]
  [ "$(status_of framer-component-surv-util-clip-1)" = open ]
}

# --- Ask panel proposals (testFramer-own.136) ---

@test "propose: a test proposal on a survivor files a test bead from it, and dispatch takes it first" {
  survivors
  dry 10
  run fr propose test app.util.x_clip__mutmut_1 Frank wants the clip boundary held
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == "framer-component-surv-util-clip-1 filed: a test bead from survivor app.util.x_clip__mutmut_1"* ]]
  [ "$(bd show framer-component-surv-util-clip-1 --json </dev/null | jq -r '.[0].labels | sort | join(",")')" = "ask,layer:component,survivor,test" ]
  run desc_of framer-component-surv-util-clip-1
  [[ $output == *"Driver: survivor app.util.x_clip__mutmut_1"* ]]
  [[ $output == *"Frank asked for it from the viewer at T+10."* ]]
  [[ $output == *"Asked from the viewer's Ask panel. The analyst's why: Frank wants the clip boundary held [claude]"* ]]
  [ -f .framer/beads/ask/T10-app-util-x-clip-mutmut-1/graph.json ]
  run fr dispatch
  [ "${lines[0]}" = framer-component-surv-util-clip-1 ]
  [ "$(status_of framer-component-surv-util-clip-1)" = in_progress ]
}

@test "propose: a drop, a reclass, or a test on a mutant no survivor names files a plain ask bead under the run" {
  survivors
  dry 10
  run fr propose <<<"drop harness/component/test_seed.py::test_seed it asserts True, so it proves nothing"
  echo "$output"
  [ "$status" -eq 0 ]
  id=${output%% *}
  [ "$(bd show "$id" --json </dev/null | jq -r '.[0] | [(.labels | sort | join(",")), .parent // ""] | join(" ")')" = "ask,ask-drop framer-run" ]
  [[ $(desc_of "$id") == *"The analyst's why: it asserts True, so it proves nothing [claude]"* ]]
  run fr propose reclass app.util.x_clip__mutmut_3 equivalent only the print text changes
  [[ $output == *"filed: Ask: reclass app.util.x_clip__mutmut_3 as equivalent" ]]
  run fr propose test app.nope.x_gone__mutmut_9 no such survivor
  [[ $output == *"filed: Ask: write a test that kills app.nope.x_gone__mutmut_9" ]]
  # None of them is a dispatch candidate.
  [ "$(bd ready --label-any capability,test --json </dev/null | jq length)" -eq 0 ]
  run fr propose 'test m1 $(touch pwned)'
  [ "$status" -eq 2 ]
  [ ! -e pwned ]
}

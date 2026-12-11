#!/usr/bin/env bash
# Incremental mutation and trace, after each merge (testFramer-own.149).
# usage: mutinc.sh merge ROOT
#        mutinc.sh wrap ROOT [--budget MIN]
#        mutinc.sh due ROOT [--all]
#        mutinc.sh status ROOT
#        mutinc.sh preflight ROOT
#
# Run 8's wrap spent 19 of its 26 minutes on the mutation after-run and the
# kill trace, all after the build stopped. This runs that work after each
# merge instead, in the background, so wrap only totals up.
#
# merge processes every merge on main not yet processed, at main's tip. For
# each one it runs the merged tests alone under .framer/cover-run (the
# trace's per-test coverage command) to find what they ran. With no
# cover-run every file counts as reached. Then, at that tip, it reruns the
# harness TRACE_RERUNS times for flakes, and reruns each mutant of the after
# queue (recon's before/ran.txt, so before and after compare the same ids)
# that isn't dead yet and that a merge reached since its last run.
# mutfuncs.py decides both. A merge reaches a mutant when its tests ran the
# mutant's line or entered its function, or with no line data, when they
# reached its file. A dead one stays dead, since a merge only adds tests:
# killed before, killed here, or killed in a merged bead's kill check. In
# run 10 the e2e tests reached every file at import, so each job queued all
# 5687 mutants and none finished (testFramer-own.181).
# Then it runs the mutants on the merged tests' lines against those tests,
# one mutant at a time, into the per-test kill matrix TRACE judges
# redundancy on (kill_matrix, testFramer-own.195). A tool whose reports
# name every test run against each mutant, as Stryker4s's do, gives those
# rows from its own run instead (INC_MTE, testFramer-own.197). Then it traces each
# newly killed mutant to its killing tests with trace.sh kills, under
# KILL_INC_SECONDS (default 60).
#
# The mutation runs in its own copy, .framer/logs/mutation/inc/work, which
# framer-recon-mutation's PHASE inc-setup builds once from the before copy
# and points at the harness. It writes inc/tool.env with INC_CMD (the tool
# command that takes mutant names), INC_RESULTS (prints id: status),
# INC_ABORT (the tool's baseline-failure text) and INC_ENV (an env file to
# load, such as mutsub.env). Until tool.env exists, merges still get their
# coverage and reruns, and their mutants wait.
#
# The harness's test dependencies reach the copy as merges add them
# (testFramer-own.161). In run 9 a unit runner installed hypothesis into its
# own folder, the copy's test listing failed on the import from T+26 on, and
# every later job recorded its mutants as no-tests. Before each run, each
# harness/requirements*.txt and harness/<layer>/requirements*.txt whose text
# changed is installed into inc/deps, which the run puts on PYTHONPATH.
# tool.env's INC_DEPS, when set, is the install command, called with the
# target folder and the file. Otherwise uv pip, or the copy's python -m pip,
# installs with --target for the copy's .venv python. When the working repo
# has a devbox.json, the run loads its env, as the kill check does, so a
# package a bead adds there reaches the copy too. A JS harness's
# harness/package.json and harness/<layer>/package.json go to inc/deps/js
# through js-deps.sh, and the run loads js-deps.mjs, which harness/run loads
# too. In smoke run cc-smoke-1 the copy ran plain node, fast-check didn't
# load, and every job failed its preflight (testFramer-6w8.22).
#
# A run whose tests didn't collect, or collected none (mutbatch.sh exit 65),
# is a failure, and so is one with a batch the tool failed past its
# baseline, whose results are an earlier run's. Its rows never reach state.tsv, inc/broken names the error,
# the job line and status say FAILED, and gain.sh gives no after score while
# inc/broken holds it. A batch the budget cut is not a failure. Its ids stay
# due, and the batches before it count.
#
# Each batch's rows reach inc/state.tsv as the batch ends (mutbatch.sh
# --each), so a job that is cut or killed keeps what it ran, and the next
# job runs only what is left. publish adds killed-before and not-reached
# rows for the mutants no job has to run (mutfuncs.py overlay), so the
# after score counts every recon mutant. Each job rewrites
# gain/mutants-harness.tsv, mutants-after.tsv (mutants.sh union) and
# survivors-after.tsv (mutants.sh triage), as PHASE after does. Each new
# kill gets a row in gain/survivor-kills.tsv for the merge that reached its
# file, so Explore's change notes show it. The job refreshes Explore's data
# at the end. Covers, reruns and kills keep their files under inc/covers,
# inc/reruns and inc/kills, where trace.sh --reuse finds them at wrap.
#
# One job runs at a time, under inc/lock, and at most one waits. A merge
# that lands while one waits exits at once, since the waiter takes it. The whole job
# runs under suite-lock.sh as mutation-inc, at nice MUTATION_INC_NICE
# (default 10), so it waits for a suite run and yields the CPU to workers.
# A build job stops its mutants MUTATION_INC_BUDGET minutes (default 5)
# after they start. What it didn't reach stays due. Its batches are sized to
# about MUTATION_INC_BATCH_SECONDS (default 30) and grow at most 2 times the
# last, so the stop or a gate suite cuts little. Wrap's are sized to
# MUTATION_WRAP_BATCH_SECONDS (default 60).
# Covers, reruns, the preflight, the matrix and the kill trace each take their own time,
# outside that budget. In run 11 they ran first on one clock, and 4 jobs ran
# 0 of about 1,300 due mutants (testFramer-own.206).
#
# Before any mutant runs, each job readies the copy and proves it runs the
# harness (testFramer-own.204). mutprep.py prep fixes a mutmut copy's
# pyproject.toml: the selection's import mode in pytest_add_cli_args, and
# each package data file in also_copy and mutants/. Then the preflight runs
# every merged harness test once, unmutated, the way a mutant run does, and
# mutprep.py check reads its JUnit. A test that fails, skips or doesn't
# collect fails the job: status, job.log and inc/broken say FAILED and name
# each test, no mutant runs and nothing scores. tool.env's INC_PREFLIGHT is
# that command, with $JUNIT for its report. For mutmut it defaults to pytest
# in mutants/ with MUTANT_UNDER_TEST set to no mutant. A pass is kept until
# the harness, tool.env, the copy's config, the deps or the picks change. In
# run 11 the copy lacked a template, and 2 jobs ran 1,649 mutants without
# the Android export test.
#
# The preflight proves only the tests the mutation tool can run: those in a
# file with a suffix in tool.env's INC_TEST_EXT (space separated). It
# defaults to .py for mutmut and to .scala .java for stryker.py. With
# neither, every merged test counts. The rest go to inc/blind.tsv (file,
# test, layer), and the status line, gain.md and TRACE say they ran in no
# mutation run. In run auto-scala-1 the Stryker4s copy ran sbt alone, so
# the hurl e2e test never reached its JUnit. Every job from merge 5 on
# failed its preflight, and wrap gave no after score (testFramer-own.227).
#
# A mutant a batch ran while a merged test was deselected (mutbatch.sh's
# ran-deselect.tsv, past Frank's picks) goes to inc/partial.tsv, and stays
# due until a run with every test gives it a status. Status and gain.md
# don't count it as run.
#
# wrap processes any merge left, then runs every due mutant, then any no
# merge reached and none ran, all within --budget minutes of its call
# (default MUTATION_AFTER_BUDGET), lock wait included. It writes inc/wrap.stop
# first, so a merge job stops before its next batch and one that starts
# leaves its mutants to wrap. When its run ends it writes inc/wrap.done and
# rewrites .framer/gain.md, which gives no after score until then. In run 11
# gain.md was written 5 minutes before wrap's run began (testFramer-own.207). In run 10 wrap waited 7 minutes on a merge job
# and then started a full 15-minute run. It exits 3 when the inc copy was
# never set up, so wrap runs PHASE after instead. With the copy set up and
# the before phase not done, it exits 1, and inc/broken and gain.md say what
# the before phase lacks. A done lane that wrote no catalog.tsv, as a
# StrykerJS lane does, gets one from mutants-before.tsv first.
#
# due prints the ids a merge job (or with --all, wrap) would run now.
# status prints one line of counts.
#
# preflight readies the copy at main's tip and runs its preflight again,
# with no mutant and no new merge, even when a kept pass would skip it. The
# measure watch (watch.py, testFramer-6w8.24) runs it to repair a failed
# preflight. It holds inc/lock and the suite lock as a job does. Exit 0 it
# passed, 1 it failed, 3 the copy was never set up, 4 the lock stayed held.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RUN=$(cd "$here/../framer-run" 2>/dev/null && pwd)
# The run's verbs, when recon wrote them (testFramer-2fw.6).
VERBS=$here/../framer-verbs/verbs.sh
usage() { sed -n '3,7p' "$0" >&2; exit 2; }
[[ $# -ge 2 ]] || usage
cmd=$1 ROOT=${2%/}
[[ $ROOT == /* ]] || { echo "mutinc: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
export ROOT
shift 2
FR=$ROOT/.framer L=$ROOT/.framer/logs/mutation G=$ROOT/.framer/gain
I=$L/inc TREE=$ROOT/.framer/wt/inc
mkdir -p "$I"
BUILD_START='' MUTATION_AFTER_BUDGET=15
# shellcheck source=/dev/null
[[ -f $FR/run.env ]] && . "$FR/run.env"
touch "$I/merges.tsv" "$I/state.tsv"
# inc/partial.tsv, once, from the deselect log of runs before it existed.
[[ -e $I/partial.tsv || ! -s $I/deselects.tsv ]] || python3 "$here/mutprep.py" partial-init "$I" 2>/dev/null || true

log() { printf '%s %s\n' "$(date +%T)" "$*" >> "$I/job.log"; }
# inc/broken says what the inc copy or cover-run couldn't do, for PHASE
# inc-setup's rerun. A run that works clears it.
# The status line names a mutation failure, so rewrite it when one is set
# or cleared. In run 12 it kept "mutation FAILED" for 27 minutes after the
# preflight passed, since the session was waiting on a live read and didn't
# call framer.sh status (testFramer-5o8).
restatus() {
  [[ -f $FR/status && -f $RUN/framer.sh ]] || return 0
  (cd "$ROOT" && timeout 30 bash "$RUN/framer.sh" status > /dev/null 2>&1) || true
}
broken() { printf '%s %s\n' "$(date +%s)" "$*" >> "$I/broken"; log "broken: $*"; restatus; }
# Drop one kind's lines (mutation or covers) after that kind worked.
unbreak() {
  [[ -f $I/broken ]] || return 0
  grep -v "^[0-9]* $1: " "$I/broken" > "$I/broken.tmp" || true
  if cmp -s "$I/broken.tmp" "$I/broken"; then rm -f "$I/broken.tmp"; return 0; fi
  if [[ -s $I/broken.tmp ]]; then mv "$I/broken.tmp" "$I/broken"; else rm -f "$I/broken.tmp" "$I/broken"; fi
  restatus
}
ABORT_RE='^E |Error|error|failed|Failed'

say() { log "$*"; echo "mutinc: $*"; }

# Let a waiting gate suite run, then take the suite lock back, between a
# merge job's steps (testFramer-lag). The job holds the lock suite-lock.sh
# took, as SUITE_LOCK_FD. In the run 12 roll-forward a gate suite that came
# just after a merge waited 19 to 53 s for covers, reruns and preflight.
yield_point() {
  [[ -n ${SUITE_LOCK_FD:-} ]] && gate_waits || return 0
  log "yield: a gate suite runs before $1"
  flock -u "$SUITE_LOCK_FD"
  local _
  for _ in $(seq 1200); do gate_waits || break; sleep 0.5; done
  flock "$SUITE_LOCK_FD"
}

# True while a gate suite waits for the suite lock (precheck.sh writes
# .framer/logs/suite.want.<pid>). A merge job yields to it.
gate_waits() {
  local w
  for w in "$FR"/logs/suite.want.*; do
    [[ -e $w ]] && kill -0 "${w##*.}" 2>/dev/null && return 0
  done
  return 1
}

# Merges on REF's first-parent line, oldest first: sha TAB bead TAB epoch.
merges_on() {
  git -C "$ROOT" log --first-parent --merges --reverse --format='%H%x09%ct%x09%s' "$1" 2>/dev/null |
    awk -F'\t' -v OFS='\t' '$3 ~ /^Merge [^ :]+: / { s = $3; sub(/^Merge /, "", s); sub(/: .*/, "", s); print $1, s, $2 }'
}

# The SUT files a merge's tests reach, comma separated. "*" is every file:
# no cover-run, or it gave no report. "-" is none: no test changed.
reach() {
  local m=$1 bead=$2 out=$I/covers/$2 changed files
  changed=$(git -C "$ROOT" diff --name-only "$m^1" "$m" -- harness sut 2>/dev/null)
  python3 "$RUN/trace.py" tests "$ROOT" 2>/dev/null |
    awk -F'\t' -v ch="$changed" 'BEGIN { n = split(ch, c, "\n"); for (i = 1; i <= n; i++) w[c[i]] = 1 } $1 in w' > "$I/tests-$bead.tsv"
  if [[ ! -s $I/tests-$bead.tsv ]]; then echo -; return; fi
  # The cover-test verb, else .framer/cover-run.
  local crun
  crun=$(bash "$VERBS" cmd "$ROOT" cover-run 2>/dev/null) || crun=''
  if [[ -z $crun ]]; then echo '*'; return; fi
  bash "$RUN/trace.sh" covers "$ROOT" --run "$crun" --tests "$I/tests-$bead.tsv" --logs "$out" >> "$I/job.log" 2>&1
  if [[ -z $(find "$out/covers" -maxdepth 1 \( -name '*.json' -o -name '*.info' \) -print -quit 2>/dev/null) ]]; then
    broken "covers: cover-run gave no report for $bead's tests, see ${out#"$ROOT"/}/covers/1.log"
    echo '*'
    return
  fi
  unbreak covers
  files=$(awk -F'\t' 'NR > 1 && $2 != "" { print $2 }' "$out/covers.tsv" 2>/dev/null | sort -u | paste -sd, -)
  echo "${files:--}"
}

# The ids due a run, in the after queue's order (mutfuncs.py due). With
# all=1, wrap's list: every one never run too.
due_ids() {
  [[ -s $L/before/ran.txt && -s $G/mutants-before.tsv ]] || return 0
  if [[ ${1:-0} == 1 ]]; then python3 "$here/mutfuncs.py" due "$ROOT" wrap
  else python3 "$here/mutfuncs.py" due "$ROOT" merge; fi
}

before_done() {
  [[ -z $(before_why) ]]
}

# What the before phase still lacks, or nothing when it's done. A done lane
# with no catalog.tsv gets one from mutants-before.tsv first (catalog_fill).
before_why() {
  catalog_fill
  if [[ $(head -n 1 "$FR/recon/mutation.md" 2>/dev/null) != "STATUS: done"* ]]; then echo "recon/mutation.md isn't STATUS: done"
  elif [[ ! -s $L/before/ran.txt ]]; then echo "logs/mutation/before/ran.txt is missing or empty"
  elif [[ ! -s $G/mutants-before.tsv ]]; then echo "gain/mutants-before.tsv is missing or empty"
  elif [[ ! -s $L/catalog.tsv ]]; then echo "logs/mutation/catalog.tsv is missing or empty"
  fi
}

# The catalog (id, file, line, kind, change) from mutants-before.tsv, when
# a done lane wrote none. A StrykerJS lane writes mutants-before.tsv from
# its own reports and no catalog. In smoke run cc-smoke-2 every merge job
# and wrap said "the before phase isn't done", wrap exited 0 and gain.md
# read "After: not run" (testFramer-6w8.27).
catalog_fill() {
  [[ ! -s $L/catalog.tsv && -s $G/mutants-before.tsv ]] || return 0
  [[ $(head -n 1 "$FR/recon/mutation.md" 2>/dev/null) == "STATUS: done"* ]] || return 0
  awk -F'\t' -v OFS='\t' '!/^#/ && NF >= 5 { print $1, $2, $3, $6, $5 }' "$G/mutants-before.tsv" > "$L/catalog.tsv.tmp" &&
    mv "$L/catalog.tsv.tmp" "$L/catalog.tsv"
  log "catalog: wrote logs/mutation/catalog.tsv from gain/mutants-before.tsv, $(grep -c . "$L/catalog.tsv") mutants, since the before phase wrote none"
}

tree_at() {
  if [[ -d $TREE ]]; then git -C "$TREE" checkout -q --detach "$1"
  else git -C "$ROOT" worktree add -q --detach "$TREE" "$1"; fi
}

# Rewrite the gain files from state.tsv, as PHASE after step 3 does, and
# the list of kill traces no later merge has made stale.
#
# A kill the gate's kill check verified on a bead's branch counts once that
# bead has merged, since a merge only adds tests. The copy can miss it: on
# the fixture replay its tool read the CLI's main() as no-tests, while the
# kill checks verified 23 kills there (testFramer-own.161).
publish() {
  touch "$G/survivor-kills.tsv"
  awk -F'\t' -v OFS='\t' '
    FILENAME == ARGV[1] { merged[$3] = 1; next }
    FILENAME == ARGV[2] { if ($1 !~ /^#/ && $4 != "-" && $6 == "killed" && ($3 in merged)) gate[$1] = 1; next }
    FILENAME == ARGV[3] { st = $4; if ((st !~ /^(killed|timeout|segfault)$/) && ($1 in gate)) st = "killed"; row[$1] = $1 OFS $2 OFS $3 OFS st OFS $5 OFS $6; next }
    FILENAME == ARGV[4] { if (!($1 in row)) ov[$1] = $2; next }
    FILENAME == ARGV[5] { if ($1 in ov) row[$1] = $1 OFS $2 OFS $3 OFS ov[$1] OFS $5 OFS $6; next }
    ($1 in row) { print row[$1]; delete row[$1] }' \
    "$I/merges.tsv" "$G/survivor-kills.tsv" "$I/state.tsv" <(python3 "$here/mutfuncs.py" overlay "$ROOT" 2>> "$I/job.log") \
    "$G/mutants-before.tsv" "$L/before/ran.txt" > "$G/mutants-harness.tsv.tmp" && mv "$G/mutants-harness.tsv.tmp" "$G/mutants-harness.tsv"
  bash "$here/mutants.sh" union "$G/mutants-before.tsv" "$G/mutants-harness.tsv" > "$G/mutants-after.tsv.tmp" &&
    mv "$G/mutants-after.tsv.tmp" "$G/mutants-after.tsv"
  bash "$here/mutants.sh" triage "$G/mutants-after.tsv" "$ROOT" > "$G/survivors-after.tsv.tmp" 2>> "$I/job.log" &&
    mv "$G/survivors-after.tsv.tmp" "$G/survivors-after.tsv"
}

current_traces() {
  mkdir -p "$I/kills"
  touch "$I/kills/seq.tsv"
  awk -F'\t' '
    FILENAME == ARGV[1] { n = split($5, ff, ","); for (i = 1; i <= n; i++) if (ff[i] != "-") last[ff[i]] = $1 + 0; next }
    FILENAME == ARGV[2] { if ($1 !~ /^#/ && NF >= 2) file[$1] = $2; next }
    { t = last[file[$1]] + 0; if (last["*"] + 0 > t) t = last["*"] + 0; if (t <= $2 + 0) print $1 }' \
    "$I/merges.tsv" "$G/mutants-before.tsv" "$I/kills/seq.tsv" > "$I/kills/current.txt"
}

# The kill check's apply and restore: the apply-mutant verb, or
# .framer/kill-apply and kill-restore, or mutmut's in the before copy, as
# framer.sh kill-check takes them.
apply_cmds() {
  # shellcheck disable=SC2016 # expanded by trace.sh, not here
  if APPLY=$(bash "$VERBS" cmd "$ROOT" kill-apply 2>/dev/null); then
    RESTORE=$(bash "$VERBS" cmd "$ROOT" kill-restore 2>/dev/null || echo true)
  elif [[ -d $L/work/mutants ]]; then
    APPLY='cd "$ROOT/.framer/logs/mutation/work" && uv run --with mutmut==3.8.1 mutmut apply "$MUTANT" && cp "${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE"'
    RESTORE='cp "$TREE/$MUTANT_FILE" "$ROOT/.framer/logs/mutation/work/${MUTANT_FILE#sut/}"'
    if command -v devbox >/dev/null && [[ -f $ROOT/devbox.json ]]; then eval "$(devbox shellenv -c "$ROOT")"; fi
  else
    return 1
  fi
}

# Trace each killed mutant whose trace is missing or stale to its killers,
# newly killed first, and fold the rows into inc/kills.
trace_kills() {
  local sha=$1 k=$2 fresh=$3 ids=$I/kills-due.txt K=$I/kills R=$I/kills-run
  current_traces
  { cat "$fresh"
    awk -F'\t' 'FILENAME == ARGV[1] { ok[$1] = 1; next } $4 ~ /^(killed|timeout|segfault)$/ && !($1 in ok) { print $1 }' "$K/current.txt" "$I/state.tsv"
  } | awk 'NF && !seen[$1]++' > "$ids"
  [[ -s $ids ]] || return 0
  if ! apply_cmds; then log "kill trace: no apply command yet, $(grep -c . "$ids") wait for wrap"; return 0; fi
  if ! bash "$RUN/trace.sh" kills "$ROOT" --ref "$sha" --logs "$R" --ids "$ids" --apply "$APPLY" --restore "$RESTORE" \
      --budget "${KILL_INC_SECONDS:-60}" >> "$I/job.log" 2>&1; then
    log "kill trace: trace.sh kills failed, see above"
    return 0
  fi
  touch "$K/kills-ran.txt"
  [[ -s $K/kills.tsv ]] || printf 'mutant\tfile\tclassname\tname\n' > "$K/kills.tsv"
  { head -n 1 "$K/kills.tsv"
    awk -F'\t' 'FILENAME == ARGV[1] { r[$1] = 1; next } FNR > 1 && !($1 in r)' "$R/kills-ran.txt" "$K/kills.tsv"
    tail -n +2 "$R/kills.tsv"
  } > "$K/kills.tsv.tmp" && mv "$K/kills.tsv.tmp" "$K/kills.tsv"
  sort -u "$K/kills-ran.txt" "$R/kills-ran.txt" > "$K/kills-ran.tmp" && mv "$K/kills-ran.tmp" "$K/kills-ran.txt"
  { awk -F'\t' 'FILENAME == ARGV[1] { r[$1] = 1; next } !($1 in r)' "$R/kills-ran.txt" "$K/seq.tsv"
    awk -v OFS='\t' -v k="$k" 'NF { print $1, k }' "$R/kills-ran.txt"
  } > "$K/seq.tmp" && mv "$K/seq.tmp" "$K/seq.tsv"
  current_traces
  log "kill trace: $(grep -c . "$R/kills-ran.txt") of $(grep -c . "$ids") traced at ${sha:0:7}"
}

# Install each harness requirements file whose text changed into inc/deps,
# and each harness package.json into inc/deps/js through js-deps.sh, with
# devbox's env for npm. Returns 1, with inc/broken naming the file, when an
# install fails.
deps_sync() {
  local f sum py reqs=() line
  if [[ -n $(cd "$TREE" && find harness -maxdepth 2 -name node_modules -prune -o -name package.json -type f -print -quit 2>/dev/null) ]]; then
    (
      if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null; then eval "$(devbox shellenv -c "$ROOT")"; fi
      # shellcheck source=/dev/null
      . "$here/js-deps.sh" "$TREE/harness" "$I/deps/js"
    ) > "$I/deps-js.log" 2>&1
    f=$?
    cat "$I/deps-js.log" >> "$I/job.log"
    while IFS= read -r line; do log "deps: ${line//"$I"\//inc/}"; done < <(sed -n 's/^js-deps: \(installed .*\)/\1/p' "$I/deps-js.log")
    if [[ $f -ne 0 ]]; then
      broken "mutation: $(sed -n 's/^js-deps: //p' "$I/deps-js.log" | grep -v '^installed ' | tail -n 1), see ${I#"$ROOT"/}/job.log"
      return 1
    fi
  fi
  while IFS= read -r f; do [[ -n $f ]] && reqs+=("$f"); done < <(cd "$TREE" && find harness -maxdepth 2 -name 'requirements*.txt' -type f 2>/dev/null | sort)
  (( ${#reqs[@]} )) || return 0
  sum=$(cd "$TREE" && cat "${reqs[@]}" | sha1sum | cut -c1-40)
  [[ $sum != "$(cat "$I/deps.sha" 2>/dev/null)" ]] || return 0
  py=$I/work/.venv/bin/python
  [[ -x $py ]] || py=$(command -v python3)
  mkdir -p "$I/deps"
  # The installer: INC_DEPS, else uv, else the copy's pip, else the SUT
  # venv's pip for the same python. In run 11 the copy's venv had no pip and
  # uv wasn't on PATH (testFramer-own.204).
  local how pip=("$py" -m pip) sutpy=$ROOT/.venv/bin/python
  if [[ -n ${INC_DEPS:-} ]]; then how="INC_DEPS"
  elif command -v "${FRAMER_UV:-uv}" >/dev/null; then how="uv"
  elif "$py" -m pip --version >/dev/null 2>&1; then how="the copy's pip"
  elif [[ -x $sutpy ]] && "$sutpy" -m pip --version >/dev/null 2>&1 &&
    [[ $("$sutpy" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) == $("$py" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) ]]; then
    how="the SUT venv's pip" pip=("$sutpy" -m pip)
  else how="the copy's pip"
  fi
  for f in "${reqs[@]}"; do
    case $how in
      INC_DEPS) bash -c "$INC_DEPS \"\$@\"" deps "$I/deps" "$TREE/$f" ;;
      uv) "${FRAMER_UV:-uv}" pip install -q --python "$py" --target "$I/deps" -r "$TREE/$f" ;;
      *) "${pip[@]}" install -q --disable-pip-version-check --target "$I/deps" -r "$TREE/$f" ;;
    esac >> "$I/job.log" 2>&1 || { broken "mutation: couldn't install $f for the harness with $how, see ${I#"$ROOT"/}/job.log"; return 1; }
    log "deps: installed $f into inc/deps with $how"
  done
  echo "$sum" > "$I/deps.sha"
}

# The run's env on top of INC_ENV: inc/deps on PYTHONPATH, and devbox's env
# when the working repo has a devbox.json.
# devbox's env goes first, since it sets PYTHONPATH outright. Loaded after
# INC_ENV, it dropped mutsub's hook and every batch failed on the fixture.
run_env() {
  if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null; then eval "$(devbox shellenv -c "$ROOT")"; fi
  # shellcheck source=/dev/null
  [[ -z ${INC_ENV:-} || ! -f $INC_ENV ]] || { set -a; . "$INC_ENV"; set +a; }
  [[ ! -d $I/deps ]] || export PYTHONPATH="${PYTHONPATH:+$PYTHONPATH:}$I/deps"
  # A JS harness's packages from inc/deps/js, through js-deps.mjs on
  # NODE_OPTIONS, so the preflight, INC_CMD and INC_KILLS run plain node
  # (testFramer-6w8.22). deps_sync installed them, so this installs nothing.
  # shellcheck source=/dev/null
  [[ ! -d $I/deps/js ]] || . "$here/js-deps.sh" "$TREE/harness" "$I/deps/js" >> "$I/job.log" 2>&1 || true
  # Each support package's env.sh, from the copy's harness, as harness/run
  # loads them (testFramer-5o8). In run 12 the first preflight after
  # harness/support/android_db landed failed on "No module named
  # 'android_db'" until the setup agent's second pass added it.
  local e
  set +u
  # shellcheck source=/dev/null
  for e in "$I"/work/harness/support/*/env.sh; do [[ -f $e ]] && . "$e"; done
  set -u
}

# Fold the tool's rows for the ids in IDS into state.tsv at merge seq K,
# leaving out the ids of a batch the stop cut, whose results can be an
# earlier run's. mutbatch.sh --each calls it after each batch, so a job
# that is cut or killed keeps what it ran (testFramer-own.181).
fold() {
  local dir=$1 k=$2 ids=$3
  # shellcheck source=/dev/null
  . "$I/tool.env"
  touch "$dir/cut.txt"
  (
    cd "$I/work" || exit 1
    # shellcheck source=/dev/null
    [[ -z ${INC_ENV:-} || ! -f $INC_ENV ]] || { set -a; . "$INC_ENV"; set +a; }
    bash -c "$INC_RESULTS"
  ) 2>> "$dir/out.log" | bash "$here/mutants.sh" rows "$L/catalog.tsv" <(grep -vxF -f "$dir/cut.txt" "$ids") > "$dir/fold.tsv"
  [[ -s $dir/fold.tsv ]] || return 0
  cat "$dir/fold.tsv" >> "$dir/rows.tsv"
  awk -F'\t' -v OFS='\t' -v k="$k" 'FILENAME == ARGV[1] { new[$1] = $0 OFS k; next } !($1 in new) { print } END { for (i in new) print new[i] }' \
    "$dir/fold.tsv" "$I/state.tsv" > "$I/state.tmp" && mv "$I/state.tmp" "$I/state.tsv"
  python3 "$here/mutprep.py" partial-fold "$I" "$dir" "$dir/fold.tsv" 2>> "$I/job.log" || log "partial-fold failed, see above"
  publish
}

# Mirror TREE's harness into the copy and into the tool's own copy of it,
# mutants/harness, deleting what the tree no longer holds. mutmut copies
# harness into mutants/ and never deletes a file, so in run 10's replay a
# test from the final tree ran at merge 7 and failed its baseline
# (testFramer-own.196). __pycache__ is excluded and deleted, so a dir that
# holds only a cache goes too. results/ is the harness's output and stays.
sync_harness() {
  local dst
  for dst in "$I/work/harness" "$I/work/mutants/harness"; do
    [[ $dst == "$I/work/harness" || -d $I/work/mutants ]] || continue
    mkdir -p "$dst"
    rsync -a --delete --delete-excluded --filter='P results/' --exclude results/ --exclude __pycache__/ "$TREE/harness/" "$dst/" >> "$I/job.log" 2>&1 ||
      log "harness sync into ${dst#"$I"/} failed, see above"
  done
}

# Log each test the job deselected, past Frank's picks, to inc/deselects.tsv:
# merge seq, merge or wrap, test id, reason, run dir. gain.sh names each one
# next to the after score, since a deselected test drops it.
log_deselects() {
  local dir=$1 k=$2 mode=$3
  [[ -s $dir/deselect.txt ]] || return 0
  touch "$dir/deselect-seed.txt" "$dir/deselect-why.txt"
  awk 'FILENAME == ARGV[1] { seed[$0] = 1; next } NF && !($0 in seed) && !s[$0]++' "$dir/deselect-seed.txt" "$dir/deselect.txt" > "$dir/deselected.txt"
  [[ -s $dir/deselected.txt ]] || return 0
  awk -F'\t' -v OFS='\t' -v k="$k" -v mode="$mode" -v d="${dir#"$ROOT"/}" '
    FILENAME == ARGV[1] { if (!($1 in why)) { r = $2; sub(/^round [0-9]+: /, "", r); why[$1] = r }; next }
    { print k, mode, $1, ($1 in why ? why[$1] : "no reason logged"), d }' "$dir/deselect-why.txt" "$dir/deselected.txt" >> "$I/deselects.tsv" 2>/dev/null
  log "deselected for this job's baseline: $(paste -sd' ' "$dir/deselected.txt")"
}

# Run the due ids in the inc copy with the harness at TREE, and fold the
# rows into state.tsv at merge seq K. Prints the newly killed ids to $4.
# A merge job stops before its next batch once wrap writes inc/wrap.stop.
mutate() {
  local q=$1 stop=$2 k=$3 fresh=$4 mode=$5 dir rc why bad stopf=()
  # kill_matrix folds the INC_MTE reports this run writes, and no older ones.
  # A job with no mutant due writes none. In the scala-prep proof, wrap
  # folded the before copy's report, so the SUT's own tests joined the matrix.
  MUTATE_T0=$(date +%s)
  : > "$fresh"
  [[ -s $q ]] || return 0
  dir=$I/run-$(date +%s)-$$
  mkdir -p "$dir"
  : > "$dir/rows.tsv"
  awk -F'\t' '$4 ~ /^(killed|timeout|segfault)$/ { print $1 }' "$I/state.tsv" > "$dir/dead0.txt"
  [[ $mode == wrap ]] || stopf=(--stop-file "$I/wrap.stop" --yield "$FR/logs")
  # A merge job's batches stay small, since a gate suite stops a running
  # batch and its work is lost. In the run 12 roll-forward batches grew to
  # 320 mutants and ran 4 minutes before a gate suite stopped them.
  local bsecs=${MUTATION_INC_BATCH_SECONDS:-30} growth=2 bmax=${MUTATION_INC_BATCH_MAX:-60}
  [[ $mode != wrap ]] || { bsecs=${MUTATION_WRAP_BATCH_SECONDS:-60}; growth=4; bmax=''; }
  sync_harness
  # Each job deselects from a fresh list, seeded only with Frank's picks.
  # In run 10's replay a stale test failed one job's baseline, and the
  # shared list kept the only Android export test out of every later job
  # and the wrap (testFramer-own.196).
  grep -v '^[[:space:]]*$' "$FR/deselect.txt" > "$dir/deselect.txt" 2>/dev/null || : > "$dir/deselect.txt"
  cp "$dir/deselect.txt" "$dir/deselect-seed.txt"
  (
    cd "$I/work" || exit 1
    run_env
    bash "$here/deselect-loop.sh" "$dir/deselect.txt" "$dir/rounds.log" --until "$stop" --abort "${INC_ABORT:-}" -- \
      env MUTBATCH_GROWTH="$growth" MUTBATCH_MAX="$bmax" bash "$here/mutbatch.sh" "$q" "$stop" "$dir" --abort "${INC_ABORT:-}" "${stopf[@]}" --batch-secs "$bsecs" \
        --each "bash $(printf %q "$here/mutinc.sh") _fold $(printf %q "$ROOT") $(printf %q "$dir") $k" -- bash -c "$INC_CMD \"\$@\"" mutinc
  ) > "$dir/out.log" 2>&1
  rc=$?
  touch "$dir/ran.txt" "$dir/cut.txt"
  log_deselects "$dir" "$k" "$mode"
  # Tests that didn't collect make every mutant read no-tests, so the run
  # counts for nothing (testFramer-own.161).
  why=$(sed -n "s/^batch [0-9]*: the tests didn't collect, exit [0-9]*, nothing recorded: //p" "$dir/batches.txt" 2>/dev/null | head -n 1)
  if [[ $rc -eq 65 || -n $why ]]; then
    : > "$fresh"
    broken "mutation: the harness tests didn't collect, so no mutant ran: ${why:-see ${dir#"$ROOT"/}/rounds.log}, see ${dir#"$ROOT"/}/rounds.log"
    say "FAILED: the harness tests didn't collect, so no mutant ran: ${why:-see ${dir#"$ROOT"/}/rounds.log}. $(grep -c . "$q") mutants wait"
    return 1
  fi
  # A batch the tool failed, past its baseline, leaves results from an
  # earlier run. On the fixture mutmut's stats run raised
  # BadTestExecutionCommandsException and printed the before copy's.
  bad=$(grep -E '^batch [0-9]+: [0-9]+ mutants in .*, exit [1-9]' "$dir/batches.txt" 2>/dev/null | grep -vc 'cut by the stop')
  if [[ ${bad:-0} -gt 0 ]]; then
    : > "$fresh"
    why=$(tr '\r' '\n' < "$dir/rounds.log" | grep -m1 -E '^[A-Za-z_.]*(Error|Exception): |^E +' | cut -c1-200)
    why="the tool failed $bad of $(grep -cE '^batch [0-9]+: ' "$dir/batches.txt") batches, so no row counts: ${why:-see ${dir#"$ROOT"/}/rounds.log}"
    broken "mutation: $why, see ${dir#"$ROOT"/}/rounds.log"
    say "FAILED: $why. $(grep -c . "$q") mutants wait"
    return 1
  fi
  # The batches folded as they ended. This fold catches any the tool ran
  # before a deselect round restarted it.
  fold "$dir" "$k" "$dir/ran.txt"
  sort -u "$dir/rows.tsv" -o "$dir/rows.tsv"
  awk -F'\t' -v k="$k" 'FILENAME == ARGV[1] { d[$1] = 1; next } $7 == k && $4 ~ /^(killed|timeout|segfault)$/ && !($1 in d) { print $1 }' \
    "$dir/dead0.txt" "$I/state.tsv" > "$fresh"
  log "mutants: $(cut -f1 "$dir/rows.tsv" | sort -u | grep -c .) of $(grep -c . "$q") run in ${dir#"$I"/}, $(grep -c . "$dir/cut.txt") cut by the stop and still due, $(grep -c . "$fresh") newly killed, tool exit $rc"
  # A tool that ran none of them can't run the harness as it now stands,
  # often after a new layer. post-merge then asks for PHASE inc-setup again.
  if [[ ! -s $dir/rows.tsv && $rc -ne 0 && $rc -ne 124 ]]; then
    broken "mutation: the tool ran 0 of $(grep -c . "$q") and exited $rc, see ${dir#"$ROOT"/}/rounds.log: $(grep -m1 -E "$ABORT_RE" "$dir/rounds.log" 2>/dev/null | cut -c1-200)"
  elif [[ -s $dir/rows.tsv ]]; then
    unbreak mutation
  fi
}

# The env prefix for a command run like mutmut's tests, from INC_CMD up to
# `mutmut run`. A path to mutmut, as in `.venv/bin/mutmut run`, or a python
# that runs it with -m, becomes that dir on PATH, resolved from inc/work. In
# run 11 the prefix ended in `.venv/bin/`, so every matrix run was
# `.venv/bin/ python3` and failed with "Is a directory" (testFramer-own.205).
kills_env() {
  local p=${1%%mutmut run*} dir='' re_py='^(.*[[:space:]&;|(])?([^[:space:]&;|(]*python[0-9.]*)[[:space:]]+-m[[:space:]]+$' re_dir='^(.*[[:space:]&;|(])?([^[:space:]&;|(]*/)$'
  if [[ $p =~ $re_py ]]; then
    p=${BASH_REMATCH[1]} dir=${BASH_REMATCH[2]}
    if [[ $dir == */* ]]; then dir=${dir%/*}/; else dir=''; fi
  elif [[ $p =~ $re_dir ]]; then
    p=${BASH_REMATCH[1]} dir=${BASH_REMATCH[2]}
  fi
  if [[ -n $dir ]]; then
    # shellcheck disable=SC2016 # expanded where the prefix runs
    [[ $dir == /* ]] || dir='$PWD/'$dir
    p="${p}PATH=\"${dir%/}:\$PATH\" "
  fi
  printf '%s' "$p"
}

# Fail the job on the preflight: inc/broken, the job log and stdout name why.
preflight_fail() {
  local n
  broken "mutation: preflight: $1"
  # grep -c prints 0 and exits 1 on an empty queue, so no "|| echo 0".
  n=$(grep -c . "$q" 2>/dev/null)
  say "FAILED: preflight: $1. ${n:-0} mutants wait, and this job scores nothing"
}

# mutmut's default preflight, from the copy's selection as it stands.
pf_default() {
  printf '%s' "cd mutants && MUTANT_UNDER_TEST=framer_preflight python -m pytest --rootdir=. -q -p no:cacheprovider $(python3 "$here/mutprep.py" args "$I/work" 2>/dev/null) --junitxml=\"\$JUNIT\""
}

# The file suffixes the mutation tool runs tests from: INC_TEST_EXT, else
# the tool's own. Empty when neither says, and then every test counts.
test_exts() {
  if [[ -n ${INC_TEST_EXT:-} ]]; then printf '%s' "$INC_TEST_EXT"; return; fi
  case ${INC_CMD:-} in
    *"mutmut run"*) printf '.py' ;;
    *stryker.py*) printf '.scala .java' ;;
  esac
}

# ", 1 the mutation tool can't run (layer e2e)" for a blind.tsv, or nothing.
blind_note() {
  [[ -s $1 ]] || return 0
  local n l
  n=$(awk -F'\t' 'NF >= 2' "$1" | grep -c .)
  l=$(awk -F'\t' 'NF >= 2 { print $3 }' "$1" | sort -u)
  (( n )) || return 0
  printf ", %d the mutation tool can't run (layer%s %s)" "$n" "$( (( $(grep -c . <<< "$l") > 1 )) && echo s)" "$(paste -sd, <<< "$l" | sed 's/,/, /g')"
}

# Ready the copy (mutprep.py prep), then run every merged harness test once
# in it, unmutated, and return 1 unless each passed (testFramer-own.204).
preflight() {
  # pf_ names, since run_env's devbox env sets out and others. In the
  # run 11 replay the JUnit went to $out, a nix store path.
  local pf_key pf_dir pf_kenv pf_exts pf_note pf_head pf_list pf_more
  # Local, so mutmut's default is built again on each call from the
  # selection prep just set. In the run 12 roll-forward a job's second pass
  # kept the first pass's command, without harness/e2e, and failed.
  local INC_PREFLIGHT=${INC_PREFLIGHT:-}
  sync_harness
  python3 "$here/mutprep.py" prep "$I/work" 2>&1 | while IFS= read -r line; do log "$line"; done
  pf_key=$({ git -C "$TREE" rev-parse HEAD:harness 2>/dev/null; cat "$I/tool.env" "$I/work/pyproject.toml" "$I/deps.sha" "$FR/deselect.txt" "$FR/slow.txt" 2>/dev/null; } | sha1sum | cut -c1-40)
  if [[ $pf_key == "$(cat "$I/preflight.ok" 2>/dev/null)" ]]; then
    log "preflight: nothing changed since it passed, so it isn't rerun"
    return 0
  fi
  rm -f "$I/preflight.ok"
  # mutmut's default: pytest in mutants/ with its args, and its switch set to
  # a name that matches no mutant, so every function runs its original code
  # from mutants/, as in a mutant run.
  if [[ -z ${INC_PREFLIGHT:-} && ${INC_CMD:-} == *"mutmut run"* ]]; then
    INC_PREFLIGHT=$(pf_default)
  fi
  if [[ -z ${INC_PREFLIGHT:-} ]]; then
    preflight_fail "tool.env has no INC_PREFLIGHT, so nothing proves the copy runs the harness"
    return 1
  fi
  pf_dir=$I/preflight/$(date +%s)-$$
  mkdir -p "$pf_dir"
  python3 "$RUN/trace.py" tests "$TREE" > "$pf_dir/tests.tsv" 2>/dev/null
  if [[ ! -s $pf_dir/tests.tsv ]]; then : > "$I/blind.tsv"; log "preflight: no merged harness test yet, so nothing to prove"; return 0; fi
  # Only the tests the tool can run (testFramer-own.227). The rest ran in
  # no mutation run, and inc/blind.tsv names them.
  pf_exts=$(test_exts)
  if [[ -n $pf_exts ]]; then
    python3 "$here/mutprep.py" split "$pf_dir/tests.tsv" "$pf_dir/blind.tsv" --ext "$pf_exts" > "$pf_dir/run.tsv"
  else
    cp "$pf_dir/tests.tsv" "$pf_dir/run.tsv" && : > "$pf_dir/blind.tsv"
  fi
  cp "$pf_dir/blind.tsv" "$I/blind.tsv"
  pf_note=$(blind_note "$I/blind.tsv")
  if [[ ! -s $pf_dir/run.tsv ]]; then
    log "preflight: no merged test the mutation tool can run${pf_note}, so nothing to prove"
    echo "$pf_key" > "$I/preflight.ok"
    unbreak "mutation: preflight"
    return 0
  fi
  pf_kenv=${INC_KILLS_ENV:-}
  [[ -n $pf_kenv || ${INC_CMD:-} != *"mutmut run"* ]] || pf_kenv=$(kills_env "$INC_CMD")
  (
    cd "$I/work" || exit 1
    run_env
    # shellcheck disable=SC2090 # a command string for bash -c
    export INC_PREFLIGHT JUNIT=$pf_dir/junit.xml
    timeout "${MUTATION_PREFLIGHT_SECONDS:-900}" bash -c "$pf_kenv bash -c \"\$INC_PREFLIGHT\""
  ) > "$pf_dir/run.log" 2>&1
  if python3 "$here/mutprep.py" check "$pf_dir/run.tsv" "$pf_dir/junit.xml" --skip "$FR/deselect.txt" --skip "$FR/slow.txt" --blind "$pf_dir/blind.tsv" > "$pf_dir/check.txt" 2>&1; then
    log "$(head -n 1 "$pf_dir/check.txt" | sed 's/^PREFLIGHT: /preflight: /')"
    echo "$pf_key" > "$I/preflight.ok"
    unbreak "mutation: preflight"
    return 0
  fi
  pf_head=$(sed -n '1s/^PREFLIGHT: FAILED, //p' "$pf_dir/check.txt")
  # A test id is file::name, with ::Class parts between. A node:test name
  # holds spaces, so the id runs to the first ": " after its last "::".
  pf_list=$(sed -nE 's/^  ([^:]+(::[^:]+)+): (.*)$/\1 (\3)/p' "$pf_dir/check.txt" | head -n 5 | awk '{ printf "%s%s", (NR > 1 ? ". " : ""), $0 }')
  pf_more=$(( $(grep -c '^  ' "$pf_dir/check.txt") - 5 ))
  (( pf_more > 0 )) || pf_more=0
  if [[ -z $pf_list ]]; then
    pf_list=$(tr '\r' '\n' < "$pf_dir/run.log" | grep -m1 -E '^E +|(Error|Exception): ' | cut -c1-200)
    pf_list=${pf_list:-see ${pf_dir#"$ROOT"/}/run.log}
  fi
  preflight_fail "${pf_head:-it failed}: $pf_list$( (( pf_more )) && echo ". $pf_more more in ${pf_dir#"$ROOT"/}/check.txt"), see ${pf_dir#"$ROOT"/}/check.txt"
  if [[ -z $pf_exts ]] && grep -q "didn't run, not in the JUnit" "$pf_dir/check.txt"; then
    say "tool.env has no INC_TEST_EXT, so the preflight wants every merged test. Set it to the file suffixes the tool runs, and the rest are named as tests it can't run"
  fi
  return 1
}

# The per-test kill matrix (testFramer-own.195, killmatrix.py). A merge job
# runs the mutants on its new tests' lines against those tests, one mutant
# at a time, for KILL_MATRIX_SECONDS (default 120) or to the job's stop.
# Wrap tops up each test whose sample is under trace.py's floor. tool.env's
# INC_KILLS runs the given test ids with $MUTANT active and writes JUnit to
# $JUNIT. INC_KILLS_ENV, a command prefix, sets up its env. For mutmut both
# default from INC_CMD: its prefix up to `mutmut run`, and pytest in
# mutants/ with MUTANT_UNDER_TEST, the switch mutmut's trampolines read.
kill_matrix() {
  # Names with a km_ prefix, since run_env's devbox env sets out and others.
  local mode=$1 stop=$2 k=$3 fresh=$4 X=$I/matrix km_tests km_out km_end b kenv
  mkdir -p "$X"
  if [[ -z ${INC_KILLS:-} && ${INC_CMD:-} == *"mutmut run"* ]]; then
    # mutmut's own pytest_add_cli_args go too. Run 10's harness has a
    # test_pattern.py in two layers, which only --import-mode=importlib collects.
    b=$(python3 - "$I/work/pyproject.toml" <<'PY' 2>/dev/null
import shlex, sys, tomllib
with open(sys.argv[1], "rb") as f:
    args = tomllib.load(f).get("tool", {}).get("mutmut", {}).get("pytest_add_cli_args", [])
print(" ".join(shlex.quote(a) for a in args))
PY
)
    # shellcheck disable=SC2089 # expanded by killmatrix.py's bash -c
    INC_KILLS="cd mutants && MUTANT_UNDER_TEST=\"\$MUTANT\" python -m pytest -q -p no:cacheprovider ${b:+$b }--junitxml=\"\$JUNIT\""
    INC_KILLS_ENV=${INC_KILLS_ENV:-$(kills_env "$INC_CMD")}
  fi
  # A tool whose own reports name every test that ran against each mutant,
  # as Stryker4s's do, needs no run here (testFramer-own.197). INC_MTE is
  # the folder its per-run reports go to. This job's reports are folded.
  if [[ -z ${INC_KILLS:-} && -n ${INC_MTE:-} ]]; then
    python3 "$here/killmatrix.py" mte "$ROOT" "$k" "$INC_MTE" --since "${MUTATE_T0:-$(date +%s)}" 2>> "$I/job.log" | while IFS= read -r line; do log "$line"; done
    return 0
  fi
  if [[ -z ${INC_KILLS:-} ]]; then log "kill matrix: no INC_KILLS or INC_MTE in tool.env, so TRACE's verdicts rest on trace.sh kills"; return 0; fi
  km_tests=$X/tests-$k.tsv
  if [[ $mode == wrap ]]; then
    python3 "$here/killmatrix.py" short "$ROOT" > "$km_tests" 2>> "$I/job.log"
  else
    : > "$km_tests"
    while IFS=$'\t' read -r _ _ b _; do cat "$I/tests-$b.tsv" 2>/dev/null; done < "$I/job-merges.tsv" >> "$km_tests"
  fi
  [[ -s $km_tests ]] || return 0
  km_out=$X/run-$k-$(date +%s)-$$
  python3 "$here/killmatrix.py" plan "$ROOT" "$km_tests" "$fresh" "$km_out" "$k" >> "$I/job.log" 2>&1 || { log "kill matrix: plan failed, see above"; return 0; }
  [[ -s $km_out/plan.tsv ]] || return 0
  km_end=$(( $(date +%s) + ${KILL_MATRIX_SECONDS:-120} ))
  (( km_end <= stop )) || km_end=$stop
  kenv=${INC_KILLS_ENV:-}
  (
    cd "$I/work" || exit 1
    run_env
    # shellcheck disable=SC2090 # a command string for bash -c
    export INC_KILLS KILL_MATRIX_TEST_SECONDS
    bash -c "$kenv python3 \"\$@\"" killmatrix "$here/killmatrix.py" run "$km_out" "$km_end" "${KILL_MATRIX_JOBS:-2}"
  ) > "$km_out/run.log" 2>&1
  python3 "$here/killmatrix.py" fold "$ROOT" "$km_out" "$k" 2>> "$I/job.log" | while IFS= read -r line; do log "$line"; done
}

# A row in gain/survivor-kills.tsv for each new kill, under the latest
# merge this job processed that reached its file.
note_kills() {
  local fresh=$1 jobs=$2 S=$G/survivor-kills.tsv
  [[ -s $fresh ]] || return 0
  # A wrap pass with no new merge credits the last merge.
  [[ -s $jobs ]] || tail -n 1 "$I/merges.tsv" > "$jobs"
  [[ -f $S ]] || printf '# mutant\tfile\tbead\ttest\tminute\tresult\n' > "$S"
  awk -F'\t' -v OFS='\t' -v b0="${BUILD_START:-0}" '
    FILENAME == ARGV[1] { n = split($5, ff, ","); for (i = 1; i <= n; i++) { by[ff[i]] = $3; at[ff[i]] = $4 }; last = $3; lat = $4; next }
    FILENAME == ARGV[2] { if ($1 !~ /^#/ && NF >= 2) file[$1] = $2; next }
    NF {
      f = file[$1]; b = (f in by) ? by[f] : (("*" in by) ? by["*"] : last); t = (f in by) ? at[f] : (("*" in by) ? at["*"] : lat)
      print $1, f, b, "-", (b0 > 0 ? int((t - b0) / 60) : 0), "killed"
    }' "$jobs" "$G/mutants-before.tsv" "$fresh" >> "$S"
}

# One job: record each new merge and what it reached, then rerun, mutate
# and trace at main's tip. Runs under inc/lock and the suite lock.
job() {
  local mode=$1 budget=$2 sha k jobs fresh q t0 stop n=0 bead m epoch touched pass mstop r bw
  t0=$(date +%s)
  stop=${3:-$(( t0 + budget * 60 ))}
  jobs=$I/job-merges.tsv fresh=$I/fresh.txt q=$I/queue.txt
  for pass in 1 2 3 4 5; do
    sha=$(git -C "$ROOT" rev-parse -q --verify main) || { say "no main branch"; return 1; }
    merges_on "$sha" | awk -F'\t' 'FILENAME == ARGV[1] { done[$2] = 1; next } !($1 in done)' "$I/merges.tsv" - > "$I/new.tsv"
    # A merge job with no new merge still runs what a failed run left due.
    if [[ ! -s $I/new.tsv && ( $mode != wrap || $pass -gt 1 ) ]] && { (( pass > 1 )) || [[ -z $(due_ids 0 | head -n 1) ]] || [[ ! -f $I/tool.env ]]; }; then
      (( pass > 1 )) || say "no new merge on main"
      break
    fi
    : > "$jobs"
    k=$(awk -F'\t' 'END { print $1 + 0 }' "$I/merges.tsv")
    while IFS=$'\t' read -r m bead epoch; do
      [[ -n $m ]] || continue
      k=$((k + 1))
      yield_point "covers"
      touched=$(reach "$m" "$bead")
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$k" "$m" "$bead" "$epoch" "$touched" "$(date +%s)" | tee -a "$jobs" >> "$I/merges.tsv"
      n=$((n + 1))
      log "merge $k $bead ${m:0:7} reached ${touched}"
    done < "$I/new.tsv"
    tree_at "$sha" || { say "couldn't check out ${sha:0:7} at $TREE"; return 1; }
    if [[ -s $I/new.tsv ]]; then
      yield_point "reruns"
      bash "$RUN/trace.sh" reruns "$ROOT" "${TRACE_RERUNS:-3}" --tree "$TREE" --logs "$I/reruns" >> "$I/job.log" 2>&1
    fi
    if [[ ! -f $I/tool.env ]]; then
      say "the inc copy isn't set up (no inc/tool.env), so $(due_ids 1 | grep -c .) mutants wait"
      current_traces
      continue
    fi
    bw=$(before_why)
    if [[ -n $bw ]]; then
      # Wrap's run can't wait for it, so it fails, and wrap names the reason
      # in inc/broken.
      if [[ $mode == wrap ]]; then
        say "FAILED: the before phase isn't done ($bw), so wrap's mutation run ran no mutant"
        current_traces
        return 4
      fi
      say "the before phase isn't done ($bw), so $(due_ids 1 | grep -c .) mutants wait"
      current_traces
      continue
    fi
    # shellcheck source=/dev/null
    . "$I/tool.env"
    if [[ $mode != wrap && -e $I/wrap.stop ]]; then
      say "wrap owns the mutation run now, so $(due_ids 0 | grep -c .) due mutants wait for it"
      current_traces
      break
    fi
    if [[ $mode == wrap ]]; then due_ids 1 > "$q"; else due_ids 0 > "$q"; fi
    if ! deps_sync; then
      say "FAILED: $(sed -n 's/^[0-9]* mutation: //p' "$I/broken" | tail -n 1). $(grep -c . "$q") mutants wait"
      current_traces
      break
    fi
    yield_point "preflight"
    if ! preflight; then current_traces; break; fi
    # A merge job's budget starts with its mutants, so the steps before
    # don't spend it (testFramer-own.206). Wrap keeps its own deadline.
    if [[ $mode == wrap ]]; then mstop=$stop; else mstop=$(( $(date +%s) + budget * 60 )); fi
    # Wrap keeps a quarter of what's left, at most KILL_MATRIX_SECONDS, to
    # top up the kill matrix when a test's sample is short.
    if [[ $mode == wrap && -n $(python3 "$here/killmatrix.py" short "$ROOT" 2>/dev/null | head -n 1) ]]; then
      r=$(( (stop - $(date +%s)) / 4 ))
      (( r < ${KILL_MATRIX_SECONDS:-120} )) || r=${KILL_MATRIX_SECONDS:-120}
      mstop=$(( stop - r ))
    fi
    # Waiting for a gate suite here doesn't spend the mutation budget.
    [[ $mode == wrap ]] || { yield_point "the mutants"; mstop=$(( $(date +%s) + budget * 60 )); }
    if ! mutate "$q" "$mstop" "$k" "$fresh" "$mode"; then current_traces; break; fi
    publish
    note_kills "$fresh" "$jobs"
    # At wrap, framer-run's Trace step runs trace.sh kills --reuse next, so
    # tracing here too would spend wrap's time twice.
    if [[ $mode != wrap && -e $I/wrap.stop ]]; then
      # Wrap waits for this lock, so the kill matrix and trace are its now.
      log "wrap owns the mutation run, so this job skips its kill matrix and kill trace"
      current_traces
      break
    elif [[ $mode != wrap ]]; then
      yield_point "the kill matrix"
      [[ -e $I/wrap.stop ]] || kill_matrix merge "$(( $(date +%s) + ${KILL_MATRIX_SECONDS:-120} ))" "$k" "$fresh"
      # In a subshell, since apply_cmds loads devbox's env. In the run 11
      # replay that env broke git for the job's next pass ("no main branch").
      yield_point "the kill trace"
      [[ -e $I/wrap.stop ]] || ( trace_kills "$sha" "$k" "$fresh" )
    else
      kill_matrix wrap "$stop" "$k" "$fresh"
      current_traces
    fi
    say "job at ${sha:0:7}: $(grep -c . "$I/new.tsv") new merges, $(grep -c . "$q") due, $(due_ids "$([[ $mode == wrap ]] && echo 1 || echo 0)" | grep -c .) still due, $(grep -c . "$fresh") newly killed, $(( $(date +%s) - t0 ))s"
  done
  if [[ -f $RUN/explore.py ]]; then python3 "$RUN/explore.py" "$ROOT" > /dev/null 2>> "$I/job.log" || log "explore.py failed"; fi
  return 0
}

status() {
  local q r k d dw bad p
  q=$(grep -c . "$L/before/ran.txt" 2>/dev/null || true)
  touch "$I/partial.tsv"
  # A live mutant run while a merged test was left out isn't run yet.
  r=$(awk -F'\t' 'FILENAME == ARGV[1] { p[$1] = 1; next } NF >= 7 && !(($1 in p) && $4 !~ /^(killed|timeout|segfault)$/)' "$I/partial.tsv" "$I/state.tsv" | grep -c . || true)
  p=$(awk -F'\t' 'FILENAME == ARGV[1] { p[$1] = 1; next } NF >= 7 && ($1 in p) && $4 !~ /^(killed|timeout|segfault)$/' "$I/partial.tsv" "$I/state.tsv" | grep -c . || true)
  k=$(awk -F'\t' '$4 ~ /^(killed|timeout|segfault)$/' "$I/state.tsv" | grep -c . || true)
  d=$(due_ids 0 | grep -c . || true)
  dw=$(due_ids 1 | grep -c . || true)
  bad=$(sed -n 's/^[0-9]* mutation: //p' "$I/broken" 2>/dev/null | tail -n 1)
  echo "mutinc: $(grep -c . "$I/merges.tsv" || true) merges processed, ${r:-0} of ${q:-0} after-queue mutants run, ${k:-0} killed, ${d:-0} due now, ${dw:-0} due at wrap$( (( ${p:-0} > 0 )) && echo ", $p ran with a merged test left out and $( (( p == 1 )) && echo is || echo are) due again")$(blind_note "$I/blind.tsv" | sed 's/^, 1 the/, 1 merged test the/; s/^, \([0-9]*\) the/, \1 merged tests the/')$([[ -f $I/tool.env ]] || echo ", copy not set up")${bad:+, FAILED: $bad}"
}

case $cmd in
  merge)
    [[ $# -eq 0 ]] || usage
    # One job runs and at most one waits. The waiter reads main's tip once
    # it runs, so it covers every merge that landed while it waited.
    exec {qfd}>> "$I/wait.lock"
    flock -n "$qfd" || { echo "mutinc: a job is already queued, it will take this merge"; exit 0; }
    exec {lfd}>> "$I/lock"
    flock -w "${MUTATION_INC_WAIT:-1800}" "$lfd" || { echo "mutinc: the running job held the lock past ${MUTATION_INC_WAIT:-1800}s"; exit 1; }
    exec {qfd}>&-
    # Wrap takes every merge left, so a job that gets the lock while wrap
    # owns the run, or after a wrap that failed, does nothing. In run 12 a
    # queued job ran on after "run over" (testFramer-ks5).
    if [[ -e $I/wrap.stop ]]; then
      log "wrap owns the mutation run, so this merge job does nothing"
      echo "mutinc: wrap owns the mutation run, so this merge job does nothing"
      exit 0
    fi
    # A gate suite waiting for the suite lock goes first. In the run 12
    # roll-forward a queued job took the lock as the last one yielded, and
    # spent 25 s on covers, reruns and preflight before it yielded too.
    for _ in $(seq 600); do gate_waits || break; sleep 1; done
    nice -n "${MUTATION_INC_NICE:-10}" bash "$here/suite-lock.sh" "$ROOT" mutation-inc --wait "${MUTATION_INC_WAIT:-1800}" --defer "$FR/logs" -- \
      bash "$0" _job "$ROOT" merge "${MUTATION_INC_BUDGET:-5}" ;;
  wrap)
    b=$MUTATION_AFTER_BUDGET
    if [[ ${1:-} == --budget ]]; then [[ ${2:-} =~ ^[0-9]+$ ]] || usage; b=$2; fi
    [[ -f $I/tool.env ]] || { echo "mutinc: the inc copy was never set up (no $I/tool.env). Run PHASE after."; exit 3; }
    t0=$(date +%s)
    # Waiting for a merge job or a gate suite to let go comes out of
    # MUTATION_WRAP_LOCK_WAIT, not the mutation budget, whose clock starts
    # once the job runs. In run 12 wrap waited inside its 2-minute budget,
    # timed out and never wrote wrap.done, so gain.md had no after score
    # (testFramer-ks5).
    lw=${MUTATION_WRAP_LOCK_WAIT:-120}
    rm -f "$I/wrap.done"
    echo "$(( t0 + 2 * lw + b * 60 ))" > "$I/wrap.stop"
    rc=0
    flock -w "$lw" "$I/lock" \
      bash "$here/suite-lock.sh" "$ROOT" mutation-inc --wait "$lw" -- bash "$0" _job "$ROOT" wrap "$b" 2>> "$I/job.log" || rc=$?
    if ((rc != 0)); then
      # wrap.stop stays, so no merge job starts after the run. gain.md says
      # why there's no after score instead of "pending".
      case $rc in
        1) why="the copy's lock stayed held past ${lw}s" ;;
        4) why="the before phase isn't done: $(before_why)" ;;
        75) why="the suite lock stayed held past ${lw}s, see job.log for its holder" ;;
        *) why="the run exited $rc, see job.log" ;;
      esac
      broken "mutation: wrap's mutation run didn't finish: $why"
      if [[ -f $FR/gain.md && -f $G/harness.tsv ]] && bash "$RUN/gain.sh" "$FR" > "$FR/gain.md.tmp" 2>> "$I/job.log"; then
        mv "$FR/gain.md.tmp" "$FR/gain.md"
      else
        rm -f "$FR/gain.md.tmp"
      fi
      status
      echo "mutinc: FAILED: wrap's mutation run didn't finish: $why" | tee -a "$I/job.log"
      exit 1
    fi
    unbreak "mutation: wrap's mutation run didn't finish"
    # gain.md gives no after score until this run ends, so write it now.
    date +%s > "$I/wrap.done"
    rm -f "$I/wrap.stop"
    if [[ -f $FR/gain.md && -f $G/harness.tsv ]]; then
      if bash "$RUN/gain.sh" "$FR" > "$FR/gain.md.tmp" 2>> "$I/job.log"; then
        mv "$FR/gain.md.tmp" "$FR/gain.md"
        log "gain.md rewritten after wrap's mutation run"
      else
        rm -f "$FR/gain.md.tmp"
        log "gain.sh failed after wrap's mutation run, so gain.md is stale, see above"
      fi
    fi
    status
    echo "mutinc: wrap took $(( $(date +%s) - t0 ))s" | tee -a "$I/job.log" ;;
  preflight)
    [[ $# -eq 0 ]] || usage
    [[ -f $I/tool.env ]] || { echo "mutinc: the inc copy was never set up (no $I/tool.env)"; exit 3; }
    exec {lfd}>> "$I/lock"
    flock -w "${MUTATION_INC_WAIT:-1800}" "$lfd" || { echo "mutinc: the running job held the lock past ${MUTATION_INC_WAIT:-1800}s"; exit 4; }
    rm -f "$I/preflight.ok"
    rc=0
    nice -n "${MUTATION_INC_NICE:-10}" bash "$here/suite-lock.sh" "$ROOT" mutation-inc --wait "${MUTATION_INC_WAIT:-1800}" -- \
      bash "$0" _preflight "$ROOT" || rc=$?
    case $rc in 0|1) exit "$rc" ;; 75) exit 4 ;; *) exit 1 ;; esac ;;
  _preflight)
    sha=$(git -C "$ROOT" rev-parse -q --verify main) || { say "no main branch"; exit 1; }
    tree_at "$sha" || { say "couldn't check out ${sha:0:7} at $TREE"; exit 1; }
    # shellcheck source=/dev/null
    . "$I/tool.env"
    # preflight_fail counts the mutants waiting in the queue.
    q=$I/queue.txt
    due_ids 0 > "$q"
    if ! deps_sync; then
      say "FAILED: $(sed -n 's/^[0-9]* mutation: //p' "$I/broken" | tail -n 1)"
      exit 1
    fi
    if preflight; then say "preflight: $(tail -n 1 "$I/job.log" | sed 's/^[0-9:]* preflight: //') at ${sha:0:7}"; exit 0; fi
    exit 1 ;;
  _job) job "$1" "$2" "${3:-}" ;;
  _fold) fold "$1" "$2" "$3" ;;
  _kenv) kills_env "${1:-}" ;;
  _pfdefault) pf_default ;;
  due)
    if [[ ${1:-} == --all ]]; then due_ids 1; else due_ids 0; fi ;;
  status) status ;;
  *) usage ;;
esac

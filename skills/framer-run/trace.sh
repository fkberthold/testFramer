#!/usr/bin/env bash
# The measured runs behind the trace table, at wrap. trace.py joins them.
# usage: trace.sh covers ROOT --run CMD [--budget S] [--tests FILE] [--logs DIR] [--reuse DIR] [--support DIR]
#        trace.sh reruns ROOT [N] [--tree DIR] [--logs DIR] [--reuse DIR]
#        trace.sh kills ROOT --apply CMD --restore CMD | --mutate COPY [--test-ids FILE] [--ids FILE] [--budget S] [--layers "L ..."] [--ref REF] [--logs DIR] [--reuse DIR]
#        trace.sh table ROOT
#        trace.sh wrap ROOT [--left S]
#
# covers runs each harness test alone under coverage, for a harness that
# reaches the SUT through a server or a subprocess, where coverage
# contexts see nothing. For each test it runs CMD with TEST_FILE, TEST_NAME
# (Class::name for a method), OUT (the report path to write, .json for
# coverage.py, else lcov) and ROOT set, then writes covers.tsv. A tool that
# writes Cobertura or scoverage XML pipes it through framer-recon/covxml.py
# into lcov at OUT, so every per-test reader stays on two formats. Each
# report then goes through covnorm.py: its extension follows its content,
# and a file in a copy of the SUT, as a cover-run in the mutation copy
# names it, gets its sut/ path. It stops starting tests after --budget
# seconds (default TRACE_COVER_SECONDS, else 180), still reuses reports for
# the rest, and names the tests it didn't run.
#
# reruns runs harness/run on main N times (default TRACE_RERUNS, else 3),
# keeps each run's log and JUnit under .framer/logs/trace/, and writes
# reruns.tsv: runs and passes per test case. JUnit makes it work for any tool.
#
# kills adds a git worktree of main at .framer/wt/trace, runs its harness
# once with no mutant, then once per mutant, and writes kills.tsv: each
# test that failed under a mutant after passing with none. A mutant tool
# stops at the first failing test, so its own results can't say which test
# killed what. For each mutant it runs CMD from --apply with MUTANT,
# MUTANT_FILE (sut/...), TREE and ROOT set. CMD puts that one mutant into
# $TREE/$MUTANT_FILE. After the run it resets the tree's sut/ with git and
# runs --restore, which undoes anything --apply did outside the tree. The
# mutants are the killed rows of .framer/gain/mutants-harness.tsv, since a
# mutant the harness never killed has no killer, else every row of
# mutants-before.tsv, spread across files in proportion to their counts, or
# the ids in --ids in their order. It stops starting mutants after
# --budget seconds (default TRACE_KILL_SECONDS, else 240). The first always runs.
# kill-results.tsv holds each test's result under each mutant. A mutant
# whose apply failed or, for mutmut, changed code outside its function,
# or whose tests failed to collect, is not run (testFramer-own.209). It
# goes in kills-notrun.tsv with why and stays out of kills-ran.txt. The
# default apply for a mutmut copy is mutapply.py, as $MUTAPPLY. For a
# StrykerJS lane's mte reports it's stryker.py apply, as $STRYKERPY.
# A mutant applied this way is plain source in the tree, so a test that runs
# the SUT as a subprocess or a server sees it too. That's why this needs no
# mutsub.sh hook, which only matters for mutmut's own trampoline runs. The
# worktree's harness/run puts its own sut/ ahead of the shared install, so
# the mutant is what the tests import. Pass --apply in single quotes and
# never through devbox run, which expands $MUTANT before this script sees
# it. An --apply that never reads $MUTANT stops with exit 2.
# --ref runs a branch in place of main, and --logs writes its files to DIR
# in place of .framer/logs/trace/, with the worktree at .framer/wt/kill-<DIR
# name>. The gate's kill check for a survivor bead (testFramer-own.122) uses
# both, so it runs the bead's new test and leaves wrap's trace alone.
#
# Per merge (testFramer-own.149), mutinc.sh runs each of these with --logs
# under .framer/logs/mutation/inc, so wrap reuses what is still current.
# covers --tests runs only the file TAB name rows given, and each report
# keeps its test file's blob id. covers --reuse DIR copies a report under
# DIR whose test file has the same blob on main. reruns --tree runs that
# checkout's harness and writes reruns.tree, its harness tree id. reruns
# --reuse DIR copies DIR/reruns.tsv when that id is main's. kills --reuse
# DIR keeps DIR/kills.tsv rows for the mutants in DIR/current.txt and runs
# the rest, under TRACE_KILL_REUSE_SECONDS (default 60) unless --budget.
# kills holds .framer/logs/mutation/apply.lock from --apply to --restore,
# so two runs never apply in one mutation copy at once. The harness runs
# after the restore, on a saved copy of the mutated file.
#
# kills --mutate COPY is for a tool with no apply-mutant, as PIT, which
# mutates bytecode (testFramer-2fw.14). It copies the mutation copy COPY
# to the worktree's path plus -copy, with the worktree's harness/ in place
# of COPY's, so the run sees the ref's tests. Then it calls the mutate verb
# from there once a test, with --tests harness, that one test in
# --test-ids, and every mutant. A status line names no killer, so one test
# a call is how a kill gets its test. The tests are --test-ids FILE
# (file::name lines), else every test trace.py finds in the worktree. It
# stops starting tests after --budget seconds. The first always runs. Each
# call stops after the budget left, at least TRACE_MUTANT_SECONDS. It
# writes the files the apply path does, through trace.py kills-mutate.
# The copy stays, so the next check on the ref copies only what changed.
#
# table runs trace.py table, which writes harness/TRACE.md and harness/trace.tsv.
# It also reads the kill matrix mutinc.sh builds per merge and the gate's
# kill checks. A weak or redundant verdict needs TRACE_KILL_MIN live
# mutants on the test's own lines run against it (default 20,
# testFramer-own.195 and .208).
#
# wrap is the one call wrap makes. It runs covers, reruns and kills from the
# run's own commands, then the table, and logs each step to wrap.log. Covers
# uses .framer/cover-run, else the gain run's test contexts. Per-test
# covers then give harness-alone coverage (covunion.py): .framer/gain/
# harness.tsv and .framer/logs/gain/harness.json, so gain.sh runs after
# this. A test with no report makes that a lower bound and the exit 1. Kills uses
# .framer/kill-apply and kill-restore, else mutmut's in the mutation copy,
# else MTE_APPLY over a StrykerJS lane's mte reports, else, with
# apply-mutant written missing and mutate present, kills --mutate in the
# per-merge copy (testFramer-2fw.14).
# Each reuses the per-merge traces under .framer/logs/mutation/inc. The time
# is --left, else what run.env's clock leaves before CHECK_STOP plus
# WRAP_MINUTES, less WRAP_DOCS_SECONDS plus 60 for the docs pass. Covers gets
# 35% of it and kills what the reruns leave, each capped at its own default,
# with a 30 s floor. A step it can't run prints NOT MEASURED and the reason,
# goes in wrap.tsv as not measured, and makes the exit 1. In run 10 the
# session skipped all three as "cut for time" with 8 minutes left, and
# PRESENT said "0 of 23 redundant" (testFramer-own.183).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# The run's verbs, when recon wrote them (testFramer-2fw.6).
VERBS=$here/../framer-verbs/verbs.sh
# framer.sh's copy, for a StrykerJS lane's mte reports (testFramer-6w8.21).
# shellcheck disable=SC2016 # expanded by kills, not here
MTE_APPLY='python3 "$STRYKERPY" apply "$ROOT/.framer/logs/mutation/m-*.json" "$ROOT/.framer/logs/mutation/work/reports/**/*.json" "$ROOT/.framer/logs/mutation/inc/**/reports/*.json" "$MUTANT" "$TREE/$MUTANT_FILE"'
mte_reports() {
  local M=$1/.framer/logs/mutation
  local -a reps
  (shopt -s globstar nullglob; reps=("$M"/m-*.json "$M"/work/reports/**/*.json "$M"/inc/**/reports/*.json); ((${#reps[@]})))
}
usage() { sed -n '3,7p' "$0" >&2; exit 2; }
[[ $# -ge 2 ]] || usage
cmd=$1 ROOT=${2%/}
[[ $ROOT == /* ]] || { echo "trace: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
shift 2
L=$ROOT/.framer/logs/trace
mkdir -p "$L"
# shellcheck source=/dev/null
[[ -f $ROOT/.framer/run.env ]] && . "$ROOT/.framer/run.env"
# The kill sample a weak or redundant verdict needs (trace.py, default 20).
[[ -z ${TRACE_KILL_MIN:-} ]] || export TRACE_KILL_MIN

# Two pytest plugins load in every covers and kills run. framer_seed seeds
# Hypothesis, so a property test tries the same examples, and kills the
# same mutants, each time (testFramer-own.174). framer_subcov names the
# folder coverage runs from, for a child's startup hook (subcov_hook). Each
# does nothing when its tool is absent, and other tools never read
# PYTEST_PLUGINS.
seed_env() {
  export PYTHONPATH="$here/plugins${PYTHONPATH:+:$PYTHONPATH}"
  export PYTEST_PLUGINS="framer_seed,framer_subcov${PYTEST_PLUGINS:+,$PYTEST_PLUGINS}"
}

# The SUT's venv at $1/.venv may start no coverage of its own, yet a test
# runs its CLI as a child. Coverage's subprocess patch then measures
# nothing there, as for 7 of run 9's CLI tests (testFramer-own.172). This
# writes a startup hook into that venv's site-packages. It acts only when
# coverage asked for child processes and framer_subcov named the folder
# coverage runs from, so outside a cover run it does nothing.
subcov_hook() {
  local py=$1/.venv/bin/python site hook
  [[ -x $py ]] || return 0
  site=$("$py" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])' 2>/dev/null) || return 0
  [[ -d $site ]] || return 0
  # shellcheck disable=SC2016 # Python source
  hook='import os, sys; exec("d = os.environ.get(\"FRAMER_COVERAGE_PATH\")\nif d and (os.environ.get(\"COVERAGE_PROCESS_START\") or os.environ.get(\"COVERAGE_PROCESS_CONFIG\")):\n    try:\n        import coverage\n    except ImportError:\n        sys.path.append(d)\n        try:\n            import coverage\n        except ImportError:\n            coverage = None\n    if coverage:\n        coverage.process_startup()")'
  [[ $(cat "$site/framer-subcov.pth" 2>/dev/null) == "$hook" ]] || printf '%s\n' "$hook" > "$site/framer-subcov.pth" 2>/dev/null || true
}

# Install each harness requirements file into $L/deps once per change of
# their text, and print the folder, or nothing with no file. A layer's
# `run` installs its own, so a test run alone needs them here. In run 9 the
# property tests imported hypothesis and recorded no coverage
# (testFramer-own.172). TRACE_DEPS, else mutinc's INC_DEPS, when set, is
# the install command, called with the folder and the file. A failed
# install warns and goes on, and a test that needed it shows as an error.
layer_deps() {
  local f sum py d=$L/deps reqs=() lk
  while IFS= read -r f; do [[ -n $f ]] && reqs+=("$f"); done < <(cd "$ROOT" && find harness -maxdepth 2 -name 'requirements*.txt' -type f 2>/dev/null | sort)
  (( ${#reqs[@]} )) || return 0
  sum=$(cd "$ROOT" && cat "${reqs[@]}" | sha1sum | cut -c1-40)
  exec {lk}>> "$L/deps.lock"
  flock "$lk"
  if [[ $sum != "$(cat "$d.sha" 2>/dev/null)" ]]; then
    py=$ROOT/.venv/bin/python
    [[ -x $py ]] || py=$(command -v python3)
    mkdir -p "$d"
    for f in "${reqs[@]}"; do
      if [[ -n ${TRACE_DEPS:-${INC_DEPS:-}} ]]; then
        bash -c "${TRACE_DEPS:-$INC_DEPS} \"\$@\"" deps "$d" "$ROOT/$f"
      elif command -v uv >/dev/null; then
        uv pip install -q --python "$py" --target "$d" -r "$ROOT/$f"
      else
        "$py" -m pip install -q --disable-pip-version-check --target "$d" -r "$ROOT/$f"
      fi >> "$L/deps.log" 2>&1 || { flock -u "$lk"; echo "covers: couldn't install $f, see $L/deps.log. A test that needs it records no footprint." >&2; return 0; }
    done
    echo "$sum" > "$d.sha"
  fi
  flock -u "$lk"
  echo "$d"
}

# One form for every per-test report, whatever the cover-run wrote: the
# extension its content says, and file keys from the root as sut/..., with
# a copy of the SUT mapped back (covnorm.py, testFramer-own.228).
norm_report() {
  local f
  for f in "$1.json" "$1.info"; do
    [[ -f $f ]] || continue
    python3 "$here/covnorm.py" "$f" "$ROOT" > /dev/null || echo "covers: covnorm.py couldn't read ${f#"$ROOT"/}" >&2
    return 0
  done
}

covers() {
  local run='' budget=${TRACE_COVER_SECONDS:-180} t0 n=0 k=0 total file name ext=json tests='' out=$L reuse='' support=''
  local reused=0 id blob stem skipped=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      --run) run=$2 ;;
      --budget) budget=$2 ;;
      --tests) tests=$2 ;;
      --logs) out=${2%/} ;;
      --reuse) reuse=${2%/} ;;
      --support) support=${2%/} ;;
      *) usage ;;
    esac
    shift 2 || usage
  done
  [[ -n $run ]] || usage
  rm -rf "$out/covers"
  mkdir -p "$out/covers"
  if [[ -n $tests ]]; then
    grep -v '^$' "$tests" > "$out/covers-tests.tsv"
  else
    python3 "$here/trace.py" tests "$ROOT" > "$out/covers-tests.tsv" || return 1
  fi
  total=$(grep -c . "$out/covers-tests.tsv" || true)
  [[ $run == *.info* || $run == *lcov* ]] && ext=info
  # A report under --reuse counts while its test file has the same blob on
  # main. The newest report for a test wins.
  declare -A have=()
  if [[ -n $reuse && -d $reuse ]]; then
    while IFS= read -r stem; do
      stem=${stem%.id}
      if [[ ! -f $stem.blob ]] || { [[ ! -f $stem.json ]] && [[ ! -f $stem.info ]]; }; then continue; fi
      have[$(cat "$stem.id")]=$stem
    done < <(find "$reuse" -path '*/covers/*.id' -printf '%T@ %p\n' 2>/dev/null | sort -n | cut -d' ' -f2-)
  fi
  local deps froot sut_py='' layer
  deps=$(layer_deps) || return 1
  froot=$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && froot=$(dirname "$froot") || froot=$ROOT
  if [[ -f $ROOT/sut/pyproject.toml || -f $ROOT/sut/setup.py || -f $ROOT/sut/setup.cfg ]]; then
    sut_py=$ROOT/sut
    for f in "$ROOT"/sut/src/*/__init__.py "$ROOT"/sut/src/*.py; do [[ -f $f ]] && { sut_py=$ROOT/sut/src; break; }; done
  fi
  subcov_hook "$froot"
  # The working repo's devbox PATH, as harness/run gets it, so a cover-run
  # that calls uv or pytest finds them (testFramer-own.190). In run 12 the
  # first cover-run failed with "uv: command not found" at merges 4 and 5,
  # and both merges reached every mutant. Only PATH comes over, from a
  # subshell: devbox's env also sets names like out, which this function
  # uses for its logs, and it replaces PYTHONPATH.
  if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null; then
    local dpath
    dpath=$(eval "$(devbox shellenv -c "$ROOT" 2>/dev/null)" >/dev/null 2>&1; printf '%s' "$PATH") || dpath=''
    [[ -z $dpath ]] || export PATH="$dpath"
  fi
  mkdir -p "$out/covers/results"
  t0=$(date +%s)
  while IFS=$'\t' read -r file name; do
    k=$((k + 1))
    id="$file::$name"
    blob=$(git -C "$ROOT" rev-parse -q --verify "HEAD:$file" 2>/dev/null || true)
    stem=${have[$id]:-}
    if [[ -n $stem && -n $blob && $(cat "$stem.blob") == "$blob" ]]; then
      cp "$stem.id" "$out/covers/$k.id"
      cp "$stem.blob" "$out/covers/$k.blob"
      if [[ -f $stem.json ]]; then cp "$stem.json" "$out/covers/$k.json"; else cp "$stem.info" "$out/covers/$k.info"; fi
      [[ ! -f $stem.xml ]] || cp "$stem.xml" "$out/covers/$k.xml"
      [[ ! -f $stem.log ]] || cp "$stem.log" "$out/covers/$k.log"
      norm_report "$out/covers/$k"
      reused=$((reused + 1))
      continue
    fi
    # Past the budget a test doesn't run, but a later one can still reuse
    # its report. In auto-scala-1 the loop stopped at the budget, and one
    # test lost a current per-merge report (testFramer-own.228).
    if [[ $n -gt 0 && $(( $(date +%s) - t0 )) -ge $budget ]]; then skipped+=("$id"); continue; fi
    n=$((n + 1))
    echo "$id" > "$out/covers/$k.id"
    [[ -z $blob ]] || echo "$blob" > "$out/covers/$k.blob"
    # The test gets what harness/run and its layer's runner give it: the
    # HARNESS_ and FRAMER_ variables, .framer/test.env, each support env.sh,
    # the tree's SUT first on PYTHONPATH, the layer's requirements and the
    # seed plugin. A run without them failed to collect in run 9, yet wrote
    # a report (testFramer-own.172). pytest's JUnit says whether it ran.
    layer=''
    [[ ! $file =~ (^|/)harness/([^/]+)/ ]] || layer=${BASH_REMATCH[2]}
    (
      export HARNESS_DIR=$ROOT/harness HARNESS_TREE=$ROOT HARNESS_RESULTS=$out/covers/results HARNESS_LAYER=$layer
      export HARNESS_JUNIT=$out/covers/$k.xml FRAMER_ROOT=$froot FRAMER_SUT=$ROOT/sut FRAMER_TREE=$ROOT FRAMER_BEAD=trace-covers
      export PYTEST_ADDOPTS="${PYTEST_ADDOPTS:+$PYTEST_ADDOPTS }--junitxml=$out/covers/$k.xml"
      export TEST_FILE=$file TEST_NAME=$name OUT=$out/covers/$k.$ext ROOT
      seed_env
      [[ -z $deps ]] || export PYTHONPATH="$PYTHONPATH:$deps"
      [[ -z $sut_py ]] || export SUT_PY=$sut_py
      # --support DIR is a bead's harness, whose support code the new tests
      # need. Its env.sh files go after main's, so its paths come first, and
      # the cover-run's own sourcing of main's finds them already set. The
      # first fixture-gap bead's tests couldn't import its new builder
      # (testFramer-28x).
      export COVERS_SUPPORT=$support
      # shellcheck disable=SC2016 # expanded by the inner shell
      bash -c 'set +u
        for e in "$FRAMER_TREE/.framer/test.env" "$HARNESS_DIR"/support/*/env.sh ${COVERS_SUPPORT:+"$COVERS_SUPPORT"/support/*/env.sh}; do [[ -f $e ]] && . "$e"; done
        [[ -z ${SUT_PY:-} ]] || export PYTHONPATH="$SUT_PY:$PYTHONPATH" PYTHONDONTWRITEBYTECODE=1
        set -u
        eval "$1"' covers "$run"
    ) > "$out/covers/$k.log" 2>&1 ||
      echo "covers: the run for $id exited non-zero, see $out/covers/$k.log" >&2
    norm_report "$out/covers/$k"
  done < "$out/covers-tests.tsv"
  python3 "$here/trace.py" covers-reports "$out/covers" "$ROOT" > "$out/covers.tsv" || return 1
  echo "covers: $n of $(( total - reused )) tests run alone${reuse:+, $reused reused}, $(( $(date +%s) - t0 ))s, budget ${budget}s. Logs $out/covers/"
  (( ${#skipped[@]} == 0 )) || echo "covers: ${#skipped[@]} not run, over the budget: $(printf '%s\n' "${skipped[@]}" | paste -sd, - | sed 's/,/, /g'). Each is missing from harness alone."
  # An empty footprint is an error, never a silent zero (testFramer-own.172).
  local bad
  bad=$(awk -F'\t' 'NR > 1 && $7 ~ /^error/ { print $1 ": " $7 }' "$out/covers.tsv")
  if [[ -n $bad ]]; then
    echo "covers: $(grep -c . <<<"$bad") of $(( $(awk -F'\t' 'NR > 1 { print $1 }' "$out/covers.tsv" | sort -u | wc -l) )) tests recorded no footprint. TRACE shows each as an error:" >&2
    printf '%s\n' "$bad" >&2
    return 1
  fi
}

reruns() {
  local n=${TRACE_RERUNS:-3} i t0 dirs=() rc fails=0 tree=$ROOT out=$L reuse='' main
  if [[ ${1:-} =~ ^[0-9]+$ ]]; then n=$1; shift; fi
  while [[ $# -gt 0 ]]; do
    case $1 in
      --tree) tree=${2%/} ;;
      --logs) out=${2%/} ;;
      --reuse) reuse=${2%/} ;;
      *) usage ;;
    esac
    shift 2 || usage
  done
  [[ $n =~ ^[0-9]+$ && $n -ge 1 ]] || usage
  mkdir -p "$out"
  # A tally made on main's harness tree is the one a run now would make.
  main=$(git -C "$ROOT" rev-parse -q --verify main:harness 2>/dev/null || true)
  if [[ -n $reuse && -n $main && -s $reuse/reruns.tsv && $(cat "$reuse/reruns.tree" 2>/dev/null) == "$main" ]]; then
    cp "$reuse/reruns.tsv" "$out/reruns.tsv"
    echo "reruns: reused $reuse/reruns.tsv, made on main's harness tree $main"
    return 0
  fi
  t0=$(date +%s)
  for ((i = 1; i <= n; i++)); do
    rm -rf "$out/rerun-$i"
    mkdir -p "$out/rerun-$i"
    FRAMER_BEAD=trace-rerun-$i "$tree/harness/run" > "$out/rerun-$i.log" 2>&1
    rc=$?
    [[ $rc -eq 0 ]] || fails=$((fails + 1))
    cp "$tree"/harness/results/*.xml "$out/rerun-$i/" 2>/dev/null
    dirs+=("$out/rerun-$i")
  done
  python3 "$here/trace.py" junit "${dirs[@]}" > "$out/reruns.tsv" || return 1
  git -C "$tree" rev-parse -q --verify HEAD:harness > "$out/reruns.tree" 2>/dev/null || rm -f "$out/reruns.tree"
  echo "reruns: $n runs of harness/run, $fails failed, $(( $(date +%s) - t0 ))s. Logs $out/rerun-<n>.log"
}

# id TAB file on stdin, reordered so files take turns in proportion to
# their count: every file's first mutant comes first, then the j-th of a
# file with n sits at (j + 0.5) / n. A budget cut anywhere keeps each file's
# share. In run 8 the file order put all 59 sampled mutants in one of 4
# risk modules, so 12 of 17 tests showed 0 kills (testFramer-own.142).
spread() {
  awk -F'\t' -v OFS='\t' '
    NF >= 2 { if (!($2 in n)) order[++nf] = $2; j = n[$2]++; id[$2, j] = $1 }
    END {
      for (k = 1; k <= nf; k++) {
        f = order[k]
        for (j = 0; j < n[f]; j++) printf "%d\t%.9f\t%d\t%s\t%s\n", (j > 0), (j + 0.5) / n[f], k, id[f, j], f
      }
    }' | sort -t$'\t' -k1,1n -k2,2g -k3,3n | cut -f4,5
}

kills() {
  local apply='' restore='' ids='' budget='' layers='' tree=$ROOT/.framer/wt/trace ref=main logs='' reuse='' mcopy='' tids=''
  while [[ $# -gt 0 ]]; do
    case $1 in
      --ref) ref=$2 ;;
      --logs) logs=$2 ;;
      --apply) apply=$2 ;;
      --restore) restore=$2 ;;
      --mutate) mcopy=${2%/} ;;
      --test-ids) tids=$2 ;;
      --ids) ids=$2 ;;
      --budget) budget=$2 ;;
      --layers) layers=$2 ;;
      --reuse) reuse=${2%/} ;;
      *) usage ;;
    esac
    shift 2 || usage
  done
  if [[ -n $mcopy ]]; then
    [[ -z $apply && -z $restore ]] || usage
    [[ -d $mcopy ]] || { echo "kills: no mutation copy at $mcopy" >&2; return 1; }
  else
    [[ -n $apply && -n $restore && -z $tids ]] || usage
  fi
  # With --reuse the merges already traced most kills, so wrap's own budget
  # is TRACE_KILL_REUSE_SECONDS (default 60) unless --budget says otherwise.
  if [[ -z $budget && -n $reuse ]]; then budget=${TRACE_KILL_REUSE_SECONDS:-60}; fi
  budget=${budget:-${TRACE_KILL_SECONDS:-240}}
  if [[ -n $logs ]]; then
    L=${logs%/}
    tree=$ROOT/.framer/wt/kill-$(basename "$L")
    mkdir -p "$L"
  fi
  # A command that never reads $MUTANT puts the same thing in every run. In
  # run 7 the apply step ran `cd /.framer/logs/mutation/work`: devbox run
  # expands its arguments in its own shell, so the quoted $ROOT, $MUTANT and
  # $TREE were empty before trace.sh saw them (.113).
  # shellcheck disable=SC2016 # the literal text $MUTANT, unexpanded
  if [[ -z $mcopy && $apply != *'$MUTANT'* && $apply != *'${MUTANT'* ]]; then
    # shellcheck disable=SC2016
    echo 'kills: --apply never reads $MUTANT, so a shell expanded it before trace.sh ran.' >&2
    echo 'kills: devbox run does that to its arguments. Run trace.sh with bash, and put devbox run inside --apply.' >&2
    return 2
  fi
  local G=$ROOT/.framer/gain list=$L/kills-ids.tsv
  if [[ -n $ids ]]; then
    awk -F'\t' -v OFS='\t' 'NR == FNR { if ($1 !~ /^#/) f[$1] = $2; next } NF { print $1, f[$1] }' \
      <(cat "$G/mutants-before.tsv" "$G/mutants-harness.tsv" 2>/dev/null) "$ids" > "$list"
  elif [[ -s $G/mutants-harness.tsv ]]; then
    awk -F'\t' -v OFS='\t' '!/^#/ && ($4 == "killed" || $4 == "timeout") { print $1, $2 }' "$G/mutants-harness.tsv" | spread > "$list"
  else
    awk -F'\t' -v OFS='\t' '!/^#/ && NF >= 2 { print $1, $2 }' "$G/mutants-before.tsv" 2>/dev/null | spread > "$list"
  fi
  # A trace mutinc.sh made after a merge stays while no later merge's tests
  # reach its module. Its rows are kept and its mutant isn't run again.
  local keep=$L/kills-kept.tsv nkeep=0
  : > "$keep"
  if [[ -n $reuse && -s $reuse/current.txt ]]; then
    awk -F'\t' 'FILENAME == ARGV[1] { if (NF) cur[$1] = 1; next } FILENAME == ARGV[2] { if ($1 in cur) ran[$1] = 1; next } ($1 in ran)' \
      "$reuse/current.txt" "$reuse/kills-ran.txt" "$list" | cut -f1 > "$L/kills-kept-ids.txt"
    nkeep=$(grep -c . "$L/kills-kept-ids.txt" || true)
    awk -F'\t' 'FILENAME == ARGV[1] { k[$1] = 1; next } FNR > 1 && ($1 in k)' "$L/kills-kept-ids.txt" "$reuse/kills.tsv" > "$keep"
    awk -F'\t' 'FILENAME == ARGV[1] { k[$1] = 1; next } !($1 in k)' "$L/kills-kept-ids.txt" "$list" > "$list.rest"
    mv "$list.rest" "$list"
  fi
  local total
  total=$(grep -c . "$list" || true)
  if [[ $total -eq 0 && -n $reuse ]]; then
    { printf 'mutant\tfile\tclassname\tname\n'; cat "$keep"; } > "$L/kills.tsv"
    cp "$L/kills-kept-ids.txt" "$L/kills-ran.txt" 2>/dev/null || : > "$L/kills-ran.txt"
    echo "kills: 0 of 0 mutants run, $nkeep reused. Logs $L/kills/"
    return 0
  fi
  [[ $total -gt 0 ]] || { echo "kills: no mutants to run. Need .framer/gain/mutants-harness.tsv or mutants-before.tsv" >&2; return 1; }

  git -C "$ROOT" worktree remove --force "$tree" 2>/dev/null
  git -C "$ROOT" worktree add -q --detach "$tree" "$ref" || { echo "kills: couldn't add the worktree $tree" >&2; return 1; }
  rm -rf "$L/kills"
  : > "$L/kills-ran.txt"
  local t0 n=0 lay=() lk saved why crc
  local mt=$G/mutants-before.tsv rc=0 knote=''
  [[ -f $mt ]] || mt=$list
  if [[ -n $mcopy ]]; then
    mkdir -p "$L/kills"
    t0=$(date +%s)
    kills_mutate "$mcopy" "$tids" "$list" "$budget" "$tree" || rc=$?
    if (( rc == 0 )); then
      n=$total knote=" against $(grep -c . "$L/kills/tests.txt") tests"
      [[ ! -s $L/kills/cut.txt ]] || knote+=", $(grep -c . "$L/kills/cut.txt") cut by the budget"
      knote+=" through mutate"
      cut -f1 "$list" > "$L/kills-ran.txt"
      python3 "$here/trace.py" kills-mutate "$L/kills" <(cat "$mt" "$list" "$G/mutants-harness.tsv" 2>/dev/null) "$L" > "$L/kills.tsv" || rc=1
    fi
    git -C "$ROOT" worktree remove --force "$tree"
    [[ $rc -eq 0 ]] || return 1
    kills_tail
    return
  fi
  mkdir -p "$L/kills/base"
  # The default applies, mutapply.py and stryker.py, read these.
  export MUTAPPLY=$here/mutapply.py STRYKERPY=${here%/*}/framer-recon/stryker.py
  read -ra lay <<< "$layers"
  mkdir -p "$ROOT/.framer/logs/mutation"
  exec {lk}>> "$ROOT/.framer/logs/mutation/apply.lock"
  # Python checks a cached .pyc by mtime and size. A mutant copied in within
  # a second of the baseline run, with the same size, as `>` to `<` is,
  # would run the cached original. So no run writes one.
  export PYTHONDONTWRITEBYTECODE=1
  seed_env
  t0=$(date +%s)
  FRAMER_BEAD=trace-kills "$tree/harness/run" "${lay[@]}" > "$L/kills/base.log" 2>&1
  cp "$tree"/harness/results/*.xml "$L/kills/base/" 2>/dev/null
  while IFS=$'\t' read -r id file; do
    [[ -n $id ]] || continue
    if [[ $n -gt 0 && $(( $(date +%s) - t0 )) -ge $budget ]]; then break; fi
    n=$((n + 1))
    mkdir -p "$L/kills/$n"
    echo "$id" > "$L/kills/$n/id"
    # The lock covers apply to restore, so a gate's kill check and a merge's
    # trace never apply in one mutation copy at once. The harness runs after.
    saved=$L/kills/$n/mutant.src why=''
    flock "$lk"
    if ! MUTANT=$id MUTANT_FILE=$file TREE=$tree ROOT=$ROOT bash -c "$apply" > "$L/kills/$n.log" 2>&1; then
      echo "kills: --apply failed for $id, see $L/kills/$n.log" >&2
      why="the apply failed, see ${L#"$ROOT"/}/kills/$n.log"
    fi
    cp "$tree/$file" "$saved" 2>/dev/null || { saved=''; why=${why:-"no $file in the tree after the apply"}; }
    # mutmut 3.8.1's apply takes the first method with the mutant's name in
    # any class. Run 11's kill check put Message.__init__'s mutants into
    # Timing.__init__, and 15 of 66 failed at import (testFramer-own.209).
    # A mutmut apply that changed code outside the mutant's function is not run.
    if [[ -z $why && ( $apply == *mutmut* || $apply == *mutapply* ) ]] && git -C "$tree" show "HEAD:$file" > "$L/kills/$n/orig.src" 2>/dev/null; then
      crc=0
      why=$(python3 "$here/mutapply.py" check "$L/kills/$n/orig.src" "$saved" "$id") || crc=$?
      [[ $crc -eq 1 ]] || why=''
      rm -f "$L/kills/$n/orig.src"
    fi
    git -C "$tree" checkout -q -- sut
    MUTANT=$id MUTANT_FILE=$file TREE=$tree ROOT=$ROOT bash -c "$restore" >> "$L/kills/$n.log" 2>&1 ||
      echo "kills: --restore failed for $id, see $L/kills/$n.log" >&2
    flock -u "$lk"
    if [[ -n $why ]]; then
      echo "$why" > "$L/kills/$n/notrun"
      echo "kills: $id not run: $why" >> "$L/kills/$n.log"
      continue
    fi
    cp "$saved" "$tree/$file"
    find "$tree/sut" -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null
    rm -f "$tree"/harness/results/*.xml
    # The baseline proved each ready.sh passes. One that fails under a
    # mutant would hold every run for its full 60 s and name no test, so a
    # mutant run gets TRACE_READY_SECONDS (default 5).
    # A mutant can make a test loop. One held a post-wrap trace for 59
    # minutes, so each mutant run stops after TRACE_MUTANT_SECONDS (120).
    HARNESS_READY_TIMEOUT=${TRACE_READY_SECONDS:-5} HARNESS_TIMEOUT=${TRACE_MUTANT_SECONDS:-120} FRAMER_BEAD=trace-kills \
      timeout -k 5 $(( ${TRACE_MUTANT_SECONDS:-120} + 10 )) "$tree/harness/run" "${lay[@]}" >> "$L/kills/$n.log" 2>&1
    cp "$tree"/harness/results/*.xml "$L/kills/$n/" 2>/dev/null
    git -C "$tree" checkout -q -- sut
    echo "$id" >> "$L/kills-ran.txt"
  done < "$list"
  exec {lk}>&-
  python3 "$here/trace.py" kills "$L/kills" <(cat "$mt" "$list" "$G/mutants-harness.tsv" 2>/dev/null) "$L" > "$L/kills.tsv" || rc=1
  git -C "$ROOT" worktree remove --force "$tree"
  [[ $rc -eq 0 ]] || return 1
  kills_tail
}

# The end both kills paths share, in kills' locals.
kills_tail() {
  # A mutant no test ran under, from a collection error or an apply that
  # missed, measured nothing, so kills-ran.txt leaves it out.
  local nnot
  nnot=$(grep -c . "$L/kills-notrun.tsv" || true)
  if (( nnot )); then
    grep -vxF -f <(cut -f1 "$L/kills-notrun.tsv") "$L/kills-ran.txt" > "$L/kills-ran.txt.tmp"
    mv "$L/kills-ran.txt.tmp" "$L/kills-ran.txt"
  fi
  if [[ -n $reuse ]]; then
    cat "$keep" >> "$L/kills.tsv"
    cat "$L/kills-kept-ids.txt" >> "$L/kills-ran.txt" 2>/dev/null
    [[ ! -f $reuse/kill-results.tsv ]] ||
      awk -F'\t' 'FILENAME == ARGV[1] { k[$1] = 1; next } FNR > 1 && ($1 in k)' "$L/kills-kept-ids.txt" "$reuse/kill-results.tsv" >> "$L/kill-results.tsv"
  fi
  echo "kills: $n of $total mutants run$knote${reuse:+, $nkeep reused}$( (( nnot )) && echo ", $nnot not run"), $(( $(date +%s) - t0 ))s, budget ${budget}s. $(( $(grep -c . "$L/kills.tsv") - 1 )) kills. Logs $L/kills/"
  if (( nnot )); then
    echo "kills: $nnot not run, so they count for no test. Why, per mutant, in $L/kills-notrun.tsv"
  fi
}

# kills --mutate's runs, in kills' locals: the copy, then one mutate call a
# test into $L/kills/t<k>.*, as trace.py kills-mutate reads them.
kills_mutate() {
  local src=$1 tids=$2 list=$3 budget=$4 tree=$5 K=$L/kills kc mverb denv="" one k=0 cap
  local -a mids call
  kc=$tree-copy
  mverb=$(bash "$VERBS" path "$ROOT" mutate 2>/dev/null) || { echo "kills: no present mutate verb" >&2; return 1; }
  if [[ -n $tids ]]; then
    awk 'NF' "$tids" > "$K/tests.txt"
  else
    python3 "$here/trace.py" tests "$tree" | awk -F'\t' 'NF >= 2 { print $1 "::" $2 }' > "$K/tests.txt"
  fi
  [[ -s $K/tests.txt ]] || { echo "kills: no tests to run the mutants against" >&2; return 1; }
  cut -f1 "$list" > "$K/ids.txt"
  mapfile -t mids < "$K/ids.txt"
  : > "$K/cut.txt"
  # COPY's SUT and tool setup, and the ref's harness as mutinc.sh's
  # sync_harness puts main's there. results/ is a run's output, so it stays out.
  mkdir -p "$kc/harness"
  if ! { rsync -a --delete --exclude /harness/ "$src/" "$kc/" &&
    rsync -a --delete --filter='P results/' --exclude results/ --exclude __pycache__/ "$tree/harness/" "$kc/harness/"; } > "$K/copy.log" 2>&1; then
    echo "kills: couldn't copy $src to $kc, see $K/copy.log" >&2
    return 1
  fi
  # The working repo's devbox env, as mutinc.sh's run_env gives the per-merge
  # mutate, loaded in each call's own subshell.
  if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null; then denv=$(devbox shellenv -c "$ROOT" 2>/dev/null) || denv=''; fi
  while IFS= read -r one; do
    if (( k > 0 && $(date +%s) - t0 >= budget )); then printf "%s\n" "$one" >> "$K/cut.txt"; continue; fi
    k=$((k + 1))
    printf "%s\n" "$one" > "$K/t$k.ids"
    cap=$(( budget - ($(date +%s) - t0) ))
    (( cap >= ${TRACE_MUTANT_SECONDS:-120} )) || cap=${TRACE_MUTANT_SECONDS:-120}
    # The call is built before devbox's env loads, since that env sets
    # names of its own.
    call=(timeout -k 5 "$cap" "$mverb" "$kc" --tests harness --test-ids "$K/t$k.ids" "${mids[@]}")
    ( cd "$kc" || exit 1
      export ROOT
      [[ -z $denv ]] || eval "$denv"
      exec "${call[@]}"
    ) > "$K/t$k.out" 2> "$K/t$k.log" < /dev/null
    echo $? > "$K/t$k.rc"
  done < "$K/tests.txt"
}

wrap() {
  local left='' reserve avail t0 cb n kb used bad=0 W=$L/wrap.tsv log=$L/wrap.log I=$ROOT/.framer/logs/mutation/inc rc
  while [[ $# -gt 0 ]]; do
    case $1 in
      --left) left=$2 ;;
      *) usage ;;
    esac
    shift 2 || usage
  done
  if [[ -z $left && -n ${BUILD_START:-} && -n ${CHECK_STOP:-} ]]; then
    left=$(( BUILD_START + (CHECK_STOP + ${WRAP_MINUTES:-10}) * 60 - $(date +%s) ))
  fi
  reserve=$(( ${WRAP_DOCS_SECONDS:-240} + 60 ))
  printf 'step\tstatus\tnote\n' > "$W"
  : > "$log"
  note() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$W"; }
  miss() { note "$1" "not measured" "$2"; echo "trace wrap: $1 NOT MEASURED: $2"; bad=1; }
  cap() { local v=$1 hi=$2; (( v < 30 )) && v=30; (( v > hi )) && v=$hi; echo "$v"; }
  if [[ -n $left ]]; then
    avail=$(( left - reserve ))
    (( avail > 0 )) || avail=0
    if (( avail < 90 )); then
      echo "trace wrap: ${avail}s for trace, after ${reserve}s kept for the docs pass. Each step runs at its floor"
    else
      echo "trace wrap: ${avail}s for trace, after ${reserve}s kept for the docs pass"
    fi
    cb=$(cap $(( avail * 35 / 100 )) "${TRACE_COVER_SECONDS:-180}")
    n=${TRACE_RERUNS:-3}
    (( avail >= 300 )) || n=1
  else
    avail='' cb=${TRACE_COVER_SECONDS:-180} n=${TRACE_RERUNS:-3}
  fi
  t0=$(date +%s)

  # Covers.
  echo "trace wrap: covers budget ${cb}s"
  local data='' rep=''
  for data in "$ROOT"/.framer/logs/gain/*.cov "$ROOT"/.framer/logs/gain/.coverage*; do [[ -f $data ]] && break; data=''; done
  for rep in "$ROOT"/.framer/logs/gain/*.json; do [[ -f $rep ]] && break; rep=''; done
  # The cover-test verb, else .framer/cover-run. A verb recon wrote missing
  # gives its why, carried into the not-measured line.
  local crun cwhy=''
  crun=$(bash "$VERBS" cmd "$ROOT" cover-run 2>/dev/null) || { crun=''; cwhy=$(bash "$VERBS" cmd "$ROOT" cover-run 2>&1 >/dev/null); }
  if [[ -n $crun ]]; then
    local cr=()
    [[ ! -d $I/covers ]] || cr=(--reuse "$I/covers")
    covers --run "$crun" --budget "$cb" "${cr[@]}" >> "$log" 2>&1
    rc=$?
    if [[ ! -s $L/covers.tsv ]]; then miss covers "the per-test runs wrote no covers.tsv, see ${log#"$ROOT"/}"
    elif (( rc )); then note covers ran "some tests recorded no footprint, TRACE shows each as an error"; echo "trace wrap: covers ran, with errors TRACE shows. See ${log#"$ROOT"/}"; bad=1
    else note covers ran "per test, $( [[ $crun == *.framer/scripts/cover-test* ]] && echo the cover-test verb || echo .framer/cover-run)"; echo "trace wrap: covers ran, per test"; fi
    # Harness-alone coverage is the union of the per-test reports, so
    # gain.md, Explore's line marks and its tests per line share one source.
    # Run 12's gain run, an agent step, missed the CLI child and read
    # __main__.py at 0 lines, while these reports gave 239 (testFramer-7qn).
    if [[ -s $L/covers.tsv ]]; then
      local hu
      hu=$(python3 "$here/covunion.py" "$ROOT" 2>&1)
      case $? in
        0) note harness ran "$hu"; echo "trace wrap: harness coverage from the per-test reports. $hu" ;;
        3) note harness "lower bound" "$hu"; echo "trace wrap: harness coverage is a lower bound. $hu"; bad=1 ;;
        *) miss harness "$hu" ;;
      esac
    fi
  elif [[ -n $data ]] && python3 "$here/trace.py" covers "$data" "${rep:--}" "$ROOT" > "$L/covers.tsv" 2>> "$log" && (( $(grep -c . "$L/covers.tsv") > 1 )); then
    note covers ran "test contexts from ${data#"$ROOT"/}"
    echo "trace wrap: covers ran, from the gain run's test contexts"
  else
    rm -f "$L/covers.tsv"
    miss covers "${cwhy:-no .framer/cover-run and no gain run with test contexts}"
  fi

  # Reruns.
  local rr=''
  [[ ! -d $I/reruns ]] || rr="--reuse $I/reruns"
  # shellcheck disable=SC2086 # rr is two words or none
  if reruns "$n" $rr >> "$log" 2>&1 && [[ -s $L/reruns.tsv ]]; then
    note reruns ran "$(tail -n 1 "$log")"
    echo "trace wrap: reruns ran. $(tail -n 1 "$log")"
  else
    miss reruns "harness/run gave no JUnit, see ${log#"$ROOT"/}"
  fi

  # Kills.
  local APPLY='' RESTORE='' KA=() kwhy="no apply command. Write .framer/kill-apply, or keep the mutmut copy in .framer/logs/mutation/work or StrykerJS's reports in .framer/logs/mutation"
  if APPLY=$(bash "$VERBS" cmd "$ROOT" kill-apply 2>/dev/null); then
    RESTORE=$(bash "$VERBS" cmd "$ROOT" kill-restore 2>/dev/null || echo true)
  elif [[ -d $ROOT/.framer/logs/mutation/work/mutants ]]; then
    # shellcheck disable=SC2016 # expanded by kills, not here
    # mutapply.py, not mutmut apply, which picks the first method with the
    # name in any class (testFramer-own.209). It writes only the tree.
    APPLY='cd "$ROOT/.framer/logs/mutation/work" && python3 "$MUTAPPLY" apply "mutants/${MUTANT_FILE#sut/}" "$TREE/$MUTANT_FILE" "$MUTANT"'
    RESTORE='true'
    if command -v devbox >/dev/null && [[ -f $ROOT/devbox.json ]]; then eval "$(devbox shellenv -c "$ROOT")"; fi
  elif mte_reports "$ROOT"; then
    APPLY=$MTE_APPLY RESTORE='true'
  elif [[ $(bash "$VERBS" kill-mode "$ROOT" 2>/dev/null) == mutate ]]; then
    # PIT mutates bytecode, so its lane writes apply-mutant missing. Each
    # mutant runs through mutate in a copy of the per-merge copy, which
    # holds the harness, else the before copy (testFramer-2fw.14).
    local mc=$ROOT/.framer/logs/mutation/inc/work
    [[ -d $mc ]] || mc=$ROOT/.framer/logs/mutation/work
    if [[ -d $mc ]]; then KA=(--mutate "$mc"); else kwhy="apply-mutant is missing, and mutate has no copy in .framer/logs/mutation to run in"; fi
  fi
  [[ -z $APPLY ]] || KA=(--apply "$APPLY" --restore "$RESTORE")
  if (( ${#KA[@]} == 0 )); then
    miss kills "$kwhy"
  elif [[ ! -s $ROOT/.framer/gain/mutants-before.tsv && ! -s $ROOT/.framer/gain/mutants-harness.tsv ]]; then
    miss kills "no mutants: .framer/gain/mutants-before.tsv is missing"
  else
    used=$(( $(date +%s) - t0 ))
    if [[ -n $avail ]]; then kb=$(cap $(( avail - used )) "${TRACE_KILL_SECONDS:-240}"); else kb=${TRACE_KILL_SECONDS:-240}; fi
    echo "trace wrap: kills budget ${kb}s"
    local kr=''
    [[ ! -d $I/kills ]] || kr="--reuse $I/kills"
    # shellcheck disable=SC2086 # kr is two words or none
    if kills "${KA[@]}" --budget "$kb" $kr >> "$log" 2>&1 && [[ -s $L/kills.tsv ]]; then
      note kills ran "$(tail -n 1 "$log")"
      echo "trace wrap: kills ran. $(tail -n 1 "$log")"
    else
      miss kills "trace.sh kills failed, see ${log#"$ROOT"/}"
    fi
  fi

  python3 "$here/trace.py" table "$ROOT" >> "$log" 2>&1 || { echo "trace wrap: the table failed, see ${log#"$ROOT"/}" >&2; return 1; }
  echo "trace wrap: table written in $(( $(date +%s) - t0 ))s. $(sed -n 3p "$ROOT/harness/TRACE.md" 2>/dev/null)"

  # Checked decisions (checked.py, testFramer-6ew.1), in what the steps
  # above left, capped at CHECKED_SECONDS. Probes the budget didn't reach
  # read not measured in checked.json, and gain.sh's section says how many.
  local ckb ckl=$L/checked.log
  used=$(( $(date +%s) - t0 ))
  if [[ -n $avail ]]; then ckb=$(cap $(( avail - used )) "${CHECKED_SECONDS:-300}"); else ckb=${CHECKED_SECONDS:-300}; fi
  echo "trace wrap: checked budget ${ckb}s"
  python3 "$here/checked.py" run "$ROOT" --budget "$ckb" > "$ckl" 2>&1
  rc=$?
  case $rc in
    0) note checked ran "$(tail -n 1 "$ckl")"; echo "trace wrap: checked ran. $(tail -n 1 "$ckl")" ;;
    1) note checked partial "$(tail -n 1 "$ckl")"; echo "trace wrap: checked ran out of budget, the rest is not measured. $(tail -n 1 "$ckl")" ;;
    3) note checked "not measured" "the RISK line names no Python file"; echo "trace wrap: checked doesn't apply, the RISK line names no Python file" ;;
    *) miss checked "checked.py run failed, see ${ckl#"$ROOT"/}" ;;
  esac
  return "$bad"
}

case $cmd in
  covers) covers "$@" ;;
  reruns) reruns "$@" ;;
  kills) kills "$@" ;;
  table) python3 "$here/trace.py" table "$ROOT" ;;
  wrap) wrap "$@" ;;
  *) usage ;;
esac

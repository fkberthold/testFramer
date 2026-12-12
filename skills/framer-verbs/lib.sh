#!/usr/bin/env bash
# The parsers set V_* for the body that sources this, so shellcheck can't
# see them used here.
# shellcheck disable=SC2034
# The verbs' shared library (VERBS.md beside this file, testFramer-2fw.1).
# Sourced by every verb script, template and shipped body, never run. It
# parses each verb's call the one way VERBS.md gives it, prints the
# not-measured line, and runs a verb's proof.
#
# A script sources this, defines verb_body, then calls
#   verb_main <verb> "$@"
# which loads <script>.env, runs --self-test, or parses the call into V_*
# variables and runs verb_body.

VERBS_ALL=(install-deps start-sut run-suite cover-suite cover-test run-layer
  lint-files list-mutants mutate apply-mutant invoke-sut read-contracts)

VERBS_HOME=${VERBS_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}

# The call line of each verb, as VERBS.md's table has it.
verb_call() {
  case $1 in
    install-deps) echo '<tree> [--harness] [--extra CMD]... [--system PKG@VER]... [--out DIR]' ;;
    start-sut) echo '[--name N] [--stop | --check]' ;;
    run-suite) echo '<tree> [--ids FILE | --files F...] [--slow] [--out DIR]' ;;
    cover-suite) echo '<tree> [--ids FILE] [--harness] [--combine DATA]... --out DIR' ;;
    cover-test) echo 'TEST_FILE TEST_NAME OUT' ;;
    run-layer) echo '<layer> [--ids FILE | --files F...]' ;;
    lint-files) echo '[--format] F...' ;;
    list-mutants) echo '<copy> <targets.txt> --until EPOCH [--out DIR]' ;;
    mutate) echo '<copy> [--tests sut|harness] [--test-ids FILE] [--preflight | --results] ID...' ;;
    apply-mutant) echo 'MUTANT MUTANT_FILE TREE' ;;
    invoke-sut) echo '--cli ARGS | --call EXPR | --http REQ | --query Q [--log ID]' ;;
    read-contracts) echo '<path>' ;;
    *) return 1 ;;
  esac
}

verb_known() {
  local v
  for v in "${VERBS_ALL[@]}"; do [[ $v == "$1" ]] && return 0; done
  return 1
}

# The one line a verb that can't run here prints, then exit 2 (rule 3).
verb_not_measured() {
  printf 'not measured: %s\n' "$*"
  exit 2
}

# A bad call is the caller's bug: the call line on stderr, exit 64.
verb_usage() {
  echo "usage: $VERB $(verb_call "$VERB")${1:+ ($1)}" >&2
  exit 64
}

# The working repo: ROOT when the caller set it, else the folder holding
# the script's .framer/scripts or .claude/skills.
verb_root() {
  local d=$1
  if [[ -n ${ROOT:-} ]]; then echo "$ROOT"; return; fi
  case $d in
    */.framer/scripts) (cd "$d/../.." && pwd) ;;
    */.claude/skills/framer-verbs | */.claude/skills/framer-verbs/*)
      echo "${d%%/.claude/skills/framer-verbs*}" ;;
    *) pwd ;;
  esac
}

# Each verb's parser sets V_* from its call. They share these helpers.
_need() { [[ $# -ge 2 && -n $2 && $2 != --* ]] || verb_usage "$1 needs a value"; }

verb_args_install_deps() {
  V_TREE='' V_HARNESS=0 V_OUT='' V_EXTRA=() V_SYSTEM=()
  while (($#)); do
    case $1 in
      --harness) V_HARNESS=1 ;;
      --extra) _need "$@"; V_EXTRA+=("$2"); shift ;;
      --system) _need "$@"; V_SYSTEM+=("$2"); shift ;;
      --out) _need "$@"; V_OUT=$2; shift ;;
      -*) verb_usage "unknown flag $1" ;;
      *) [[ -z $V_TREE ]] || verb_usage "one tree"; V_TREE=$1 ;;
    esac
    shift
  done
  [[ -n $V_TREE ]] || verb_usage "no tree"
  V_OUT=${V_OUT:-$VERB_ROOT/.framer/logs/verbs/install-deps}
}

verb_args_start_sut() {
  V_NAME='' V_ACTION=start
  while (($#)); do
    case $1 in
      --name) _need "$@"; V_NAME=$2; shift ;;
      --stop) V_ACTION=stop ;;
      --check) V_ACTION=check ;;
      *) verb_usage "unknown argument $1" ;;
    esac
    shift
  done
}

# --ids FILE or --files F..., never both.
_ids() { [[ ${#V_FILES[@]} -eq 0 ]] || verb_usage "--ids or --files, not both"; V_IDS=$1; }

verb_args_run_suite() {
  V_TREE='' V_IDS='' V_FILES=() V_SLOW=0 V_OUT=''
  while (($#)); do
    case $1 in
      --ids) _need "$@"; _ids "$2"; shift ;;
      --files) shift; [[ -z $V_IDS ]] || verb_usage "--ids or --files, not both"
        while (($#)) && [[ $1 != --* ]]; do V_FILES+=("$1"); shift; done
        [[ ${#V_FILES[@]} -gt 0 ]] || verb_usage "--files needs a file"; continue ;;
      --slow) V_SLOW=1 ;;
      --out) _need "$@"; V_OUT=$2; shift ;;
      -*) verb_usage "unknown flag $1" ;;
      *) [[ -z $V_TREE ]] || verb_usage "one tree"; V_TREE=$1 ;;
    esac
    shift
  done
  [[ -n $V_TREE ]] || verb_usage "no tree"
  V_OUT=${V_OUT:-$VERB_ROOT/.framer/logs/verbs/run-suite/$(date +%Y%m%d-%H%M%S)-$$}
}

verb_args_cover_suite() {
  V_TREE='' V_IDS='' V_HARNESS=0 V_COMBINE=() V_OUT=''
  while (($#)); do
    case $1 in
      --ids) _need "$@"; V_IDS=$2; shift ;;
      --harness) V_HARNESS=1 ;;
      --combine) _need "$@"; V_COMBINE+=("$2"); shift ;;
      --out) _need "$@"; V_OUT=$2; shift ;;
      -*) verb_usage "unknown flag $1" ;;
      *) [[ -z $V_TREE ]] || verb_usage "one tree"; V_TREE=$1 ;;
    esac
    shift
  done
  [[ -n $V_TREE ]] || verb_usage "no tree"
  [[ -n $V_OUT ]] || verb_usage "no --out"
}

verb_args_cover_test() {
  [[ $# -eq 3 && -n $1 && -n $2 && -n $3 ]] || verb_usage "three arguments"
  V_TEST_FILE=$1 V_TEST_NAME=$2 V_OUT=$3
  V_JUNIT=${HARNESS_JUNIT:-$V_OUT.junit.xml}
}

verb_args_run_layer() {
  V_LAYER='' V_IDS='' V_FILES=()
  while (($#)); do
    case $1 in
      --ids) _need "$@"; _ids "$2"; shift ;;
      --files) shift; [[ -z $V_IDS ]] || verb_usage "--ids or --files, not both"
        while (($#)) && [[ $1 != --* ]]; do V_FILES+=("$1"); shift; done
        [[ ${#V_FILES[@]} -gt 0 ]] || verb_usage "--files needs a file"; continue ;;
      -*) verb_usage "unknown flag $1" ;;
      *) [[ -z $V_LAYER ]] || verb_usage "one layer"; V_LAYER=$1 ;;
    esac
    shift
  done
  [[ -n $V_LAYER ]] || verb_usage "no layer"
}

verb_args_lint_files() {
  V_FORMAT=0 V_FILES=()
  while (($#)); do
    case $1 in
      --format) V_FORMAT=1 ;;
      -*) verb_usage "unknown flag $1" ;;
      *) V_FILES+=("$1") ;;
    esac
    shift
  done
  [[ ${#V_FILES[@]} -gt 0 ]] || verb_usage "no file"
}

verb_args_list_mutants() {
  V_COPY='' V_TARGETS='' V_UNTIL='' V_OUT=''
  while (($#)); do
    case $1 in
      --until) _need "$@"; [[ $2 =~ ^[0-9]+$ ]] || verb_usage "--until takes an epoch"; V_UNTIL=$2; shift ;;
      --out) _need "$@"; V_OUT=$2; shift ;;
      -*) verb_usage "unknown flag $1" ;;
      *) if [[ -z $V_COPY ]]; then V_COPY=$1
         elif [[ -z $V_TARGETS ]]; then V_TARGETS=$1
         else verb_usage "one copy and one targets file"; fi ;;
    esac
    shift
  done
  [[ -n $V_COPY && -n $V_TARGETS ]] || verb_usage "a copy and a targets file"
  [[ -n $V_UNTIL ]] || verb_usage "no --until"
  V_OUT=${V_OUT:-$VERB_ROOT/.framer/logs/mutation}
}

# --test-ids FILE runs the mutants against only the tests FILE names, one
# file::name a line (testFramer-2fw.14). --results runs nothing, so it
# takes none.
verb_args_mutate() {
  V_COPY='' V_TESTS=sut V_TEST_IDS='' V_MODE=run V_MUTANTS=()
  while (($#)); do
    case $1 in
      --tests) _need "$@"; [[ $2 == sut || $2 == harness ]] || verb_usage "--tests is sut or harness"; V_TESTS=$2; shift ;;
      --test-ids) _need "$@"; V_TEST_IDS=$2; shift ;;
      --preflight) [[ $V_MODE == run ]] || verb_usage "--preflight or --results"; V_MODE=preflight ;;
      --results) [[ $V_MODE == run ]] || verb_usage "--preflight or --results"; V_MODE=results ;;
      -*) verb_usage "unknown flag $1" ;;
      *) if [[ -z $V_COPY ]]; then V_COPY=$1; else V_MUTANTS+=("$1"); fi ;;
    esac
    shift
  done
  [[ -n $V_COPY ]] || verb_usage "no copy"
  [[ $V_MODE != results || -z $V_TEST_IDS ]] || verb_usage "--results runs no test, so no --test-ids"
  [[ $V_MODE != run || ${#V_MUTANTS[@]} -gt 0 ]] || verb_usage "no mutant id"
}

verb_args_apply_mutant() {
  [[ $# -eq 3 && -n $1 && -n $2 && -n $3 ]] || verb_usage "three arguments"
  V_MUTANT=$1 V_MUTANT_FILE=$2 V_TREE=$3
}

verb_args_invoke_sut() {
  V_KIND='' V_ARG='' V_LOG=''
  while (($#)); do
    case $1 in
      --cli|--call|--http|--query)
        [[ -z $V_KIND ]] || verb_usage "one of --cli, --call, --http or --query"
        [[ $# -ge 2 ]] || verb_usage "$1 needs a value"
        V_KIND=${1#--} V_ARG=$2; shift ;;
      --log) _need "$@"; V_LOG=$2; shift ;;
      *) verb_usage "unknown argument $1" ;;
    esac
    shift
  done
  [[ -n $V_KIND ]] || verb_usage "one of --cli, --call, --http or --query"
  V_LOG=${V_LOG:-$(date +%Y%m%d-%H%M%S)-$$}
}

verb_args_read_contracts() {
  [[ $# -eq 1 && -n $1 && $1 != -* ]] || verb_usage "one path"
  V_PATH=$1
}

# The proof: run the call in <script>.proof and judge it by the verb's
# rule (VERBS.md, Proving a verb). One line out, exit 0 pass or 1 fail.
verb_self_test() {
  local proof=$VERB_SCRIPT.proof args=() line rc out log
  [[ -f $proof ]] || { echo "proof: fail no proof call ($proof)"; return 1; }
  while IFS= read -r line || [[ -n $line ]]; do args+=("$line"); done < "$proof"
  log=$(mktemp "${TMPDIR:-/tmp}/verb-proof.XXXXXX")
  "$VERB_SCRIPT" "${args[@]}" > "$log" 2>&1
  rc=$?
  out=$(tail -n 1 "$log")
  # The parsers need the call's own values to find what it wrote.
  ( "verb_args_${VERB//-/_}" "${args[@]}" > /dev/null 2>&1
    _verb_judge "$rc" "$log" "$out" )
  rc=$?
  rm -f "$log"
  return "$rc"
}

_pass() { echo "proof: pass $*"; exit 0; }
_fail() { echo "proof: fail $*"; exit 1; }

_verb_judge() {
  local rc=$1 log=$2 out=$3
  if grep -q '^not measured: ' "$log"; then _fail "$(grep -m1 '^not measured: ' "$log")"; fi
  case $VERB in
    install-deps)
      ((rc == 0)) || _fail "exit $rc: $out"
      [[ -s $V_OUT/tools.tsv ]] || _fail "no tools.tsv in $V_OUT"
      _pass "$(wc -l < "$V_OUT/tools.tsv") tool rows" ;;
    run-suite)
      ((rc == 0 || rc == 1)) || _fail "exit $rc: $out"
      [[ -s $V_OUT/result.tsv ]] || _fail "no result.tsv in $V_OUT"
      _pass "$(wc -l < "$V_OUT/result.tsv") results, exit $rc" ;;
    cover-suite)
      ((rc == 0)) || _fail "exit $rc: $out"
      [[ -s $V_OUT/cov.tsv ]] || _fail "no cov.tsv in $V_OUT"
      _pass "$(wc -l < "$V_OUT/cov.tsv") coverage rows" ;;
    cover-test)
      ((rc == 0)) || _fail "exit $rc: $out"
      grep -q 'sut/' "$V_OUT" 2>/dev/null || _fail "the report at $V_OUT names no sut/ file"
      _pass "$V_TEST_FILE \"$V_TEST_NAME\" named a sut/ file" ;;
    run-layer)
      ((rc == 0 || rc == 1)) || _fail "exit $rc: $out"
      _pass "layer $V_LAYER ran, exit $rc" ;;
    lint-files)
      grep -qE '^lint: (pass|fail|none)$' <<<"$out" || _fail "no lint: line"
      _pass "$out" ;;
    list-mutants)
      ((rc == 0)) || _fail "exit $rc: $out"
      [[ -s $V_OUT/catalog.tsv ]] || _fail "no catalog.tsv in $V_OUT"
      if awk -F'\t' 'NF != 5 { bad = 1 } END { exit !bad }' "$V_OUT/catalog.tsv"; then
        _fail "a catalog row without five fields"
      fi
      _pass "$(wc -l < "$V_OUT/catalog.tsv") mutants" ;;
    mutate)
      ((rc == 0)) || _fail "exit $rc: $out"
      grep -qE '^[^[:space:]]+'$'\t''[a-z-]+$' "$log" || _fail "no id TAB status line"
      _pass "$(grep -cE '^[^[:space:]]+'$'\t''[a-z-]+$' "$log") statuses" ;;
    apply-mutant)
      ((rc == 0)) || _fail "exit $rc: $out"
      if git -C "$V_TREE" diff --quiet -- "$V_MUTANT_FILE" 2>/dev/null; then
        _fail "$V_MUTANT_FILE is unchanged"
      fi
      git -C "$V_TREE" checkout -q -- "$V_MUTANT_FILE" || _fail "couldn't restore $V_MUTANT_FILE"
      _pass "$V_MUTANT changed $V_MUTANT_FILE, restored" ;;
    start-sut)
      ((rc == 0)) || _fail "exit $rc: $out"
      _pass "started" ;;
    invoke-sut)
      grep -q '^Ran: ' "$log" || _fail "no Ran: line"
      _pass "$(grep -m1 '^Ran: ' "$log")" ;;
    read-contracts)
      ((rc == 0)) || _fail "exit $rc: $out"
      [[ -s $log ]] || _fail "no output"
      _pass "$(wc -l < "$log") lines" ;;
  esac
  _fail "no rule for $VERB"
}

verb_main() {
  VERB=$1
  shift
  verb_known "$VERB" || { echo "not measured: $VERB isn't a verb"; exit 2; }
  VERB_SCRIPT=${VERB_SCRIPT:-$(cd "$(dirname "$0")" && pwd)/$(basename "$0")}
  VERB_ROOT=$(verb_root "$(dirname "$VERB_SCRIPT")")
  export ROOT=${ROOT:-$VERB_ROOT}
  if [[ -f $VERB_SCRIPT.env ]]; then
    set -a
    # shellcheck source=/dev/null
    . "$VERB_SCRIPT.env"
    set +a
  fi
  if [[ ${1:-} == --self-test ]]; then
    [[ $# -eq 1 ]] || verb_usage "--self-test takes nothing else"
    verb_self_test
    exit
  fi
  "verb_args_${VERB//-/_}" "$@"
  # A mutate body that never reads V_TEST_IDS would run every test and call
  # a mutant killed by a test the caller didn't name. Every body written
  # before --test-ids is one, so it reads not measured (testFramer-2fw.14).
  if [[ $VERB == mutate && -n $V_TEST_IDS ]] && ! declare -f verb_body | grep -q V_TEST_IDS; then
    verb_not_measured "this mutate body can't run mutants against chosen tests (--test-ids)"
  fi
  verb_body
}

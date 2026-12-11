#!/usr/bin/env bash
# The helpers set COVER_* for the bodies that source this, and read ROOT,
# which lib.sh's verb_main sets, so shellcheck sees neither side.
# shellcheck disable=SC2034,SC2153
# What the cover-test and cover-suite bodies share (testFramer-2fw.3).
# Sourced by cover-test/<tool>.sh and cover-suite/<tool>.sh after lib.sh,
# never run. Each run's agent wrote its own .framer/cover-run, and the 4
# of 4 runs each did these steps a different way or left one out
# (handoffs/evidence-2026-12-11/inv-b-run-time-scripts.md, row 12). The
# readers stay the rig's: covnorm.py for paths, cov2tsv.sh for rows.

# The rig's skills folder, two up from a body: framer-recon and framer-run
# sit beside framer-verbs.
COVER_SKILLS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# A path the caller gave, made absolute before a body changes directory.
cover_abs() {
  if [[ $1 == /* ]]; then printf '%s\n' "$1"; else printf '%s\n' "$PWD/$1"; fi
}

# The setting named $1 from <verb>.env as shell words, into COVER_WORDS.
# Quotes group words, and a glob stays one word for the tool to expand.
cover_words() {
  COVER_WORDS=()
  set -f
  if ! eval "COVER_WORDS=(${!1:-})" 2>/dev/null; then
    set +f
    verb_not_measured "$1 in $VERB.env isn't shell words: ${!1}"
  fi
  set +f
}

# What harness/run gives a layer: the HARNESS_ and FRAMER_ variables a
# caller didn't set, then .framer/test.env and each harness/support/*/env.sh.
# trace.sh sets the variables and sources the same files first. Sourcing
# main's again finds a bead's support paths already in front (testFramer-28x).
cover_harness_env() {
  local tree=$1 e
  export HARNESS_DIR=${HARNESS_DIR:-$tree/harness} HARNESS_TREE=${HARNESS_TREE:-$tree}
  export FRAMER_TREE=${FRAMER_TREE:-$tree} FRAMER_SUT=${FRAMER_SUT:-$tree/sut}
  if [[ -z ${FRAMER_ROOT:-} ]]; then
    FRAMER_ROOT=$(git -C "$tree" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) &&
      FRAMER_ROOT=$(dirname "$FRAMER_ROOT") || FRAMER_ROOT=$tree
    export FRAMER_ROOT
  fi
  set +u
  for e in "$FRAMER_TREE/.framer/test.env" "$HARNESS_DIR"/support/*/env.sh; do
    [[ -f $e ]] || continue
    # shellcheck source=/dev/null
    . "$e" || echo "$VERB: ${e#"$tree"/} exited non-zero" >&2
  done
  set -u
}

# A Python SUT's import root first on PYTHONPATH, as harness/run puts it,
# so a test imports this tree's sut/ and not an editable install's copy.
cover_sut_py() {
  local s=$FRAMER_SUT f py
  [[ -f $s/pyproject.toml || -f $s/setup.py || -f $s/setup.cfg ]] || return 0
  py=$s
  for f in "$s"/src/*/__init__.py "$s"/src/*.py; do [[ -f $f ]] && { py=$s/src; break; }; done
  case ":${PYTHONPATH:-}:" in
    *":$py:"*) ;;
    *) export PYTHONPATH="$py${PYTHONPATH:+:$PYTHONPATH}" ;;
  esac
  export PYTHONDONTWRITEBYTECODE=1
}

# The working repo's devbox PATH when CMD isn't found from DIR. In the VM,
# node, uv and npm come only from devbox. trace.sh gives its cover-runs the
# same PATH (testFramer-own.190). Only PATH comes over.
cover_tool_path() {
  local cmd=$1 dir=$2 p
  (cd "$dir" && command -v "$cmd") >/dev/null 2>&1 && return 0
  [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null 2>&1 || return 0
  p=$(eval "$(devbox shellenv -c "$ROOT" 2>/dev/null)" >/dev/null 2>&1; printf '%s' "$PATH") || p=''
  [[ -z $p ]] || export PATH="$p"
}

# NAME as a regular expression that matches only itself, for node's
# --test-name-pattern. A name like "adds (a+b)*[c]?" ran no test unescaped.
cover_rx() {
  sed 's/[][\\.*+?^${}()|/]/\\&/g' <<<"$1"
}

# REPORT, written by a tool that ran in DIR, rewritten at DEST with every
# path from ROOT: sut/... and harness/... stay, rig files and copies go,
# by covnorm.py as trace.sh reads every per-test report (testFramer-own.228).
# node writes lcov paths from the folder it ran in, so those become absolute
# from DIR first. BRDA lines stay as the tool wrote them: covunion.py reads
# node's positional branch ids as slots per line (testFramer-6w8.29).
cover_norm() {
  local raw=$1 dir=$2 root=$3 dest=$4 t
  if [[ $(grep -m1 -v '^[[:space:]]*$' "$raw" 2>/dev/null) == "{"* ]]; then
    t=$dest.norm.json
    cp "$raw" "$t" || return 1
  else
    t=$dest.norm.info
    COVER_DIR=$dir awk '/^SF:[^\/]/ { $0 = "SF:" ENVIRON["COVER_DIR"] "/" substr($0, 4) } { print }' "$raw" > "$t" || return 1
  fi
  if python3 "$COVER_SKILLS/framer-run/covnorm.py" "$t" "$root" > /dev/null; then
    mv "$t" "$dest"
  else
    rm -f "$t"
    return 1
  fi
}

# The sut/ files REPORT (coverage.py JSON or lcov) ran a line of, one a line.
cover_sut_files() {
  python3 - "$1" <<'PY'
import json, sys
try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    sys.exit(0)
if text.lstrip().startswith("{"):
    try:
        files = json.loads(text).get("files") or {}
    except ValueError:
        sys.exit(0)
    for k, v in files.items():
        if k.startswith("sut/") and v.get("executed_lines"):
            print(k)
    sys.exit(0)
cur = None
ran = set()
for line in text.splitlines():
    if line.startswith("SF:"):
        cur = line[3:].strip()
    elif cur and cur.startswith("sut/") and line.startswith("DA:"):
        d = line[3:].split(",")
        if len(d) > 1 and d[1].strip().isdigit() and int(d[1]) > 0:
            ran.add(cur)
print("\n".join(sorted(ran)))
PY
}

# Whether JUNIT shows the test NAME ran and passed. KIND pytest matches a
# node id's last part, and its parametrized cases, as test_x[1]. KIND node
# matches the name whole. Prints how many ran, or why not and exits 1.
cover_junit_ran() {
  python3 - "$@" <<'PY'
import sys
import xml.etree.ElementTree as ET
path, name, kind = sys.argv[1:4]
try:
    cases = list(ET.parse(path).iter("testcase"))
except (OSError, ET.ParseError) as e:
    print("no JUnit at %s (%s)" % (path, e))
    sys.exit(1)
leaf = name.rsplit("::", 1)[-1] if kind == "pytest" else name
hit = [c for c in cases if c.get("name") == leaf or
       (kind == "pytest" and (c.get("name") or "").startswith(leaf + "["))]
if not hit:
    print('no test named "%s" ran: the JUnit has %d test cases' % (name, len(cases)))
    sys.exit(1)
for c in hit:
    for ch in c:
        if ch.tag in ("failure", "error"):
            print('"%s" failed: %s' % (name, (ch.get("message") or ch.tag).split("\n")[0][:160]))
            sys.exit(1)
        if ch.tag == "skipped":
            print('"%s" was skipped: %s' % (name, (ch.get("message") or "").split("\n")[0][:160]))
            sys.exit(1)
print("%d ran" % len(hit))
PY
}

# cover-test's verdict, the same for every tool: the test ran and passed,
# and the report names a sut/ file it ran a line of. Exit 1 with why.
cover_verdict() {
  local report=$1 junit=$2 name=$3 kind=$4 why files
  why=$(cover_junit_ran "$junit" "$name" "$kind") || { echo "cover-test: $why"; return 1; }
  [[ -s $report ]] || { echo "cover-test: \"$name\" ran, but there's no report at $report"; return 1; }
  files=$(cover_sut_files "$report")
  [[ -n $files ]] || { echo "cover-test: \"$name\" ran, but the report names no sut/ file it ran a line of"; return 1; }
  echo "cover-test: $V_TEST_FILE \"$name\" ran, $(grep -c . <<<"$files") sut/ files, report $report"
}

# --ids FILE for cover-suite. Each line is <file>::<name> or <file>, the
# file from the tree (sut/... or harness/...) or from sut/, as pytest names
# a SUT test. Sets COVER_IDS (absolute file, then ::name if any),
# COVER_ID_FILES (each file once), COVER_ID_NAMES (each name's last part)
# and COVER_ID_BARE=1 when a line names a file alone.
cover_ids() {
  local tree=$1 ids=$2 line f rest
  local -A seen=()
  COVER_IDS=() COVER_ID_FILES=() COVER_ID_NAMES=() COVER_ID_BARE=0
  [[ -f $ids ]] || verb_usage "no ids file $ids"
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    [[ -n ${line//[[:space:]]/} ]] || continue
    f=${line%%::*} rest=''
    [[ $line != *::* ]] || rest=${line#*::}
    if [[ $f != /* ]]; then
      if [[ -e $tree/$f ]]; then f=$tree/$f; else f=$tree/sut/${f#sut/}; fi
    fi
    COVER_IDS+=("$f${rest:+::$rest}")
    [[ -n ${seen[$f]:-} ]] || { seen[$f]=1; COVER_ID_FILES+=("$f"); }
    if [[ -n $rest ]]; then COVER_ID_NAMES+=("${rest##*::}"); else COVER_ID_BARE=1; fi
  done < "$ids"
  [[ ${#COVER_IDS[@]} -gt 0 ]] || verb_not_measured "the ids file $ids names no test"
}

# The harness tests on the tree's git, as trace.py lists the tests it
# traces: tracked files under harness/ whose names say test. Each file once.
cover_harness_files() {
  python3 "$COVER_SKILLS/framer-run/trace.py" tests "$1" 2>/dev/null | cut -f1 | grep '^harness/' | awk '!seen[$0]++'
}

# Whether any of the paths exists, as a glob that matched. devbox's bash
# has no compgen.
cover_any() {
  local f
  for f in "$@"; do [[ -e $f ]] && return 0; done
  return 1
}

# The test cases that ran in a JUnit file, 0 when it's missing. A skipped
# case didn't run. With DIR, a case named for a file from DIR doesn't
# count: node reports a test file in which no test matched its name
# pattern as one passing case named for the file, so a run of no test
# read as 1.
cover_cases() {
  python3 - "$1" "${2:-}" <<'PY'
import os, sys
import xml.etree.ElementTree as ET
path, d = sys.argv[1:3]
try:
    cases = list(ET.parse(path).iter("testcase"))
except (OSError, ET.ParseError):
    cases = []
print(sum(1 for c in cases if c.find("skipped") is None and
          not (d and os.path.isfile(os.path.join(d, c.get("name") or "")))))
PY
}

# DIR/cov.tsv from REPORT: cov2tsv.sh's rows, sut/ files only, since the
# harness's own files and the rig's aren't SUT code. Not measured with none.
cover_tsv() {
  local report=$1 tree=$2 dir=$3 err
  err=$(bash "$COVER_SKILLS/framer-recon/cov2tsv.sh" "$report" "$tree" . 2>&1 > "$dir/cov.all.tsv") ||
    verb_not_measured "cov2tsv.sh couldn't read ${report#"$tree"/}: $err"
  grep '^sut/' "$dir/cov.all.tsv" > "$dir/cov.tsv"
  rm -f "$dir/cov.all.tsv"
  [[ -s $dir/cov.tsv ]] || verb_not_measured "the report ${report#"$tree"/} names no sut/ file"
  awk -F'\t' '{ c += $2; s += $3 } END { printf "cov.tsv: %d sut/ files, %d of %d lines\n", NR, c, s }' "$dir/cov.tsv"
}

# The SUBPROCESS: line, on stdout and in DIR/subprocess.txt for callers.
cover_subprocess() {
  local dir=$1
  shift
  echo "SUBPROCESS: $*" | tee "$dir/subprocess.txt"
}

# coverage.py's python and config, for the coveragepy bodies. COVER_PY is
# COVER_PYTHON as words, default python3, run from DIR. It must import
# coverage and pytest. COVER_RC is COVER_RCFILE, from the repo root when
# relative, else subcov.sh's rig file when recon/coverage.md says coverage
# follows subprocesses, as the coverage lane ran the baseline. In run 12
# a harness run without it read __main__.py at 0 lines (testFramer-7qn).
cover_py_setup() {
  local dir=$1 f out
  cover_words COVER_PYTHON
  COVER_PY=(${COVER_WORDS[@]+"${COVER_WORDS[@]}"})
  [[ ${#COVER_PY[@]} -gt 0 ]] || COVER_PY=(python3)
  cover_tool_path "${COVER_PY[0]}" "$dir"
  out=$(cd "$dir" && "${COVER_PY[@]}" -c 'import coverage, pytest; print(coverage.__version__)' 2>&1) ||
    verb_not_measured "${COVER_PY[*]} can't import coverage and pytest: ${out##*$'\n'}"
  export PYTHONDONTWRITEBYTECODE=1
  COVER_RC=''
  if [[ -n ${COVER_RCFILE:-} ]]; then
    COVER_RC=$COVER_RCFILE
    [[ $COVER_RC == /* ]] || COVER_RC=$ROOT/$COVER_RC
    [[ -f $COVER_RC ]] || verb_not_measured "COVER_RCFILE $COVER_RCFILE isn't a file"
  elif grep -q '^SUBPROCESS: coverage includes' "$ROOT/.framer/recon/coverage.md" 2>/dev/null; then
    for f in subprocess.toml subprocess.cfg; do
      [[ -f $ROOT/.framer/logs/coverage/$f ]] && { COVER_RC=$ROOT/.framer/logs/coverage/$f; break; }
    done
    [[ -n $COVER_RC ]] || verb_not_measured "recon/coverage.md says coverage follows subprocesses, but .framer/logs/coverage has no subprocess.cfg or subprocess.toml from subcov.sh"
  fi
}

# The coverage.py run's report: its parallel data files combined, as
# patch = subprocess and the startup hook write one a process, then each
# DATA given with --keep, so recon's own data stays as it was. Then the
# JSON report at DEST with paths from ROOT. Run from DIR, as the tests ran.
cover_py_report() {
  local dir=$1 data=$2 dest=$3 root=$4 raw
  shift 4
  local -a rc=()
  [[ -z $COVER_RC ]] || rc=(--rcfile="$COVER_RC")
  if cover_any "$data".*; then
    (cd "$dir" && COVERAGE_FILE=$data "${COVER_PY[@]}" -m coverage combine --append ${rc[@]+"${rc[@]}"}) >&2 || return 1
  fi
  if (($#)); then
    (cd "$dir" && COVERAGE_FILE=$data "${COVER_PY[@]}" -m coverage combine --keep --append ${rc[@]+"${rc[@]}"} "$@") >&2 || return 1
  fi
  raw=$dest.raw.json
  (cd "$dir" && COVERAGE_FILE=$data "${COVER_PY[@]}" -m coverage json -i ${rc[@]+"${rc[@]}"} -o "$raw") >&2 || return 1
  cover_norm "$raw" "$dir" "$root" "$dest"
  local s=$?
  rm -f "$raw"
  return "$s"
}

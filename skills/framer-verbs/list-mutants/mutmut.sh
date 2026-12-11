#!/usr/bin/env bash
# framer verb body: list-mutants on mutmut
# env: MUTMUT_PYTHON=<copy>/.venv/bin/python  the python that imports mutmut, split on spaces, run from the copy
# env: MUTMUT_VERSION=  the mutmut version recon recorded, such as 3.8.1, checked when set
# env: MUTMUT_TEST_SELECTION=  the tests lane's test folders and flags, shell-quoted, put in the copy's [tool.mutmut] when set
# env: MUTMUT_GEN_SECS=90  the cap on each target file's generation, in seconds
# proof: list-mutants on the mutation copy, a targets file naming one small source file, an --until a few minutes on and an --out of its own, which writes a catalog row a mutant
#
# What the mutation lane's PHASE before step 5 and its catalog step did by
# hand (agents/framer-recon-mutation.md), as one call (testFramer-2fw.2). In
# the Python run bp-pc2 these rig scripts held, where three JS runs that
# improvised theirs broke. It runs no test, so it needs no suite lock.
#
# 1. Checks the python imports mutmut, at MUTMUT_VERSION when set.
# 2. Puts MUTMUT_TEST_SELECTION in the copy's [tool.mutmut], when set. A
#    copy with no [tool.mutmut] gets one, with the python profile's
#    timeouts, which kept timeouts from taking a sampled run on
#    procrastinate.
# 3. mutsub.sh writes the subprocess hook and mutsub.env when a test starts
#    the SUT as a process. Every mutmut command after loads it. Without it
#    0 of 116 mutants ran on the sut-ci fixture (testFramer-own.107).
# 4. mutprep.py gen generates each target alone under its cap, or by
#    --until, and writes gen.tsv. No target generated is not measured, with
#    gen.tsv's notes, as the lane's skipped LINE gave them.
# 5. mutmut results --all true lists every id into DIR/all.txt, and
#    mutants.sh catalog writes each generated file's rows to
#    DIR/catalog.tsv: id, file, line, kind, change. The ids are mutmut's
#    own, the same on every run (VERBS.md rule 1).
#
# The tool's output goes to stderr. stdout gets one line, the catalog's
# count or the not-measured line.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../mutmut-lib.sh"

# MUTMUT_TEST_SELECTION into the copy's [tool.mutmut], with mutprep.py's
# own TOML editing. Prints why on failure.
put_selection() {
  python3 - "$MM_COPY/pyproject.toml" "$MM_RECON/mutprep.py" <<'PY'
import importlib.util, json, os, shlex, sys, tomllib
py, mp_path = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("mutprep", mp_path)
mp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mp)
sel = shlex.split(os.environ["MUTMUT_TEST_SELECTION"])
try:
    with open(py, encoding="utf-8") as f:
        lines = f.readlines()
except OSError as e:
    sys.exit(f"can't read {py}: {e}")
if mp.section(lines) is None:
    text = "".join(lines)
    if text and not text.endswith("\n"):
        text += "\n"
    text += (f"\n[tool.mutmut]\npytest_add_cli_args_test_selection = {json.dumps(sel)}\n"
             "timeout_multiplier = 3.0\ntimeout_constant = 10.0\n")
    tomllib.loads(text)
    with open(py + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(py + ".tmp", py)
else:
    mp.write_conf(py, {"pytest_add_cli_args_test_selection": sel})
PY
}

verb_body() {
  local targets out err res why env='' rc f src n files gen_ok gen_all bad
  mm_copy "$V_COPY"
  targets=$(mm_abs "$V_TARGETS") out=$(mm_abs "$V_OUT")
  [[ -s $targets ]] || verb_not_measured "no target in $V_TARGETS"
  mm_not_sut "$out" "the output folder"
  mm_python
  mm_version
  mkdir -p "$out" || verb_not_measured "can't make $out"
  err=$(mktemp "${TMPDIR:-/tmp}/list-mutants.XXXXXX") res=$(mktemp "${TMPDIR:-/tmp}/list-mutants.XXXXXX")
  # shellcheck disable=SC2064 # the paths are fixed now
  trap "rm -f '$err' '$res'" EXIT

  if [[ -n ${MUTMUT_TEST_SELECTION:-} ]]; then
    why=$(put_selection 2>&1) || verb_not_measured "couldn't set the test selection in $MM_COPY/pyproject.toml: $(tail -n 1 <<< "$why")"
  fi

  # The hook, when a test starts the SUT as a process. Its SUBPROCESS lines
  # go to DIR/mutsub.log for the lane's evidence. Exit 1 is no such test.
  bash "$MM_RECON/mutsub.sh" "$ROOT" "$MM_COPY" > "$out/mutsub.log" 2>&1
  rc=$?
  cat "$out/mutsub.log" >&2
  ((rc != 0)) || env=$(sed -n 's/^ENV: //p' "$out/mutsub.log" | tail -n 1)

  # gen rewrites gen.tsv, so an old one never reads as this call's. An old
  # catalog goes too, since it's the only source of ids and a call that
  # generates nothing leaves none.
  rm -f "$out/gen.tsv" "$out/catalog.tsv"
  (cd "$MM_COPY" && mm_load "$env" &&
    python3 "$MM_RECON/mutprep.py" gen "$MM_COPY" "$targets" "$out" \
      --secs "${MUTMUT_GEN_SECS:-90}" --until "$V_UNTIL" -- "${MM_PY[@]}") > "$err" 2>&1
  rc=$?
  cat "$err" >&2
  if ((rc != 0)); then
    why=$(awk -F'\t' '!/^#/ && NF >= 5 && $2 != "ok" { printf "%s%s: %s", (n++ ? "; " : ""), $1, $5 }' "$out/gen.tsv" 2>/dev/null)
    [[ -n $why ]] || why=$(sed -n 's/^GEN: FAILED, //p' "$err" | tail -n 1)
    verb_not_measured "no target generated (${why:-mutprep.py gen exited $rc, see $out/gen.log})"
  fi

  mm_results "$res" "$err" "$env"
  rc=$?
  cat "$err" >&2
  ((rc == 0)) || verb_not_measured "mutmut results failed, exit $rc: $(mm_why "$err")"
  cut -f1 "$res" > "$out/all.txt"

  # Each generated file's mutants, with its line from the source the copy
  # was made from, under sut/.
  : > "$out/catalog.tsv.tmp"
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    src=$ROOT/$f
    [[ -f $src ]] || src=$MM_COPY/${f#sut/}
    bash "$MM_RECON/mutants.sh" catalog "$MM_COPY/mutants/${f#sut/}" "$src" "$f" < "$out/all.txt" >> "$out/catalog.tsv.tmp" ||
      echo "list-mutants: catalog failed for $f" >&2
  done < "$out/generated.txt"
  n=$(grep -c . "$out/catalog.tsv.tmp")
  if ((n == 0)); then
    rm -f "$out/catalog.tsv.tmp"
    verb_not_measured "the catalog holds no mutant: mutmut listed $(grep -c . "$out/all.txt") ids, none in a generated file"
  fi
  mv "$out/catalog.tsv.tmp" "$out/catalog.tsv"
  files=$(cut -f2 "$out/catalog.tsv" | sort -u | grep -c .)
  gen_ok=$(grep -c . "$out/generated.txt")
  gen_all=$(grep -c . "$targets")
  bad=$((gen_all - gen_ok))
  echo "catalog: $n mutants in $files file$( ((files == 1)) || echo s), mutmut $MM_VERSION, $out/catalog.tsv$( ((bad > 0)) && echo ", $bad of $gen_all targets not measured, see gen.tsv")"
}

verb_main list-mutants "$@"

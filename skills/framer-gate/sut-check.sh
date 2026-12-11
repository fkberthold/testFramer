#!/usr/bin/env bash
# Fail a bead whose branch adds, changes or deletes a path under sut/
# outside the SUT's own test paths (testFramer-6w8.23).
# usage: sut-check.sh ROOT ID
#
# A black-box test lives under harness/<layer>/, and conv-check and the
# hand-back move it to the SUT's own test path later. In smoke run
# cc-smoke-1 a component runner capability ran tests from sut/test/, 7 of 8
# new tests landed there, and every measure counted only the 1 under
# harness/. So no bead changes sut/, a capability included.
#
# Tests that must build with the SUT, as in an sbt, Maven, Gradle or dotnet
# project, live at its own test paths (testFramer-own.235). The tests lane
# names those in run.env as SUT_TEST_PATHS, space-separated prefixes under
# sut/, such as 'sut/src/test/ sut/test/scala/'. A path under one passes.
# A prefix names a directory, and one without sut/ in front is read under
# sut/. The environment's value wins, else run.env's last line. Unset or
# empty, as for a JS or Python SUT, no sut/ path passes.
#
# It reads the branch against its merge base with main, as the other gate
# checks do, so a later change on main isn't the bead's. It prints
# `sut: added|changed|deleted <path>` for each path that fails, then a last
# line that sums it up and says where tests go.
# Exit 0 pass, 1 fail, 2 can't run: a usage error or no branch.
set -uo pipefail

[[ $# -eq 2 ]] || { sed -n '4p' "$0" >&2; exit 2; }
ROOT=${1%/} ID=$2
[[ $ROOT == /* ]] || { echo "sut-check: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
BR=bead/$ID

git -C "$ROOT" rev-parse -q --verify "$BR" >/dev/null || { echo "sut: can't run, no branch $BR"; exit 2; }
# With -z git quotes no path, such as a non-ASCII name.
diff=$(git -C "$ROOT" diff -z --name-status --no-renames "main...$BR" | tr '\0' '\n' | paste - -) ||
  { echo "sut: can't run, git diff main...$BR failed"; exit 2; }

# The prefixes, each under sut/ and ending in /.
v=${SUT_TEST_PATHS-}
if [[ -z ${SUT_TEST_PATHS+set} ]]; then
  v=$(sed -n 's/^SUT_TEST_PATHS=//p' "$ROOT/.framer/run.env" 2>/dev/null | tail -n 1)
  v=${v#[\"\']} v=${v%[\"\']}
fi
allow=()
for p in $v; do
  p=${p#./}
  [[ $p == sut/* ]] || p=sut/$p
  [[ $p == */ ]] || p=$p/
  allow+=("$p")
done

# At most SUT_CHECK_MAX paths (40) by name, so the rework note stays short.
max=${SUT_CHECK_MAX:-40}
n=0 ok=0
while IFS=$'\t' read -r how f; do
  [[ $f == sut/* ]] || continue
  for p in "${allow[@]+"${allow[@]}"}"; do
    [[ $f == "$p"* ]] && { ok=$((ok + 1)); continue 2; }
  done
  n=$((n + 1))
  (( n <= max )) || continue
  case $how in A) how=added ;; D) how=deleted ;; *) how=changed ;; esac
  echo "sut: $how $f"
done <<< "$diff"
(( n <= max )) || echo "sut: and $((n - max)) more under sut/"

if (( n == 0 )); then
  if (( ok > 0 )); then
    echo "sut: pass, $ok paths under SUT_TEST_PATHS, nothing else under sut/"
  else
    echo "sut: pass, nothing under sut/"
  fi
  exit 0
fi
paths=paths
(( n > 1 )) || paths=path
if (( ${#allow[@]} )); then
  head="the branch changes $n $paths under sut/ outside SUT_TEST_PATHS (${allow[*]}). Tests that build with the SUT go under those. Other tests"
else
  head="the branch changes $n $paths under sut/, and run.env names no SUT_TEST_PATHS. Tests"
fi
# shellcheck disable=SC2016 # $ROOT is for the worker's shell
echo "sut: fail, $head" \
  'go under harness/<layer>/, at a path whose home python3 .claude/skills/framer-recon/conventions.py where "$ROOT" harness/<layer>/<file> prints.' \
  "Move each test there, and put the rest of sut/ back as main has it."
exit 1

#!/usr/bin/env bash
# Fail a bead whose branch writes a script that does a verb's job
# (docs/design/scripts.md Enforcement, testFramer-2fw.7).
# usage: verb-check.sh ROOT ID
#
# Once recon wrote the run's verbs in .framer/scripts/, every action on the
# SUT or the harness runs through them (skills/framer-verbs/VERBS.md).
# Before the verbs, each run's agents wrote their own cover-run and
# installers, and in cc-smoke-1 one had a syntax error no one saw. So once
# INDEX.md exists, the branch may not add:
#   (a) an executable, by its mode or a #! first line, anywhere but
#       harness/<layer>/run, harness/run, under harness/support/ or in
#       .framer/scripts/. A test file is no executable, so it passes.
#   (b) a file whose name, less its extension, is a verb's, as
#       install-deps.sh, anywhere outside .framer/scripts/.
#   (c) a new or changed .framer/cover-run, kill-apply or kill-restore
#       while the verb that replaces it, cover-test or apply-mutant, is
#       present.
# A run with no INDEX.md has no verbs yet, so the check passes.
#
# It reads the branch against its merge base with main, as sut-check does,
# and prints one `verb:` line a path that fails, naming the verb or the
# place to use, then a last line that sums it up.
# Exit 0 pass, 1 fail, 2 can't run: a usage error or no branch.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERBS=$here/../framer-verbs/verbs.sh

[[ $# -eq 2 ]] || { sed -n '4p' "$0" >&2; exit 2; }
ROOT=${1%/} ID=$2
[[ $ROOT == /* ]] || { echo "verb-check: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
BR=bead/$ID

[[ -f $ROOT/.framer/scripts/INDEX.md ]] || { echo "verb: pass, the run has no verbs (no .framer/scripts/INDEX.md)"; exit 0; }
git -C "$ROOT" rev-parse -q --verify "$BR" >/dev/null || { echo "verb: can't run, no branch $BR"; exit 2; }
# Raw lines carry each path's mode and blob. With -z git quotes no path,
# and with no renames a moved file counts as the add it is.
diff=$(git -C "$ROOT" diff -z --raw --no-abbrev --no-renames --diff-filter=AM "main...$BR" | tr '\0' '\n' | paste - -) ||
  { echo "verb: can't run, git diff main...$BR failed"; exit 2; }
mapfile -t verbs < <(bash "$VERBS" list)

# What to do instead of writing VERB's script: call it when present, else
# raise a block, as framer-work's Verbs section says.
use() {
  if bash "$VERBS" path "$ROOT" "$1" >/dev/null 2>&1; then
    echo "Call .framer/scripts/$1 instead"
  else
    echo "This run's $1 isn't present, so raise a block naming the action"
  fi
}

n=0
while IFS=$'\t' read -r meta f; do
  [[ -n $f ]] || continue
  read -r _ mode _ blob how <<< "${meta#:}"
  [[ $how == A ]] && what=added || what=changed
  verb=''
  case $f in
    .framer/cover-run) verb=cover-test ;;
    .framer/kill-apply|.framer/kill-restore) verb=apply-mutant ;;
  esac
  # (c) The verb callers take over the old file, so a rewrite of it is a
  # script written for the verb's job.
  if [[ -n $verb ]] && bash "$VERBS" path "$ROOT" "$verb" >/dev/null 2>&1; then
    echo "verb: $what $f while the $verb verb is present. Call .framer/scripts/$verb instead, and leave $f as main has it"
    n=$((n + 1))
    continue
  fi
  [[ $how == A && $f != .framer/scripts/* ]] || continue
  # (b) A file named for a verb.
  base=${f##*/}
  base=${base%.*}
  for v in "${verbs[@]}"; do
    if [[ $base == "$v" ]]; then
      echo "verb: added $f, named for the verb $v. $(use "$v")"
      n=$((n + 1))
      continue 2
    fi
  done
  # (a) An executable outside the places a run keeps them.
  [[ $f =~ ^harness/([^/]+/)?run$ || $f == harness/support/* ]] && continue
  [[ $mode == 100755 || $mode == 100644 && $(git -C "$ROOT" cat-file blob "$blob" 2>/dev/null | head -c 2 | tr -d '\0') == '#!' ]] || continue
  echo "verb: added executable $f. Call its action's verb from .framer/scripts/INDEX.md." \
    "A run keeps executables only at harness/<layer>/run, harness/run, under harness/support/ and in .framer/scripts/"
  n=$((n + 1))
done <<< "$diff"

if (( n == 0 )); then
  echo "verb: pass, the branch writes no script outside the verbs and harness/'s places"
  exit 0
fi
paths=paths
(( n > 1 )) || paths=path
echo "verb: fail, $n $paths on the branch write a script the run's verbs or harness/'s places own." \
  "Call each action's verb from .framer/scripts/INDEX.md. If no verb fits, raise a block naming the action, and never write a script for it."
exit 1

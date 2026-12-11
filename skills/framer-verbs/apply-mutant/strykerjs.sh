#!/usr/bin/env bash
# framer verb body: apply-mutant on strykerjs
# env: MUTATION_DIR=  the mutation lane's folder, with strykerjs/listing.json (empty: $ROOT/.framer/logs/mutation)
# proof: apply-mutant with the catalog's first id, its file as catalog.tsv gives it (sut/...), and a git worktree of the working repo: the file changes, and git restores it
#
# The StrykerJS body of apply-mutant (VERBS.md, testFramer-2fw.2). cc-smoke-1
# had no apply, so 3 kill checks read "no apply command", and cc-smoke-3's
# lane rewrote its apply when the report glob missed (inv-b row 13). This
# one puts one catalog mutant into TREE/MUTANT_FILE with stryker.py apply on
# list-mutants' listing, whose ids are the catalog's. It refuses, exit 2
# with a `refused:` line, an id the listing lacks, a MUTANT_FILE that isn't
# the mutant's file, a tree whose text at the mutant's place differs from
# the listing's source, and the working repo's own sut/ (VERBS.md rule 4).
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
recon=$here/../../framer-recon
# shellcheck source=/dev/null
. "$here/../lib.sh"

refuse() {
  echo "refused: $*"
  exit 2
}

verb_body() {
  local listing file target out
  listing=$(realpath -m "${MUTATION_DIR:-$ROOT/.framer/logs/mutation}/strykerjs/listing.json")
  [[ -f $listing ]] || verb_not_measured "no StrykerJS listing at $listing. list-mutants writes it"
  file=$(python3 "$here/../strykerjs.py" has "$listing" "$V_MUTANT") || refuse "$V_MUTANT isn't in the listing at $listing"
  [[ $V_MUTANT_FILE == "$file" || $V_MUTANT_FILE == */"$file" ]] || refuse "$V_MUTANT is a mutant of $file, not of $V_MUTANT_FILE"
  target=$V_TREE/$V_MUTANT_FILE
  [[ -f $target ]] || refuse "no file at $target"
  [[ $(realpath "$target") != "$(realpath -m "$ROOT/sut")"/* ]] ||
    refuse "$target is in the working repo's sut/, which a verb never changes"
  if out=$(python3 "$recon/stryker.py" apply "$listing" "$V_MUTANT" "$target" 2>&1); then
    printf '%s\n' "$out"
    return 0
  fi
  [[ -z $out ]] || printf '%s\n' "$out" >&2
  refuse "$(tail -n 1 <<< "$out" | sed 's/^stryker: //')"
}

verb_main apply-mutant "$@"

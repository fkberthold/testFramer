#!/usr/bin/env bash
# framer verb body: apply-mutant on mutmut
# env: MUTMUT_COPY=<root>/.framer/logs/mutation/work  the mutation copy whose mutants/ holds mutmut's generated files
# proof: apply-mutant with the catalog's first id, its file under sut/ and a worktree of the working repo, never the repo itself, which changes that file in the worktree
#
# Puts one mutmut mutant into TREE/MUTANT_FILE, in the function its id
# names (testFramer-2fw.2). mutmut 3.8.1's own `mutmut apply` takes the
# first function with the name in any class, and run 11's kill check put
# Message.__init__'s mutants into Timing.__init__ (testFramer-own.209). So
# mutapply.py apply reads the mutant from the copy's mutants/ file, into a
# temp file, and mutapply.py check proves only that function changed. The
# file in TREE changes only after both pass. Either refusing exits 2 with
# its reason, and TREE is as it was. The caller restores the file, as
# kill-restore did, with git or a copy.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../mutmut-lib.sh"

verb_body() {
  local copy file mfile tmp why rc
  copy=${MUTMUT_COPY:-$ROOT/.framer/logs/mutation/work}
  [[ -d $V_TREE ]] || verb_not_measured "no tree at $V_TREE"
  file=$(cd "$V_TREE" && pwd)/$V_MUTANT_FILE
  mm_not_sut "$file" "the file"
  [[ -f $file ]] || verb_not_measured "no $V_MUTANT_FILE in $V_TREE"
  mfile=$copy/mutants/${V_MUTANT_FILE#sut/}
  [[ -f $mfile ]] || verb_not_measured "no mutmut file for $V_MUTANT_FILE at $mfile"
  tmp=$(mktemp "${TMPDIR:-/tmp}/apply-mutant.XXXXXX")
  # shellcheck disable=SC2064 # the path is fixed now
  trap "rm -f '$tmp'" EXIT
  why=$(python3 "$MM_HERE/../framer-run/mutapply.py" apply "$mfile" "$file" "$V_MUTANT" "$tmp" 2>&1) ||
    verb_not_measured "${why#mutapply: }"
  why=$(python3 "$MM_HERE/../framer-run/mutapply.py" check "$file" "$tmp" "$V_MUTANT" 2>&1)
  rc=$?
  ((rc == 0)) || verb_not_measured "can't apply $V_MUTANT: $why"
  # Write over the file, so it keeps its mode and any hard link.
  cat "$tmp" > "$file" || verb_not_measured "couldn't write $file"
  echo "applied $V_MUTANT to $V_MUTANT_FILE in $V_TREE"
}

verb_main apply-mutant "$@"

#!/usr/bin/env bats
# verb-check.sh fails a bead whose branch writes a script that does a
# verb's job, once recon wrote the run's verbs (testFramer-2fw.7). Before
# the verbs each run's agents wrote their own cover-run and installers. So
# with .framer/scripts/INDEX.md in place, a branch may add no executable
# outside harness/<layer>/run, harness/run, harness/support/ and
# .framer/scripts/, no file named for a verb, and no new cover-run,
# kill-apply or kill-restore while the verb that replaces it is present.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  VC="$REPO/skills/framer-gate/verb-check.sh"
  VS="$REPO/skills/framer-verbs/verbs.sh"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  R="$BATS_TEST_TMPDIR/root"
  git init -q -b main "$R"
  mkdir -p "$R/sut/lib" "$R/harness/unit" "$R/.framer"
  echo 'module.exports = 1' > "$R/sut/lib/parse.js"
  printf '#!/usr/bin/env bash\n' > "$R/harness/run"
  echo 'node --test "$TEST_FILE"' > "$R/.framer/cover-run"
  git -C "$R" add -A
  git -C "$R" commit -qm base
}

# The run's verbs as recon writes them: cover-test and apply-mutant present,
# install-deps missing, then INDEX.md.
verbs() {
  local d=$R/.framer/scripts
  bash "$VS" new cover-test "$d" >/dev/null
  bash "$VS" manifest cover-test "$d" status=present tool=node
  bash "$VS" new apply-mutant "$d" >/dev/null
  bash "$VS" manifest apply-mutant "$d" status=present tool=stryker
  bash "$VS" missing install-deps "$d" "no lock file" >/dev/null
  bash "$VS" index "$d" >/dev/null
}

# A bead branch off main. Each argument is path=content to write, with a
# +path=content for an executable one.
bead() {
  local id=$1 a f x
  shift
  git -C "$R" checkout -q -b "bead/$id" main
  for a in "$@"; do
    x=''
    [[ $a == +* ]] && x=1 a=${a#+}
    f=${a%%=*}
    mkdir -p "$(dirname "$R/$f")"
    printf '%s\n' "${a#*=}" > "$R/$f"
    [[ -z $x ]] || chmod +x "$R/$f"
    git -C "$R" add "$f"
  done
  git -C "$R" commit -qm "$id"
  git -C "$R" checkout -q main
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }

@test "a run with no INDEX.md has no verbs, so any branch passes" {
  bead framer-unit-a '+harness/unit/gen.sh=#!/usr/bin/env bash' 'harness/support/install-deps.sh=npm ci'
  run bash "$VC" "$R" framer-unit-a
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "verb: pass, the run has no verbs (no .framer/scripts/INDEX.md)" ]
}

@test "(a) an executable outside harness/'s places fails, by its mode or its #! line, naming where they go" {
  verbs
  bead framer-unit-gen '+harness/unit/gen=echo hi' 'tools/fake-editor.py=#!/usr/bin/env python3'
  run bash "$VC" "$R" framer-unit-gen
  echo "$output"
  [ "$status" -eq 1 ]
  has "verb: added executable harness/unit/gen. Call its action's verb from .framer/scripts/INDEX.md. A run keeps executables only at harness/<layer>/run, harness/run, under harness/support/ and in .framer/scripts/"
  has "verb: added executable tools/fake-editor.py. "
  has "verb: fail, 2 paths on the branch write a script the run's verbs or harness/'s places own."
  has "If no verb fits, raise a block naming the action, and never write a script for it."
  [ "${#lines[@]}" -eq 3 ]
}

@test "(b) a file named for a verb fails outside .framer/scripts/, and says to call the verb, or to block when it's missing" {
  verbs
  bead framer-cap-cover 'harness/support/cover-test.sh=nyc node' 'harness/unit/install-deps.py=import os'
  run bash "$VC" "$R" framer-cap-cover
  echo "$output"
  [ "$status" -eq 1 ]
  has "verb: added harness/support/cover-test.sh, named for the verb cover-test. Call .framer/scripts/cover-test instead"
  has "verb: added harness/unit/install-deps.py, named for the verb install-deps. This run's install-deps isn't present, so raise a block naming the action"
  has "verb: fail, 2 paths on the branch"
}

@test "(c) a new or changed cover-run, kill-apply or kill-restore fails while its verb is present" {
  verbs
  bead framer-unit-cov '.framer/cover-run=c8 node --test "$TEST_FILE"' '.framer/kill-apply=python3 apply.py' '.framer/kill-restore=git checkout .'
  run bash "$VC" "$R" framer-unit-cov
  echo "$output"
  [ "$status" -eq 1 ]
  has "verb: changed .framer/cover-run while the cover-test verb is present. Call .framer/scripts/cover-test instead, and leave .framer/cover-run as main has it"
  has "verb: added .framer/kill-apply while the apply-mutant verb is present. Call .framer/scripts/apply-mutant instead"
  has "verb: added .framer/kill-restore while the apply-mutant verb is present."
  has "verb: fail, 3 paths on the branch"
}

@test "(c) a cover-run passes while its verb is written missing" {
  verbs
  bash "$VS" missing cover-test "$R/.framer/scripts" "no coverage tool" >/dev/null
  bash "$VS" index "$R/.framer/scripts" >/dev/null
  bead framer-unit-cov '.framer/cover-run=c8 node --test "$TEST_FILE"'
  run bash "$VC" "$R" framer-unit-cov
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a layer's run, harness/run, a support env.sh, a plain test file and a verb under .framer/scripts/ pass" {
  verbs
  bead framer-cap-component \
    '+harness/component/run=#!/usr/bin/env bash' \
    '+harness/run=#!/usr/bin/env bash' \
    '+harness/support/db/env.sh=#!/usr/bin/env bash' \
    'harness/support/db/ready.sh=#!/usr/bin/env bash' \
    'harness/component/parse-test.js=import { test } from "node:test";' \
    'harness/unit/test_parse.py=def test_parse():' \
    'harness/unit/mutate.test.js=import { test } from "node:test";' \
    '+.framer/scripts/run-layer=#!/usr/bin/env bash'
  run bash "$VC" "$R" framer-cap-component
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "verb: pass, the branch writes no script outside the verbs and harness/'s places" ]
}

@test "a move counts as the add it is, and main's later files aren't the bead's" {
  verbs
  git -C "$R" checkout -q -b bead/framer-unit-mv main
  git -C "$R" mv harness/run harness/unit/go
  git -C "$R" commit -qm mv
  git -C "$R" checkout -q main
  printf '#!/usr/bin/env bash\n' > "$R/tools.sh"
  git -C "$R" add tools.sh && git -C "$R" commit -qm "main moves"
  run bash "$VC" "$R" framer-unit-mv
  echo "$output"
  [ "$status" -eq 1 ]
  has "verb: added executable harness/unit/go."
  [[ $output != *tools.sh* ]]
}

@test "no branch or a relative root can't run" {
  verbs
  run bash "$VC" "$R" framer-unit-none
  [ "$status" -eq 2 ]
  [ "$output" = "verb: can't run, no branch bead/framer-unit-none" ]
  run bash "$VC" root framer-unit-none
  [ "$status" -eq 2 ]
  run bash "$VC" "$R"
  [ "$status" -eq 2 ]
}

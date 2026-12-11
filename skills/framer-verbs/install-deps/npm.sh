#!/usr/bin/env bash
# framer verb body: install-deps on npm
# env: NPM=npm  the npm command, else FRAMER_NPM when that is set, as js-deps.sh reads it
# env: NPM_ARGS=  more arguments for the SUT's npm ci or npm install, as shell words, such as --ignore-scripts
# proof: install-deps on the working repo, with --system node@<the major CI uses>: npm ci in sut/, exit 0, npm and node in tools.tsv
#
# install-deps for a JS repo (testFramer-2fw.4, VERBS.md). Without
# --harness it installs the SUT's packages in its folder, TREE/sut or a
# copy's root: npm ci when a package-lock.json or npm-shrinkwrap.json is
# there, else npm install, which then writes no lock there. A lock npm ci refuses as out of step with
# package.json is not measured, "stale lock". A yarn, pnpm or bun lock with
# no npm lock is not measured too, since npm would install other versions.
#
# With --harness it installs the harness's own test packages, from
# harness/package.json and harness/<layer>/package.json, into
# harness/results/deps through framer-recon's js-deps.sh, as harness/run
# does, and never into the SUT's node_modules. In cc-smoke-1 the e2e runner
# installed fast-check for itself and the mutation copy couldn't load it.
#
# Then each --extra command, in the SUT's folder. tools.tsv lists npm, node
# and each --system tool.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/../lib.sh"
# shellcheck source=/dev/null
. "$here/../deps-lib.sh"
JSDEPS=$here/../../framer-recon/js-deps.sh

# npm ci's complaint about a lock out of step with package.json, as the
# reason, or nothing. LOCK names the lock for the message.
npm_stale() {
  grep -q 'can only install packages when your package.json and package-lock.json' "$LOG" || return 1
  local why
  why=$(grep -m1 -oE '(Missing|Invalid): .*' "$LOG")
  echo "stale lock: $1 disagrees with its package.json${why:+ ($why)}"
}

sut_install() {
  local f how=install lock='' why
  [[ -f $SUT/package.json ]] || deps_nm "no package.json in $(deps_rel "$SUT")"
  for f in npm-shrinkwrap.json package-lock.json; do
    [[ -f $SUT/$f ]] && lock=$SUT/$f how=ci
  done
  if [[ -z $lock ]]; then
    for f in yarn.lock pnpm-lock.yaml bun.lock bun.lockb; do
      [[ -f $SUT/$f ]] && deps_nm "$(deps_rel "$SUT/$f") locks the SUT's packages and npm doesn't read it"
    done
  fi
  deps_words "${NPM_ARGS:-}"
  # With no lock to read, npm install writes none into the SUT (rule 4).
  [[ $how == ci ]] || WORDS=(--no-package-lock ${WORDS[@]+"${WORDS[@]}"})
  echo "install-deps: npm $how in $(deps_rel "$SUT")" >> "$LOG"
  (cd "$SUT" && "$NPM" "$how" --include=dev --no-audit --no-fund ${WORDS[@]+"${WORDS[@]}"}) >> "$LOG" 2>&1 && return 0
  if [[ $how == ci ]] && why=$(npm_stale "$(deps_rel "$lock")"); then deps_nm "$why"; fi
  deps_fail "npm $how in $(deps_rel "$SUT")"
}

harness_install() {
  local rc line file why
  if [[ -z $(deps_js_pins "$HARNESS" "$DEPS") ]]; then
    echo "install-deps: no package.json in $(deps_rel "$HARNESS") or a layer, nothing to install" >> "$LOG"
    return 0
  fi
  [[ -f $JSDEPS ]] || deps_nm "the rig's framer-recon/js-deps.sh is missing"
  # js-deps.sh installs each into its folder under DEPS, skips one whose
  # files haven't changed, and holds DEPS/.lock while it installs.
  (
    # shellcheck source=/dev/null
    . "$JSDEPS" "$HARNESS" "$DEPS"
  ) >> "$LOG" 2>&1
  rc=$?
  ((rc == 0)) && return 0
  line=$(sed -n 's/^js-deps: \(couldn.t install .*\)/\1/p' "$LOG" | tail -n 1)
  file=$(sed -n 's/^couldn.t install \(.*\) with npm ci.*/\1/p' <<<"$line")
  if [[ -n $file ]] && why=$(npm_stale "${file%package.json}package-lock.json"); then deps_nm "$why"; fi
  deps_fail "${line:-js-deps.sh exited $rc}"
}

verb_body() {
  local path
  deps_start
  NPM=${NPM:-${FRAMER_NPM:-npm}}
  # js-deps.sh's npm is the same.
  export FRAMER_NPM=$NPM
  path=$(command -v "$NPM" 2>/dev/null) || deps_nm "$NPM isn't on PATH"
  deps_tool npm "$path" "$(deps_version "$NPM")"
  path=$(command -v node 2>/dev/null) && deps_tool node "$path" "$(deps_version node)"
  deps_system
  if ((V_HARNESS)); then harness_install; else sut_install; fi
  deps_extras
  deps_done
}

verb_main install-deps "$@"

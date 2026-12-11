#!/usr/bin/env bats
# js-deps.sh lets Node load the harness's own test packages in every tree
# and copy that runs harness tests (testFramer-6w8.22). In smoke run
# cc-smoke-1 the e2e runner installed fast-check for itself, the per-merge
# mutation copy ran the merged tests with plain node, and each import
# failed with ERR_MODULE_NOT_FOUND. So the run had no after score.

setup() {
  command -v node >/dev/null && command -v npm >/dev/null || skip "needs node and npm"
  JD="$BATS_TEST_DIRNAME/js-deps.sh"
  D="$BATS_TEST_TMPDIR"
  # npm installs from local folders only: no registry, no user config, its own cache.
  export npm_config_offline=true npm_config_cache="$D/npm-cache" npm_config_userconfig=/dev/null \
    npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
  unset NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS FRAMER_NPM
  # A property tool the SUT doesn't depend on, as a local package.
  mkdir -p "$D/pkgs/fakeprop"
  printf '{"name": "fakeprop", "version": "1.0.0", "type": "module", "main": "index.js"}\n' > "$D/pkgs/fakeprop/package.json"
  printf 'export const prop = () => "held";\n' > "$D/pkgs/fakeprop/index.js"
  # A mutation copy: the SUT at its root with its own node_modules, and the
  # merged harness beside it, as mutinc.sh's inc/work holds them.
  C="$D/copy"
  mkdir -p "$C/lib" "$C/node_modules/sutdep" "$C/harness/e2e"
  printf '{"name": "sut", "version": "1.0.0", "type": "module"}\n' > "$C/package.json"
  printf '{"name": "sutdep", "version": "1.0.0", "main": "index.js"}\n' > "$C/node_modules/sutdep/package.json"
  printf 'module.exports = 2;\n' > "$C/node_modules/sutdep/index.js"
  printf 'import two from "sutdep";\nexport const add = (a) => a + two;\n' > "$C/lib/core.js"
  printf '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "file:%s"}}\n' "$D/pkgs/fakeprop" > "$C/harness/package.json"
  cat > "$C/harness/e2e/prop.test.mjs" <<'JS'
import test from 'node:test';
import assert from 'node:assert/strict';
import { prop } from 'fakeprop';
import { add } from '../../lib/core.js';

test('prop holds', () => {
  assert.equal(prop(), 'held');
  assert.equal(add(1), 3);
});
JS
}

# node --test on the copy's test, from the copy, after sourcing js-deps.sh
# with the given arguments. No arguments runs plain node.
copy_run() {
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c 'set -euo pipefail; c=$1 jd=$2; shift 2; if (( $# )); then . "$jd" "$@"; fi; cd "$c" && node --test harness/e2e/prop.test.mjs' _ "$C" "$JD" "$@"
}

@test "a plain node run in the copy can't find a package only the harness installs" {
  copy_run
  [ "$status" -ne 0 ]
  [[ $output == *"ERR_MODULE_NOT_FOUND"*"Cannot find package 'fakeprop'"* ]]
}

@test "sourced, it installs the harness's packages into the deps folder, and the same run passes" {
  copy_run "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [[ $output == *"js-deps: installed harness/package.json into $D/deps with npm install"* ]]
  [[ $output == *"# pass 1"* ]]
  [ -d "$D/deps/node_modules/fakeprop" ]
  # Nothing went into the copy itself, so it's the env that carries it.
  [ ! -e "$C/harness/node_modules" ]
  [ ! -e "$C/node_modules/fakeprop" ]
}

@test "it exports the folders, NODE_PATH for require and the hook for import, and a second source adds nothing" {
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c 'set -euo pipefail; . "$1" "$2" "$3" /x/sut; . "$1" "$2" "$3" /x/sut
    printf "%s\n%s\n%s\n" "$FRAMER_JS_DEPS" "$NODE_PATH" "$NODE_OPTIONS"' _ "$JD" "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [ "${lines[-3]}" = "$D/deps:/x/sut" ]
  [ "${lines[-2]}" = "$D/deps/node_modules:/x/sut/node_modules" ]
  [ "${lines[-1]}" = "--import=\"$BATS_TEST_DIRNAME/js-deps.mjs\"" ]
  # A CommonJS test's require finds it through NODE_PATH.
  printf 'const { prop } = require("fakeprop");\nif (prop() !== "held") process.exit(1);\nconsole.log("required");\n' > "$C/harness/e2e/req.cjs"
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c '. "$1" "$2" "$3" && node "$4"' _ "$JD" "$C/harness" "$D/deps" "$C/harness/e2e/req.cjs"
  [ "$status" -eq 0 ]
  [ "$output" = required ]
}

@test "an unchanged package.json isn't installed again, and a changed one is" {
  printf '#!/usr/bin/env bash\necho "$*" >> %q\nexec npm "$@"\n' "$D/npm-calls" > "$D/npm-log"
  chmod +x "$D/npm-log"
  export FRAMER_NPM="$D/npm-log"
  copy_run "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  copy_run "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [[ $output != *"js-deps: installed"* ]]
  [ "$(grep -c . "$D/npm-calls")" -eq 1 ]
  sed -i 's/"private": true/"private": true, "description": "harness"/' "$C/harness/package.json"
  copy_run "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [ "$(grep -c . "$D/npm-calls")" -eq 2 ]
}

@test "with a package-lock.json beside it npm ci installs, and a layer's package.json gets its own folder" {
  mv "$C/harness/package.json" "$C/harness/e2e/package.json"
  echo '{"lockfileVersion": 3}' > "$C/harness/e2e/package-lock.json"
  printf '#!/usr/bin/env bash\necho "$*" >> %q\nwhile [[ $1 != --prefix ]]; do shift; done\nmkdir -p "$2/node_modules"\n' "$D/npm-calls" > "$D/npm-stub"
  chmod +x "$D/npm-stub"
  # shellcheck disable=SC2016 # expanded by the inner shell
  FRAMER_NPM="$D/npm-stub" run bash -c '. "$1" "$2" "$3" && echo "DEPS=$FRAMER_JS_DEPS"' _ "$JD" "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/npm-calls")" = "ci --prefix $D/deps/e2e --include=dev --no-audit --no-fund --prefer-offline" ]
  cmp "$C/harness/e2e/package-lock.json" "$D/deps/e2e/package-lock.json"
  [[ $output == *"js-deps: installed harness/e2e/package.json into $D/deps/e2e with npm ci"* ]]
  [ "${lines[-1]}" = "DEPS=$D/deps/e2e" ]
}

@test "with npm missing it takes devbox's npm from the tree's devbox.json" {
  mkdir -p "$D/bin"
  printf '#!/usr/bin/env bash\necho "$*" >> %q\nwhile [[ $1 != --prefix ]]; do shift; done\nmkdir -p "$2/node_modules"\n' "$D/devbox-calls" > "$D/bin/devbox"
  chmod +x "$D/bin/devbox"
  echo '{}' > "$C/devbox.json"
  # shellcheck disable=SC2016 # expanded by the inner shell
  PATH="$D/bin:$PATH" FRAMER_NPM=no-such-npm run bash -c '. "$1" "$2" "$3"' _ "$JD" "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/devbox-calls")" = "run -q -c $C -- no-such-npm install --prefix $D/deps --include=dev --no-audit --no-fund --prefer-offline" ]
}

@test "a failed install returns 1, names the file, and still exports what did install" {
  mkdir -p "$C/harness/unit"
  printf '{"name": "unit", "private": true}\n' > "$C/harness/unit/package.json"
  printf '#!/usr/bin/env bash\nwhile [[ $1 != --prefix ]]; do shift; done\n[[ $2 == */unit ]] && { echo "npm error 404" >&2; exit 1; }\nmkdir -p "$2/node_modules"\n' > "$D/npm-stub"
  chmod +x "$D/npm-stub"
  # shellcheck disable=SC2016 # expanded by the inner shell
  FRAMER_NPM="$D/npm-stub" run bash -c '. "$1" "$2" "$3"; echo "rc=$? DEPS=$FRAMER_JS_DEPS"' _ "$JD" "$C/harness" "$D/deps"
  [[ $output == *"js-deps: couldn't install harness/unit/package.json with npm install, exit 1"* ]]
  [ "${lines[-1]}" = "rc=1 DEPS=$D/deps" ]
}

# The fallback starts at each folder's node_modules, so a package's own name
# never resolves to the folder's package.json. With a hook that retried from
# main's sut/package.json, as smoke run cc-smoke-1's e2e runner did, a
# worktree test that imported the SUT by name loaded main's code.
@test "a worktree's harness gets main's SUT deps, never main's SUT by its name" {
  M="$D/main" W="$D/wt"
  mkdir -p "$M/sut/node_modules/sutdep" "$W/sut" "$W/harness/e2e"
  cp "$C/node_modules/sutdep/"* "$M/sut/node_modules/sutdep/"
  for t in "$M" "$W"; do
    printf '{"name": "mysut", "version": "1.0.0", "type": "module", "exports": "./index.js"}\n' > "$t/sut/package.json"
  done
  printf 'export const who = "main";\n' > "$M/sut/index.js"
  printf 'import two from "sutdep";\nexport const who = "tree" + two;\n' > "$W/sut/index.js"
  cp "$C/harness/package.json" "$W/harness/"
  printf 'import { who } from "../../sut/index.js";\nimport { prop } from "fakeprop";\nconsole.log(who, prop());\n' > "$W/harness/e2e/bypath.mjs"
  printf 'import { who } from "mysut";\nconsole.log(who);\n' > "$W/harness/e2e/byname.mjs"
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c '. "$1" "$2/harness" "$3" "$2/sut" "$4/sut" && node "$2/harness/e2e/bypath.mjs"' _ "$JD" "$W" "$D/deps" "$M"
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "tree2 held" ]
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c '. "$1" "$2/harness" "$3" "$2/sut" "$4/sut" && node "$2/harness/e2e/byname.mjs"' _ "$JD" "$W" "$D/deps" "$M"
  [ "$status" -ne 0 ]
  [[ $output == *"Cannot find package 'mysut'"* ]]
  [[ $output != *main* ]]
}

@test "a harness with no package.json and no folder given leaves Node's env alone" {
  rm "$C/harness/package.json"
  # shellcheck disable=SC2016 # expanded by the inner shell
  run bash -c 'set -euo pipefail; . "$1" "$2" "$3"; echo "[${NODE_OPTIONS-unset}|${FRAMER_JS_DEPS-unset}]"' _ "$JD" "$C/harness" "$D/deps"
  [ "$status" -eq 0 ]
  [ "$output" = "[unset|unset]" ]
}

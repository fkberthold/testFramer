#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/js.md and print one result line
# for each, to refresh the profile's command records. The sample is an npm
# project. The pnpm, yarn and failure checks run on copies of it in a temp
# directory that is removed on exit. Takes about five minutes warm.
# usage: profiles/samples/js/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
false_test=$here/sut/tests/unit/zz_false.test.ts
trap 'rm -rf "$scratch" "$false_test"' EXIT
unexpected=0
# npx downloads into this cache, not the user's, during the npx check.
export NPX_CACHE=$scratch/npx-cache

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter and color
# codes are skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | sed 's/\x1b\[[0-9;]*m//g' |
    grep -v -e '^Info:' -e '^[[:space:]]*$' -e '^Error: error running script' |
    grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, as the profile says to.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && devbox run -- "cd sut && $cmd" 2>&1 </dev/null)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1 </dev/null)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# copy_sample <name>: print the path of a fresh copy with no installs or output.
copy_sample() {
  local dest=$scratch/$1
  mkdir -p "$dest"
  cp "$here/devbox.json" "$here/devbox.lock" "$dest/"
  tar -C "$here" -cf - --exclude=node_modules --exclude=coverage --exclude=reports \
    --exclude=results.xml --exclude=test-results --exclude=.stryker-tmp sut |
    tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'echo "node $(node --version), npm $(npm --version)"'
in_sut "$here" 0 'npm config get prefix'
at_root "$here" 0 'devbox run --pure -- "cd sut && npm config get prefix"'
in_sut "$here" 0 'npx --no -- tree-sitter --version || echo "no host tree-sitter"'
at_root "$here" 0 'devbox run --pure -- "cd sut && { npx --no -- tree-sitter --version 2>/dev/null || echo no host globals; }"'

echo "== npm project: the sample"
rm -rf "$here/sut/node_modules" "$here/sut/coverage" "$here/sut/reports" \
  "$here/sut/results.xml" "$here/sut/test-results"
in_sut "$here" 0 'npm ci' 'added'
in_sut "$here" 0 'npx vitest run' 'Tests '
for layer in unit component api e2e; do
  in_sut "$here" 0 "npx vitest run tests/$layer" 'Tests '
done
in_sut "$here" 0 'npx vitest run --reporter=junit --outputFile=results.xml && grep -o "tests=\"[0-9]*\" failures=\"[0-9]*\"" results.xml | head -n 1'
in_sut "$here" 0 'npx vitest run --coverage' 'All files'
in_sut "$here" 0 'npx vitest run --coverage --coverage.reporter=json-summary > /dev/null && node -p "require(\"./coverage/coverage-summary.json\").total.lines.pct"'
in_sut "$here" 0 'npx c8 --reporter=text --include=src npx vitest run tests/e2e' 'cli.ts'
in_sut "$here" 0 'node --test "tests/node/*.test.ts"' 'pass'
in_sut "$here" 1 'node --test tests/node/' 'Cannot find module'
in_sut "$here" 0 'node --test --experimental-test-coverage --test-coverage-include="src/**" "tests/node/*.test.ts"' 'core.ts'
in_sut "$here" 0 'NODE_OPTIONS=--experimental-vm-modules npx jest' '^Tests:'
in_sut "$here" 0 'NODE_OPTIONS=--experimental-vm-modules npx jest --coverage' 'All files'
in_sut "$here" 0 'NODE_OPTIONS=--experimental-vm-modules npx jest --coverage --coverageProvider=v8' 'All files'
in_sut "$here" 0 'npx tsc --noEmit -p . && echo "tsc clean"'

echo "== fast-check"
in_sut "$here" 0 'npx vitest run tests/unit/properties.test.ts' 'Tests '
# A property that is false on purpose shows the replay values. FC_SEED and
# FC_PATH feed them back in.
cat >"$false_test" <<'EOF'
import fc from "fast-check";
import { split } from "../../src/core.ts";

const replay = process.env.FC_SEED
  ? { seed: Number(process.env.FC_SEED), path: process.env.FC_PATH, endOnFailure: true }
  : {};

it("shares are all equal (false on purpose)", () => {
  fc.assert(fc.property(fc.nat(1000), fc.integer({ min: 1, max: 9 }), (t, n) => new Set(split(t, n)).size === 1), replay);
});
EOF
out=$(cd "$here" && devbox run -- 'cd sut && npx vitest run tests/unit/zz_false.test.ts' 2>&1)
seed=$(printf '%s\n' "$out" | sed -n 's/.*seed: \(-\?[0-9]*\), path: "\([0-9:]*\)".*/\1/p' | head -n 1)
path=$(printf '%s\n' "$out" | sed -n 's/.*seed: \(-\?[0-9]*\), path: "\([0-9:]*\)".*/\2/p' | head -n 1)
in_sut "$here" 1 'npx vitest run tests/unit/zz_false.test.ts' 'Counterexample'
in_sut "$here" 1 "FC_SEED=$seed FC_PATH=$path npx vitest run tests/unit/zz_false.test.ts" 'Counterexample|Shrunk'
rm -f "$false_test"

echo "== Stryker"
in_sut "$here" 0 'npx stryker run' 'All files'
in_sut "$here" 0 'npx stryker run --incremental' 'Done in'
in_sut "$here" 0 'npx stryker run --incremental' 'reused'
in_sut "$here" 0 'npx stryker run --testRunner jest --testRunnerNodeArgs --experimental-vm-modules --mutate src/core.ts --reporters clear-text' 'All files'

echo "== Playwright"
in_sut "$here" 0 'echo "$PLAYWRIGHT_BROWSERS_PATH"'
in_sut "$here" 0 'npx playwright test' 'passed|failed'
at_root "$here" 0 'devbox run --pure -- "cd sut && npx vitest run && npx playwright test"' 'passed|failed'
in_sut "$here" 1 'unset PLAYWRIGHT_BROWSERS_PATH && npx playwright install --only-shell chromium && npx playwright test' 'error while loading'

echo "== npx fetches what the project lacks"
# --cache keeps the download out of the user's npm cache.
in_sut "$here" 0 'npx --cache "$NPX_CACHE" mocha --version' 'will be installed|^[0-9]'
in_sut "$here" 1 'npx --cache "$NPX_CACHE" --no -- nyc --version' 'canceled'

echo "== Node without the nodejs package"
h=$(copy_sample nonode)
at_root "$h" 0 'devbox rm nodejs@24 playwright-test@1.63.0'
in_sut "$h" 0 'command -v node && node --version' '^v'

echo "== Playwright newer than the nix browsers"
m=$(copy_sample pwskew)
in_sut "$m" 1 'npm install --no-save @playwright/test@1.65.1 > /dev/null && npx playwright test' 'Executable doesn.t exist'

echo "== Jest config variants: a copy"
j=$(copy_sample jestcfg)
in_sut "$j" 0 'npm ci' 'added'
sed -i 's/, { useESM: true }/, {}/; /extensionsToTreatAsEsm/d' "$j/sut/jest.config.js"
in_sut "$j" 1 'npx jest' 'Must use import|TS1295'
cp "$here/sut/jest.config.js" "$j/sut/jest.config.js"
sed -i 's|roots: \["<rootDir>/src", |roots: [|' "$j/sut/jest.config.js"
in_sut "$j" 0 'NODE_OPTIONS=--experimental-vm-modules npx jest --coverage | grep -c "\.ts "' '^[0-9]'

echo "== TypeScript 7 with ts-jest: a copy"
t=$(copy_sample ts7)
in_sut "$t" 0 'npm install -D typescript@7' 'peer typescript|added'
in_sut "$t" 1 'NODE_OPTIONS=--experimental-vm-modules npx jest' 'does not expose'
in_sut "$t" 0 'npm install -D typescript@npm:@typescript/typescript6 @typescript/native@npm:typescript@^7.0.2 && NODE_OPTIONS=--experimental-vm-modules npx jest' '^Tests:'
in_sut "$t" 0 'npx tsc --version && npx tsc6 --version' 'Version'

echo "== pnpm project: a copy using devbox's pnpm package"
p=$(copy_sample pnpm)
at_root "$p" 0 'devbox add pnpm@latest'
in_sut "$p" 0 'pnpm --version'
in_sut "$p" 0 'pnpm import && rm package-lock.json' 'Done'
in_sut "$p" 1 'pnpm install --frozen-lockfile' 'IGNORED_BUILDS'
rm -rf "$p/sut/node_modules"
in_sut "$p" 0 'pnpm install --frozen-lockfile --config.strict-dep-builds=false' 'Done'
in_sut "$p" 0 'pnpm exec vitest run' 'Tests '
in_sut "$p" 0 'pnpm test' 'Tests '
# A one-year gate shows the release-age check without waiting for a fresh release.
in_sut "$p" 1 'pnpm add -D mocha --config.minimum-release-age=525600' 'MINIMUM_RELEASE_AGE|ERR_PNPM'
in_sut "$p" 0 'pnpm add -D mocha --config.minimum-release-age=0 --config.strict-dep-builds=false' 'Done'
in_sut "$p" 0 'pnpm approve-builds "!@parcel/watcher" && cat pnpm-workspace.yaml' 'parcel'

echo "== pnpm through corepack: a copy with packageManager set"
c=$(copy_sample corepack)
sed -i 's/"packages": \[/"env": { "DEVBOX_COREPACK_ENABLED": "1" },\n  "packages": [/' "$c/devbox.json"
in_sut "$c" 0 'npm pkg set packageManager=pnpm@12.23.0 && command -v pnpm && pnpm --version' '^[0-9]'

echo "== yarn classic project: a copy"
y=$(copy_sample yarn1)
at_root "$y" 0 'devbox add yarn@latest'
in_sut "$y" 1 'yarn import' 'corrupted'
rm -f "$y/sut/package-lock.json"
in_sut "$y" 0 'yarn install' 'Done'
in_sut "$y" 1 'yarn vitest run' 'Cannot find package'
in_sut "$y" 0 'yarn add -D vite && yarn vitest run' 'Tests '
in_sut "$y" 0 'rm -rf node_modules && yarn install --frozen-lockfile' 'Done'

echo "== yarn berry project: a copy"
b=$(copy_sample berry)
rm -f "$b/sut/package-lock.json"
at_root "$b" 0 'devbox add yarn-berry@latest'
in_sut "$b" 0 'yarn config get npmMinimalAgeGate'
in_sut "$b" 1 'YARN_NPM_MINIMAL_AGE_GATE=525600 yarn install' 'quarantined'
in_sut "$b" 0 'YARN_NPM_MINIMAL_AGE_GATE=0 yarn install && ls -a | grep pnp' 'pnp'
in_sut "$b" 0 'rm -f .pnp.cjs .pnp.loader.mjs && yarn install --immutable && ls -a | grep pnp' 'pnp'
in_sut "$b" 1 'yarn vitest run' 'peer dependency'
in_sut "$b" 0 'YARN_NPM_MINIMAL_AGE_GATE=0 yarn add -D vite && yarn vitest run' 'Tests '
in_sut "$b" 1 'NODE_OPTIONS=--experimental-vm-modules yarn jest' 'tried to access'
in_sut "$b" 0 'export YARN_NODE_LINKER=node-modules YARN_NPM_MINIMAL_AGE_GATE=0 && yarn install && NODE_OPTIONS=--experimental-vm-modules yarn jest' '^Tests:'

echo "== pre-warm: install from the npm cache with the network off"
w=$(copy_sample offline)
in_sut "$w" 0 'npm ci --offline && npx vitest run' 'Tests '

echo "== $unexpected unexpected"
((unexpected == 0))

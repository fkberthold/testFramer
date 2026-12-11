---
profile: js
kind: language
origin: preset
checked: 2026-11-26
devbox: [nodejs@24, playwright-test@1.63.0, pnpm@latest, yarn@latest, yarn-berry@latest]
---
# JavaScript and TypeScript profile

Covers JavaScript and TypeScript test tools under Node, and the npm, pnpm and
yarn package managers under devbox. Browser setup beyond the one Playwright
recipe here, schema-driven API tests, databases and network chaos live in the
cross-language profiles. Bun and Deno have no preset.

Every record below ran on 2026-11-26 in `profiles/samples/js/` on a NixOS host
with devbox 0.17.2. The sample is a TypeScript ESM project that Node runs
without a build step. `check.sh` beside the sample re-runs all of the records.
In the VM, which has devbox 0.22.0 and nix-ld, it gave 1 unexpected result.
That record expects the host's `node` (see Pitfalls).

## Detection

| Signal | Means |
|---|---|
| `package.json` | JavaScript or TypeScript project |
| `tsconfig.json`, `*.ts`, `*.tsx` | TypeScript. See Pitfalls on TypeScript 7. |
| `package-lock.json` | npm project. See Environment, npm. |
| `pnpm-lock.yaml`, `pnpm-workspace.yaml` | pnpm project. See Environment, pnpm. |
| `yarn.lock` whose header says `yarn lockfile v1` | yarn classic project. See Environment, yarn classic. |
| `yarn.lock` with `__metadata:`, `.yarnrc.yml` | yarn berry project. See Environment, yarn berry. |
| `.pnp.cjs`, or `.yarnrc.yml` without `nodeLinker: node-modules` | yarn Plug'n'Play. See Pitfalls. |
| `packageManager` in `package.json` | the package manager and version the SUT pins |
| `bun.lock`, `bun.lockb`, `deno.json` | Bun or Deno. No preset, so research it. |
| `engines.node` in `package.json`, `.nvmrc`, `.node-version` | Node version to add to devbox |
| `scripts` in `package.json` | commands: the SUT's own test, build and start scripts |
| `npm test`, `pnpm test`, `yarn test` in `.github/workflows/*.yml` | commands: the CI job runs the SUT's tests |
| `vitest.config.*`, `vitest` in `devDependencies` | existing: Vitest (Unit, Component) |
| `jest.config.*`, a `jest` key in `package.json` | existing: Jest (Unit, Component) |
| `.mocharc.*`, `mocha` in `devDependencies` | existing: Mocha (Unit). No preset entry. |
| `node --test` in `scripts` | existing: node:test (Unit) |
| `@vitest/coverage-*`, `c8`, `nyc` or `.nycrc*`, `collectCoverage` in Jest config | existing: that coverage tool (Coverage) |
| `fast-check` in `devDependencies` | existing: fast-check (Property) |
| `stryker.config.*`, `stryker.conf.*`, `@stryker-mutator/core` | existing: Stryker (Mutation) |
| `playwright.config.*`, `@playwright/test` | existing: Playwright (E2E) |
| `cypress.config.*`, `cypress` in `devDependencies` | existing: Cypress (E2E). No preset entry, see `browser.md`. |
| `supertest` in `devDependencies` | existing: supertest (API) |

## Environment

Add the Node major that matches `engines.node` or `.nvmrc`. Vitest 5 supports
Node 22.12+, 24 and 26+, so it doesn't run on 25. Node 24 still ships corepack.
Node 25 and later don't.

| Package | Add when | Version checked |
|---|---|---|
| `nodejs@<major>` | always, matching the SUT | 24.12.0 from `nodejs@24`. `nodejs@26` resolves to 26.11.1. |
| `pnpm@latest` | pnpm project, unless corepack supplies it | 12.9.0. npm's latest was 12.23.0. |
| `yarn@latest` | yarn classic project | 1.22.22 |
| `yarn-berry@latest` | yarn berry project | 4.18.1 |
| `playwright-test@<version>` | Playwright on NixOS, matching the SUT's `@playwright/test` | 1.63.0, the newest devbox listed |

The nodejs plugin adds corepack shims when `DEVBOX_COREPACK_ENABLED` is set
to any non-empty value. Corepack then fetches the version in `packageManager`
on first use.

```json
"env": { "DEVBOX_COREPACK_ENABLED": "1" }
```

With Playwright, add this init hook so every command sees devbox's browsers.

```json
"init_hook": [
  "export PLAYWRIGHT_BROWSERS_PATH=$(grep -o '/nix/store/[^/]*-playwright-browsers' \"$(command -v playwright)\" | head -n 1)"
]
```

### devbox

- `devbox add nodejs@<major>`
  - does: adds Node, run at the working repo root
  - result: exit 0, 3.8 s
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run -- 'cd sut && pwd'`
  - does: shows the wrapper lands in the SUT
  - result: exit 0, `.../profiles/samples/js/sut`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `echo "node $(node --version), npm $(npm --version)"`
  - does: shows which Node and npm run
  - result: exit 0, `node v24.12.0, npm 11.6.2`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `npm config get prefix`
  - does: shows where `npm install -g` writes
  - result: exit 0, `/home/<user>/.npm-global`, the host's prefix, from the host's `NPM_CONFIG_PREFIX`
  - checked: 2026-11-26, sample, npm 11.6.2
- `devbox run --pure -- 'cd sut && npm config get prefix'`
  - does: the same with the host environment dropped, run at the working repo root
  - result: exit 0, `/nix/store/...-nodejs-24.12.0`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run --pure -- 'cd sut && npx vitest run && npx playwright test'`
  - does: runs the suites with no host PATH, run at the working repo root
  - result: exit 0, `23 passed` then `1 passed (1.7s)`
  - checked: 2026-11-26, sample, devbox 0.17.2

### npm

- `npm ci`
  - does: installs exactly what `package-lock.json` says. Fails on a stale lock.
  - result: exit 0, `added 565 packages, and audited 566 packages in 6s`
  - checked: 2026-11-26, sample, npm 11.6.2
- `npm install -D <package> ...`
  - does: adds test tools to `package.json` and the lock
  - result: exit 0, `added 51 packages ... in 10s` for vitest, @vitest/coverage-v8, fast-check and @types/node
  - checked: 2026-11-26, sample, npm 11.6.2
- `npx --no -- <tool> <args>`
  - does: runs a tool the project has, and fails if it would need a download
  - result: exit 1 for a missing tool, `npx canceled due to missing packages and no YES option: ["nyc@18.0.0"]`
  - checked: 2026-11-26, sample, npm 11.6.2
- `npx tsc --noEmit -p .`
  - does: type-checks the SUT, which no test runner here does
  - result: exit 0, no output
  - checked: 2026-11-26, sample, typescript 6.0.3

### pnpm

Pass both `--config` flags on a fresh install or an add. They change no SUT
file. See Pitfalls for what each one gets past.

- `devbox add pnpm@latest`
  - does: adds pnpm, run at the working repo root
  - result: exit 0, 490 ms
  - checked: 2026-11-26, sample copy, pnpm 12.9.0
- `pnpm install --frozen-lockfile --config.strict-dep-builds=false`
  - does: installs from `pnpm-lock.yaml` without failing on unreviewed build scripts
  - result: exit 0, `Done in 379ms using pnpm v12.9.0`
  - checked: 2026-11-26, sample copy, pnpm 12.9.0
- `pnpm exec <tool> <args>`
  - does: runs a project tool
  - result: exit 0, `Tests 23 passed (23)` from `pnpm exec vitest run`. `pnpm test` gave the same.
  - checked: 2026-11-26, sample copy, pnpm 12.9.0
- `pnpm add -D <package> --config.minimum-release-age=0 --config.strict-dep-builds=false`
  - does: adds a test tool
  - result: exit 0, `Done in 1.1s using pnpm v12.9.0`
  - checked: 2026-11-26, sample copy, pnpm 12.9.0
- `npm pkg set packageManager=pnpm@<version> && pnpm --version`
  - does: pins pnpm for corepack, with `DEVBOX_COREPACK_ENABLED` set and no pnpm package
  - result: exit 0, `12.23.0`, downloaded by corepack on first use
  - checked: 2026-11-26, sample copy, corepack from Node 24.12.0

### yarn classic

Yarn 1 doesn't install peer dependencies. Vitest 5 needs `vite` added by hand.

- `devbox add yarn@latest`
  - does: adds yarn 1, run at the working repo root
  - result: exit 0, 501 ms
  - checked: 2026-11-26, sample copy, yarn 1.22.22
- `yarn install --frozen-lockfile`
  - does: installs from `yarn.lock`. Fails on a stale lock.
  - result: exit 0, `Done in 4.07s.`
  - checked: 2026-11-26, sample copy, yarn 1.22.22
- `yarn add -D <package> ...`
  - does: adds test tools
  - result: exit 0, then `Tests 23 passed (23)` from `yarn vitest run` after `yarn add -D vite`
  - checked: 2026-11-26, sample copy, yarn 1.22.22
- `yarn <tool> <args>`
  - does: runs a project tool
  - result: exit 0, `Tests 23 passed (23)` from `yarn vitest run`
  - checked: 2026-11-26, sample copy, yarn 1.22.22

### yarn berry

Berry defaults to Plug'n'Play, with no `node_modules`. Set `YARN_NODE_LINKER`
on every yarn command to get a `node_modules` tree without editing the SUT.

- `devbox add yarn-berry@latest`
  - does: adds yarn 4, run at the working repo root
  - result: exit 0, 466 ms
  - checked: 2026-11-26, sample copy, yarn 4.18.1
- `yarn install --immutable`
  - does: installs from `yarn.lock`. Fails on a stale lock.
  - result: exit 0, `Done with warnings`, `.pnp.cjs` written
  - checked: 2026-11-26, sample copy, yarn 4.18.1
- `YARN_NPM_MINIMAL_AGE_GATE=0 yarn add -D <package> ...`
  - does: adds test tools
  - result: exit 0, then `Tests 23 passed (23)` from `yarn vitest run` after adding `vite`
  - checked: 2026-11-26, sample copy, yarn 4.18.1
- `export YARN_NODE_LINKER=node-modules && yarn install && <command>`
  - does: installs a `node_modules` tree for tools that fail under Plug'n'Play
  - result: exit 0, `Tests: 14 passed, 14 total` from Jest
  - checked: 2026-11-26, sample copy, yarn 4.18.1

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | Vitest | CLI SUT. Spawn it with `child_process` and check stdout and exit code. | 2 tests, 1.5 s wall. No new packages. |
| E2E | Playwright | web UI, on NixOS through devbox's `playwright-test` | 1 test, 2.9 s wall with server start. 3 packages plus a 262 MB browser. |
| E2E | `browser.md` | another browser tool, or no nixpkgs match for the SUT's Playwright | see that profile |
| API | Vitest | HTTP service. Start it on port 0 and call it with built-in `fetch`. | 2 tests. No new packages. |
| API | supertest | a Node `http.Server` or request handler, tested in process | 1 test. 28 packages. |
| API | `api.md` | the SUT publishes an OpenAPI or GraphQL schema | see that profile |
| Component | Vitest | modules with collaborators replaced by `vi.mock` | 4 tests, 1.2 s wall |
| Unit | Vitest | any TypeScript or ESM project. Runs TypeScript with no build step. | 14 tests, 1.3 s wall. 51 packages in 10 s. |
| Unit | Jest | the SUT already uses Jest, or CommonJS code | 14 tests, 1.6 s wall. 253 packages with ts-jest, in 17 s. |
| Unit | node:test | no installs wanted. Node 24 runs `.ts` files directly. | 2 tests, 0.3 s wall. No packages. |
| Coverage | @vitest/coverage-v8 | Vitest is the runner | 2.0 s wall, against 1.9 s without. Writes `coverage/`. |
| Coverage | Jest | Jest is the runner. Coverage is built in. | 2.4 s wall. Writes `coverage/`. |
| Coverage | c8 | E2E tests start the SUT as a Node subprocess | `cli.ts` reached 86.95% of lines from E2E alone. 55 packages. |
| Coverage | node:test | node:test is the runner. The flag is experimental. | 0.3 s wall |
| Property | fast-check | pure functions with invariants. Runs under Vitest or Jest. | 2 properties, 100 runs each, 1.4 s wall |
| Property | `api.md` | property tests driven by an HTTP schema | see that profile |
| Mutation | Stryker | unit and component tests over in-process code, with the Vitest or Jest runner | 102 mutants in 35 s at concurrency 2. Incremental rerun 6 s. 173 packages. Writes `reports/`. |
| Chaos | Vitest | a collaborator's failure, injected with `vi.mock` | 1 test in the component suite |
| Chaos | `chaos.md` | network or process faults between services | see that profile |

## Tools

### Vitest

- jobs: Unit, Component, API, E2E, Chaos
- package: `vitest`
- version: 5.1.2
- docs: https://vitest.dev/guide/cli

The sample sets `globals: true`, so its unit tests run under Jest unchanged.
Vitest transpiles TypeScript and doesn't type-check it. A file passed on the
command line must also match `test.include`.

- `npx vitest run`
  - does: runs every test once and exits
  - result: exit 0, `Tests 23 passed (23)`, 1.9 s wall
  - checked: 2026-11-26, sample, Vitest 5.1.2
- `npx vitest run tests/<layer>`
  - does: runs one layer by directory
  - result: exit 0. unit `14 passed`, component `4 passed`, api `3 passed`, e2e `2 passed`, each 1.2 to 1.5 s wall
  - checked: 2026-11-26, sample, Vitest 5.1.2
- `npx vitest run --reporter=junit --outputFile=results.xml`
  - does: writes machine-readable results
  - result: exit 0, `tests="23" failures="0"` in `results.xml`
  - checked: 2026-11-26, sample, Vitest 5.1.2

### Jest

- jobs: Unit, Component, Coverage
- package: `jest`, plus `ts-jest` and `typescript` for TypeScript
- version: 30.5.2, ts-jest 29.4.15, typescript 6.0.3
- docs: https://jestjs.io/docs/ecmascript-modules

For an ESM TypeScript project, ts-jest needs ESM mode and Node needs a flag.
Jest's ESM support is experimental and prints one warning per worker.

```js
export default {
  testEnvironment: "node",
  roots: ["<rootDir>/src", "<rootDir>/tests/unit"],
  collectCoverageFrom: ["src/**/*.ts"],
  extensionsToTreatAsEsm: [".ts"],
  transform: { "^.+\\.ts$": ["ts-jest", { useESM: true }] },
};
```

- `NODE_OPTIONS=--experimental-vm-modules npx jest`
  - does: runs the Jest suite
  - result: exit 0, `Tests: 14 passed, 14 total`, 1.6 s wall
  - checked: 2026-11-26, sample, Jest 30.5.2, ts-jest 29.4.15
- `NODE_OPTIONS=--experimental-vm-modules npx jest --coverage`
  - does: coverage with Babel's instrumenter, the default
  - result: exit 0, `All files | 33.33 | 29.03 | 44.44 | 32.5`
  - checked: 2026-11-26, sample, Jest 30.5.2
- `NODE_OPTIONS=--experimental-vm-modules npx jest --coverage --coverageProvider=v8`
  - does: coverage from V8
  - result: exit 0, `All files | 27.61 | 84.61 | 60 | 27.61`. It counts unloaded files differently from Babel.
  - checked: 2026-11-26, sample, Jest 30.5.2

### node:test

- jobs: Unit, Coverage
- package: none, built into Node
- version: Node 24.12.0
- docs: https://nodejs.org/docs/latest-v24.x/api/test.html

Node 24.12 strips TypeScript types by default. Imports must name the `.ts`
file, and Node won't strip files under `node_modules`.

- `node --test "tests/node/*.test.ts"`
  - does: runs the files that match the glob
  - result: exit 0, `pass 2`, 0.3 s wall
  - checked: 2026-11-26, sample, Node 24.12.0
- `node --test --experimental-test-coverage --test-coverage-include="src/**" "<glob>"`
  - does: runs with V8 coverage, limited to the source
  - result: exit 0, `core.ts | 75.86 | 75.00 | 75.00`
  - checked: 2026-11-26, sample, Node 24.12.0

### supertest

- jobs: API
- package: `supertest`, plus `@types/supertest` for TypeScript
- version: 7.3.2
- docs: https://github.com/forwardemail/supertest

`request(server)` binds a server that isn't listening to a free port.

- `npx vitest run tests/api`
  - does: runs the fetch and supertest API tests
  - result: exit 0, `Tests 3 passed (3)`
  - checked: 2026-11-26, sample, supertest 7.3.2

### Playwright

- jobs: E2E
- package: `@playwright/test`, pinned to the devbox `playwright-test` version
- version: 1.63.0
- docs: https://playwright.dev/docs/browsers

The sample's config starts the SUT with `webServer` on a fixed port and waits
for its URL. Check the port is free first. Browsers downloaded by
`npx playwright install` don't start on NixOS (see Pitfalls).

- `npx playwright test`
  - does: starts the SUT and runs the browser test
  - result: exit 0, `1 passed (1.6s)`, 2.9 s wall
  - checked: 2026-11-26, sample, Playwright 1.63.0, nix browsers
- `echo "$PLAYWRIGHT_BROWSERS_PATH"`
  - does: shows the init hook found devbox's browsers
  - result: exit 0, `/nix/store/...-playwright-browsers`
  - checked: 2026-11-26, sample, playwright-test 1.63.0

### @vitest/coverage-v8

- jobs: Coverage
- package: `@vitest/coverage-v8`
- version: 5.1.2
- docs: https://vitest.dev/guide/coverage

Untested files appear only when `coverage.include` is set. The sample sets
`include: ["src/**/*.ts"]`.

- `npx vitest run --coverage`
  - does: runs the suite with V8 coverage
  - result: exit 0, `All files | 71.42 | 64.51 | 88.88 | 72.5`
  - checked: 2026-11-26, sample, @vitest/coverage-v8 5.1.2
- `npx vitest run --coverage --coverage.reporter=json-summary && node -p "require(\"./coverage/coverage-summary.json\").total.lines.pct"`
  - does: prints the line total alone, for the recon report
  - result: exit 0, `72.5`
  - checked: 2026-11-26, sample, @vitest/coverage-v8 5.1.2

### c8

- jobs: Coverage
- package: `c8`
- version: 12.0.0
- docs: https://github.com/bcoe/c8

c8 sets `NODE_V8_COVERAGE`, which Node passes to child processes. It measures
a CLI or server that tests start as a subprocess.

- `npx c8 --reporter=text --include=src npx vitest run tests/e2e`
  - does: measures the code that E2E tests reach through a subprocess
  - result: exit 0, `cli.ts | 86.95 | 60 | 100 | 86.95 | 8-10`. Vitest's own coverage gave `cli.ts` 36.36% for the whole suite.
  - checked: 2026-11-26, sample, c8 12.0.0

Explore's connector for c8's and Istanbul's `lcov` reporter is
`../.claude/skills/framer-run/tree/lcov.py`. It groups files by workspace, else by directory.

- `npx c8@10.1.3 --reporter=lcov --all --src src --include "src/**" npm test && python3 ../.claude/skills/framer-run/tree/lcov.py coverage/lcov.info --base . --out lcov.tree.json && python3 ../.claude/skills/framer-run/tree/check.py lcov.tree.json`
  - does: writes LCOV, turns it into an Explore coverage tree and validates it
  - result: exit 0, `lcov.tree.json: ok, coverage (lcov): 1 groups, 3 files`
  - checked: 2026-12-04, fixture sut-lib, c8 10.1.3

### fast-check

- jobs: Property
- package: `fast-check`
- version: 4.11.0
- docs: https://fast-check.dev/docs/tutorials/quick-start/read-test-reports/

A failure prints `{ seed, path, endOnFailure: true }`. Pass that object as the
second argument to `fc.assert` to replay the shrunk counterexample.
`numRuns` defaults to 100.

- `npx vitest run <test file>`
  - does: runs the properties
  - result: exit 0, `Tests 2 passed (2)`
  - checked: 2026-11-26, sample, fast-check 4.11.0
- `npx vitest run <test file with a false property>`
  - does: shows the report for a failing property
  - result: exit 1, `Counterexample: [406,3]` after `{ seed: 1385409410, path: "2:1:0:2:1:1", endOnFailure: true }`
  - checked: 2026-11-26, sample, fast-check 4.11.0
- `FC_SEED=<seed> FC_PATH=<path> npx vitest run <test file>`
  - does: replays it, with the test passing both values to `fc.assert`
  - result: exit 1, the same counterexample, `Shrunk 0 time(s)`
  - checked: 2026-11-26, sample, fast-check 4.11.0

### Stryker

- jobs: Mutation
- package: `@stryker-mutator/core`, plus `@stryker-mutator/vitest-runner` or `@stryker-mutator/jest-runner`
- version: 10.1.1
- docs: https://stryker-mutator.io/docs/stryker-js/configuration/

Stryker's default concurrency is one less than the core count. Set
`concurrency` to fit memory.

```json
{
  "testRunner": "vitest",
  "vitest": { "configFile": "vitest.config.ts" },
  "mutate": ["src/**/*.ts"],
  "reporters": ["clear-text", "progress", "html", "json"],
  "concurrency": 2
}
```

- `npx stryker run`
  - does: mutates the source and runs the covering tests against each mutant
  - result: exit 0, 102 mutants: 62 killed, 2 timed out, 16 survived, 22 with no coverage. Score 62.75. 35 s wall.
  - checked: 2026-11-26, sample, Stryker 10.1.1, vitest-runner 10.1.1
- `npx stryker run --incremental`
  - does: reuses results from `reports/stryker-incremental.json` for unchanged code
  - result: exit 0, `102 of 102 mutant result(s) are reused`, 6.4 to 7.1 s wall. The first run, with no file yet, took 30 to 37 s.
  - checked: 2026-11-26, sample, Stryker 10.1.1
- `npx stryker run --testRunner jest --testRunnerNodeArgs --experimental-vm-modules --mutate <file>`
  - does: mutation testing through Jest instead
  - result: exit 0, `core.ts`: 41 mutants, 38 killed, 3 survived, 11.5 s wall
  - checked: 2026-11-26, sample, Stryker 10.1.1, jest-runner 10.1.1

## Pitfalls

**A worktree's tests can load main's SUT.** Each bead's worktree has its
own `sut/`, and `harness/run` exports it as `$FRAMER_SUT`. A worktree has
no `node_modules` of its own, so a layer that borrows main's through
`NODE_PATH`, or a workspace symlink into main's `sut/`, loads main's code,
and a break in the worktree stays green. Import the SUT by a path under
`$FRAMER_SUT`, or run the SUT's own runner from `$FRAMER_SUT`, and take only
deps from main. `harness/run` does that part: a bare import that fails
falls back to main's `sut/node_modules`. A worktree test that imports the
SUT by its package name still fails with `ERR_MODULE_NOT_FOUND`. A hook that
fell back to main's `sut/package.json` instead, as one run's e2e runner did,
loaded main's code for that import. Checked 2026-12-10 on Node 22.23.2.

**A harness test's own package isn't found in a copy.** ESM ignores
`NODE_PATH`, so a bare import finds only a `node_modules` above the test
file. In smoke run cc-smoke-1 the e2e runner installed fast-check under
`harness/results/deps` and loaded its own resolve hook. The mutation copy
ran the tests with plain node, every preflight failed with
`ERR_MODULE_NOT_FOUND`, and the run had no after score. Pin the package in
`harness/package.json` as `harness/README.md` says. `harness/run` and the
mutation copy install it through `.claude/skills/framer-recon/js-deps.sh`
and load its hook, `js-deps.mjs`, so a layer's `run` calls plain `node`.
The hook needs `module.registerHooks`, from Node 22.15 and 23.5. Checked
2026-12-10 on Node 22.23.2, [claude] unverified on Node 24.

**On the host, host tools leak into devbox.** `devbox run` keeps the host PATH
and environment. With `nodejs@24` in devbox, `node`, `npm` and `npx` came from
devbox. Without it, `node` was the host's v24.21.0. `npx --no -- tree-sitter`
ran a tool from the host's global npm prefix, and `NPM_CONFIG_PREFIX` pointed
global installs at the host's home. `devbox run --pure` blocked all three, and
both suites passed under it. Checked 2026-11-26 on the host. The VM has no
Node outside devbox. There, with `nodejs@24` removed, `command -v node` found
nothing and exited 1. `check.sh` wants the host's exit 0, so that record comes
out unexpected in the VM. Checked 2026-11-26 in the VM.

**`npx` downloads a tool the project lacks and runs it.** Without a TTY, npm
assumes `--yes`. `npx mocha --version` installed mocha 12.0.3 into the npm
cache and printed `12.0.3`, with only a warning. Use `npx --no -- <tool>`.
Without the `--`, `npx --no mocha --version` ran `npm --version`. `--no` still
runs a copy an earlier `npx` call left in the cache. Checked 2026-11-26.

**Browsers from `npx playwright install` don't start on NixOS.** The install
prints `BEWARE: your OS is not officially supported by Playwright` and fetches
an Ubuntu 24.04 build. Launch then fails with `libglib-2.0.so.0: cannot open
shared object file`. The host and the VM both have nix-ld, and its default
library set lacks glib. The VM failed with the same missing library. Use
devbox's `playwright-test` package, the init hook in Environment, and
`@playwright/test` pinned to the same version. Checked 2026-11-26 on the host
and in the VM.

**Playwright needs an exact version match with the nix browsers.** With
`@playwright/test` 1.65.1 and the 1.63.0 browsers, launch failed with
`Executable doesn't exist at .../chromium_headless_shell-1255`. Running the
nix package's own `playwright test` failed in an ESM project with `Cannot find
package '@playwright/test'`, since ESM imports ignore `NODE_PATH`. Running it
beside a local copy gave `No tests found`. A SUT pinned to a version nixpkgs
lacks goes to `browser.md`. Checked 2026-11-26.

**ts-jest fails under TypeScript 7.** TypeScript 7.0 ships no compiler API.
`npm install -D typescript@7` only warned `ERESOLVE overriding peer
dependency`, then Jest failed with `does not expose the JavaScript compiler
API required by ts-jest`. ts-jest's fix keeps 7 as `tsc` and 6 for ts-jest:
`npm install -D typescript@npm:@typescript/typescript6
@typescript/native@npm:typescript@^7.0.2`. After it, Jest passed and `tsc6`
printed 6.0.3. An unpinned `npm install -D typescript ts-jest` picked 6.0.3 on
its own. Checked 2026-11-26.

**Jest's default mode fails on an ESM TypeScript project.** Without ts-jest's
ESM mode, Jest exited 1 with `Must use import to load ES Module`. Before the
sample set `isolatedModules`, it failed with `TS1295` instead. Use the config
under Tools, Jest. ts-jest also warns `TS151002` for a `nodenext` project
without `isolatedModules`. Checked 2026-11-26.

**Jest's coverage leaves out files outside `roots`.** With `roots` set to the
test directory alone, the coverage table listed 1 file. Adding `src` to
`roots` listed all 3, with the untested two at 0%. Checked 2026-11-26.

**Vitest's coverage table hides fully covered files.** `core.ts` was missing
from the text table at 100%, and present in `coverage-summary.json`. Read the
JSON when counting files. Checked 2026-11-26.

**In-process coverage and mutation testing miss subprocesses.** Vitest's
coverage gave `cli.ts` 36.36%, from the one component test that calls `main`.
c8 gave it 86.95% from the E2E tests. Stryker marked 22 of 102 mutants `no
coverage`, all in code reached through a subprocess or the HTTP server.
Checked 2026-11-26.

**Yarn doesn't install peer dependencies.** Under yarn 1, Vitest failed with
`Cannot find package 'vite'`. Under yarn 4 it failed with `vitest tried to
access vite (a peer dependency)`. Add `vite` beside Vitest. That edits the
SUT's `package.json`, so it's Frank's call. npm and pnpm installed it on their
own. Checked 2026-11-26.

**Some tools fail under Plug'n'Play.** Vitest ran under yarn 4's Plug'n'Play
once `vite` was added. Jest failed with `ts-jest tried to access jest-util (a
peer dependency)`. With `YARN_NODE_LINKER=node-modules` exported for every yarn
command, it passed. Set only for the install, the next `yarn jest` said `The
project ... doesn't seem to have been installed`. Checked 2026-11-26.

**pnpm 12 fails an install on unreviewed build scripts.** `pnpm install
--frozen-lockfile` exited 1 with `ERR_PNPM_IGNORED_BUILDS` for
`@parcel/watcher`, after filling `node_modules`. Pass
`--config.strict-dep-builds=false`. `pnpm approve-builds "!<package>"` denies
the build in `pnpm-workspace.yaml`, which is a SUT change. Yarn 4 skips build
scripts by default and only warns. Checked 2026-11-26.

**pnpm and yarn refuse packages published in the last day.** Both default to
a 1440-minute gate. On 2026-11-26, `pnpm add` exited 1 with
`ERR_PNPM_MINIMUM_RELEASE_AGE_VIOLATION` for `@vitest/mocker@5.1.2`, published
the day before. `yarn install` exited 1 with `All versions satisfying
"^26.6.11" are quarantined` for `@types/node`. Pass
`--config.minimum-release-age=0` to pnpm and `YARN_NPM_MINIMAL_AGE_GATE=0` to
yarn. Installs from a lock file (`--frozen-lockfile`, `--immutable`) passed
with the gate on. `check.sh` raises each gate to a year to show the failure.
Checked 2026-11-26.

**`yarn import` can't read a current npm lock.** It exited 1 with `Failed to
import from package-lock.json, source file(s) corrupted` on lockfile version
3. Run `yarn install` to resolve fresh. Checked 2026-11-26.

**`node --test <directory>` fails.** It exited 1 with `Cannot find module
'.../tests/node'`. Pass a quoted glob such as `"tests/node/*.test.ts"`.
Checked 2026-11-26.

**Tool output dirties the tree.** `coverage/`, `results.xml`, `reports/`
from Stryker, `test-results/` from Playwright and `.pnp.cjs` land in `sut/`.
Stryker's `.stryker-tmp/` exists during a run. `pnpm add` and `pnpm
approve-builds` wrote `pnpm-workspace.yaml`, and the first `pnpm add` filled
it with `minimumReleaseAgeExclude` entries. Add these to the working repo's
`.gitignore`, and check `git status` after any pnpm command. Checked
2026-11-26.

**`node_modules` is large.** The sample's was 240 MB for 565 packages. A
worktree per bead means an install per worktree. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store, the npm cache, the
pnpm store, both yarn caches and corepack's cache with the packages this
profile uses. Then it installs once from the npm cache with `--offline`.

- `profiles/samples/js/check.sh`
  - does: re-runs every record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, 4 min 46 s. An earlier run took 4 min 24 s.
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with Node and the Playwright browsers, run at the sample root
  - result: exit 0, `Finished installing packages.`, 82 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `npm ci --offline && npx vitest run`
  - does: installs from the npm cache alone, in a fresh copy
  - result: exit 0, `Tests 23 passed (23)`, 8.7 s wall
  - checked: 2026-11-26, sample copy, npm 11.6.2

## Sources

- Vitest CLI: https://vitest.dev/guide/cli (read 2026-11-26)
- Vitest coverage: https://vitest.dev/guide/coverage (read 2026-11-26)
- Vitest coverage config: https://vitest.dev/config/coverage (read 2026-11-26)
- Vitest reporters: https://vitest.dev/guide/reporters (read 2026-11-26)
- Vitest 5 migration: https://vitest.dev/guide/migration (read 2026-11-26)
- Jest ECMAScript modules: https://jestjs.io/docs/ecmascript-modules (read 2026-11-26)
- Jest configuration: https://jestjs.io/docs/configuration (read 2026-11-26)
- Jest getting started: https://jestjs.io/docs/getting-started (read 2026-11-26)
- Jest 30 release: https://jestjs.io/blog/2025/06/04/jest-30 (read 2026-11-26)
- ts-jest with TypeScript 7: https://raw.githubusercontent.com/kulshekhar/ts-jest/HEAD/website/docs/guides/typescript-7.md (read 2026-11-26)
- TypeScript 7.0 announcement: https://devblogs.microsoft.com/typescript/announcing-typescript-7-0/ (read 2026-11-26)
- Node test runner: https://nodejs.org/docs/latest-v24.x/api/test.html (read 2026-11-26)
- Node TypeScript support: https://nodejs.org/docs/latest-v24.x/api/typescript.html (read 2026-11-26)
- Node CLI, `NODE_V8_COVERAGE`: https://nodejs.org/docs/latest-v24.x/api/cli.html (read 2026-11-26)
- Node 25 corepack: https://nodejs.org/docs/latest-v25.x/api/corepack.html (read 2026-11-26)
- corepack README: https://github.com/nodejs/corepack (read 2026-11-26)
- c8: https://github.com/bcoe/c8 (read 2026-11-26)
- supertest: https://github.com/forwardemail/supertest (read 2026-11-26)
- fast-check test reports: https://fast-check.dev/docs/tutorials/quick-start/read-test-reports/ (read 2026-11-26)
- fast-check parameters: https://fast-check.dev/docs/api/interfaces/Parameters/ (read 2026-11-26)
- Stryker configuration: https://stryker-mutator.io/docs/stryker-js/configuration/ (read 2026-11-26)
- Stryker Vitest runner: https://stryker-mutator.io/docs/stryker-js/vitest-runner/ (read 2026-11-26)
- Stryker Jest runner: https://stryker-mutator.io/docs/stryker-js/jest-runner/ (read 2026-11-26)
- Stryker incremental mode: https://stryker-mutator.io/docs/stryker-js/incremental/ (read 2026-11-26)
- Playwright browsers: https://playwright.dev/docs/browsers (read 2026-11-26)
- Playwright system requirements: https://playwright.dev/docs/intro (read 2026-11-26)
- Playwright Docker: https://playwright.dev/docs/docker (read 2026-11-26)
- NixOS wiki, Playwright: https://wiki.nixos.org/wiki/Playwright (read 2026-11-26)
- npx: https://docs.npmjs.com/cli/v11/commands/npx (read 2026-11-26)
- npm exec, non-TTY behavior: https://docs.npmjs.com/cli/v11/commands/npm-exec (read 2026-11-26)
- pnpm 11 release: https://pnpm.io/blog/releases/11.0 (read 2026-11-26)
- pnpm build settings: https://pnpm.io/settings/build (read 2026-11-26)
- pnpm `minimumReleaseAge`: https://pnpm.io/settings/dependency-resolution (read 2026-11-26)
- pnpm approve-builds: https://pnpm.io/cli/approve-builds (read 2026-11-26)
- Yarn settings, `npmMinimalAgeGate` and `nodeLinker`: https://yarnpkg.com/configuration/yarnrc (read 2026-11-26)
- Yarn Plug'n'Play: https://yarnpkg.com/features/pnp (read 2026-11-26)
- devbox nodejs plugin: https://raw.githubusercontent.com/jetify-com/devbox/main/plugins/nodejs.json (read 2026-11-26)
- devbox corepack setup: https://raw.githubusercontent.com/jetify-com/devbox/main/plugins/nodejs/setup-corepack.mjs (read 2026-11-26)
- npm registry metadata for versions: https://registry.npmjs.org/<package> (read 2026-11-26)

---
profile: browser
kind: cross-language
origin: preset
checked: 2026-11-26
devbox: [playwright-test@1.63.0, nodejs@24, python@3.13, uv@latest, jdk-headless@21.0.12.1+1, maven@latest, dotnet-sdk_10@10.0.401]
---
# Browser E2E profile

Covers browser tests through Playwright's Python, Java and .NET bindings on
NixOS, with the browsers devbox's `playwright-test` package brings. The
Node binding, `@playwright/test`, lives in `js.md`, which found the recipe
this profile reuses. Cypress and Selenium have no preset. The language
toolchains come from their own profiles.

Every record below ran on 2026-11-26 in `profiles/samples/browser/` on a
NixOS host with devbox 0.17.2 and nix-ld. The sample's SUT is one static page
that splits a bill in JavaScript. Each binding has one test that serves the
page on a free port, loads it in Chromium, clicks Split and checks three
shares. `check.sh` beside the sample re-runs every record. It also ran in
the VM, which has devbox 0.22.0 and nix-ld, with 0 unexpected.

## Detection

| Signal | Means |
|---|---|
| `playwright.config.*`, `@playwright/test` in `package.json` | existing: Playwright (E2E). See `js.md`. |
| `playwright` or `pytest-playwright` in Python dependencies | existing: Playwright for Python (E2E) |
| `com.microsoft.playwright` in build files | existing: Playwright for Java (E2E) |
| `Microsoft.Playwright` in `*.csproj` | existing: Playwright for .NET (E2E) |
| the version on any of those | the `playwright-test@<version>` to add. The two versions must be equal. |
| `cypress.config.*`, `cypress` in `devDependencies` | existing: Cypress (E2E). No preset, so research it. |
| `selenium`, `selenium-java`, `Selenium.WebDriver`, `webdriverio` | existing: Selenium or WebDriver (E2E). No preset, so research it. |
| `index.html`, a `templates/` or `wwwroot/` folder, a frontend build in `package.json` | the SUT serves a web UI. The E2E rows here apply. |

## Environment

Browsers that `playwright install` downloads don't start on NixOS (see
`js.md`). Devbox's `playwright-test` package brings Nix-built browsers, and
every binding at the same version can use them. Each binding also ships a
Node binary to run its driver. Point it at devbox's Node so nothing depends
on the host's nix-ld.

| Package | Add when | Version checked |
|---|---|---|
| `playwright-test@<version>` | any binding, at the SUT's Playwright version | 1.63.0, the newest devbox listed. Bindings are at 1.65. |
| `nodejs@24` | Python, Java or .NET binding, to run the driver | 24.12.0 |
| the language toolchain | from the language profile | Python 3.13.15 with uv, JDK 21.0.12.1 with Maven 3.9.16, .NET SDK 10.0.401 |

Put both exports in the working repo's `devbox.json`.

```json
"init_hook": [
  "export PLAYWRIGHT_BROWSERS_PATH=$(grep -o '/nix/store/[^/]*-playwright-browsers' \"$(command -v playwright)\" | head -n 1)",
  "export PLAYWRIGHT_NODEJS_PATH=$(command -v node)"
]
```

### devbox

- `echo "$PLAYWRIGHT_BROWSERS_PATH" && ls "$PLAYWRIGHT_BROWSERS_PATH"`
  - does: shows the init hook found devbox's browsers
  - result: exit 0, `/nix/store/...-playwright-browsers`, then `chromium-1243 chromium_headless_shell-1243 ffmpeg-1011 firefox-1543 webkit-2359`
  - checked: 2026-11-26, sample, playwright-test 1.63.0
- `playwright --version`
  - does: shows the version every binding must match
  - result: exit 0, `Version 1.63.0`
  - checked: 2026-11-26, sample, playwright-test 1.63.0
- `echo "$PLAYWRIGHT_NODEJS_PATH" && node --version`
  - does: shows the driver will run on devbox's Node
  - result: exit 0, `<sample>/.devbox/nix/profile/default/bin/node`, `v24.12.0`
  - checked: 2026-11-26, sample, nodejs 24.12.0
- `devbox run --pure -- "cd sut/py && uv run pytest -q 2>&1 | tail -1 && cd ../java && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 mvn -B -q test && echo java ok && cd ../dotnet && dotnet test --no-build 2>&1 | grep Passed"`
  - does: runs all three bindings with no host PATH, run at the working repo root
  - result: exit 0, `1 passed`, `java ok`, `Passed!  - Failed:     0, Passed:     1`
  - checked: 2026-11-26, sample, devbox 0.17.2

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | Playwright for Python | Python SUT, or Python is the harness language | 1 test, 1.0 s in pytest. A 48 MB wheel. |
| E2E | Playwright for Java | JVM SUT or harness | 1 test, 2.0 s with Maven start warm, 5.5 s on the first run |
| E2E | Playwright for .NET | .NET SUT or harness | 1 test, 0.5 s in the test, 2.4 s warm with the build check, 8.8 s on the first build. 135 MB of driver in the build output. |
| E2E | `js.md` | Node SUT or harness | see that profile |
| API | None. | API tests come from `api.md` or the language profile. | none |
| Component | None. | Component tests come from the language profile. | none |
| Unit | None. | Unit tests come from the language profile. | none |
| Coverage | None. | Browser tests reach server code through HTTP. Wrap the server in the language profile's coverage tool. | none |
| Property | None. | No property tool for UI flows here. | none |
| Mutation | None. | Mutation tools belong to the language profile. | none |
| Chaos | `chaos.md` | the UI under a slow or failing backend | see that profile |

## Tools

### Playwright for Python

- jobs: E2E
- package: `playwright` and `pytest-playwright`, pinned to the devbox version
- version: playwright 1.63.0, pytest-playwright 0.10.0
- docs: https://playwright.dev/python/docs/test-runners

`pytest-playwright` gives `page`, `context` and `browser` fixtures and the
`--browser`, `--headed`, `--tracing` and `--video` flags. The sample's
fixture serves the page with Python's `http.server` on port 0.

- `uv sync -q && uv run python -c "import importlib.metadata as m; print(m.version(\"playwright\"))"`
  - does: installs the pinned binding
  - result: exit 0, `1.63.0`, 2.0 s
  - checked: 2026-11-26, sample, uv 0.12.22
- `uv run pytest -q`
  - does: runs the test in Chromium
  - result: exit 0, `1 passed, 1 warning in 1.01s`
  - checked: 2026-11-26, sample, playwright 1.63.0, pytest-playwright 0.10.0
- `uv run pytest -q --browser firefox`
  - does: the same in Firefox
  - result: exit 0, `1 passed, 1 warning in 4.08s`
  - checked: 2026-11-26, sample, playwright 1.63.0
- `env -u PLAYWRIGHT_NODEJS_PATH uv run pytest -q`
  - does: runs on the Node bundled in the wheel
  - result: exit 0, `1 passed`. It ran through the host's nix-ld (see Pitfalls).
  - checked: 2026-11-26, sample, playwright 1.63.0
- `PLAYWRIGHT_NODEJS_PATH=/nonexistent/node uv run pytest -q`
  - does: shows the binding honors the variable
  - result: exit 1, `FileNotFoundError`
  - checked: 2026-11-26, sample, playwright 1.63.0
- `uvx --with pytest-playwright==0.10.0 --with playwright==1.65.2 pytest -q -p no:cacheprovider`
  - does: shows a binding newer than the browsers
  - result: exit 1, `BrowserType.launch: Executable doesn't exist at /nix/store/...-playwright-browsers/chromium_headless_shell-1255/...`
  - checked: 2026-11-26, sample, playwright 1.65.2

### Playwright for Java

- jobs: E2E
- package: `com.microsoft.playwright:playwright`, pinned to the devbox version
- version: 1.63.0, with JUnit 6.1.3
- docs: https://playwright.dev/java/docs/browsers

`Playwright.create()` unpacks the driver and a Node binary into
`java.io.tmpdir/playwright-java-*` on every run, then runs the driver's
browser install unless `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD` is set. With
devbox's browsers that install hangs (see Pitfalls). The sample's test
serves the page with the JDK's `SimpleFileServer`.

- `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 mvn -B test`
  - does: runs the test in Chromium
  - result: exit 0, `Tests run: 1, Failures: 0, Errors: 0, Skipped: 0`, 2.0 s warm, 5.5 s on the first run
  - checked: 2026-11-26, sample, Playwright for Java 1.63.0, Maven 3.9.16
- `timeout 60 mvn -B -q test`
  - does: shows the run without the skip variable
  - result: exit 124. The driver's `cli.js install` sat idle until the timeout. An earlier run sat over 3 minutes before it was killed.
  - checked: 2026-11-26, sample, Playwright for Java 1.63.0

### Playwright for .NET

- jobs: E2E
- package: `Microsoft.Playwright`, pinned to the devbox version
- version: 1.63.0, with xUnit v3 4.0.3
- docs: https://playwright.dev/dotnet/docs/browsers

The build copies the driver and a Node binary into
`bin/<config>/<tfm>/.playwright/`. The docs' install step is a PowerShell
script, which devbox doesn't have and devbox's browsers don't need. Runs
don't install anything. The sample's test serves the page with
`HttpListener`.

- `dotnet test`
  - does: builds and runs the test in Chromium
  - result: exit 0, `Passed!  - Failed:     0, Passed:     1`, 513 ms in the test, 8.8 s with the first build, 2.4 s after
  - checked: 2026-11-26, sample, Microsoft.Playwright 1.63.0, SDK 10.0.401
- `env -u PLAYWRIGHT_NODEJS_PATH dotnet test --no-build`
  - does: runs on the Node in the build output
  - result: exit 0, `Passed:     1`, through the host's nix-ld
  - checked: 2026-11-26, sample, Microsoft.Playwright 1.63.0
- `pwsh bin/Debug/net10.0/playwright.ps1 install`
  - does: the docs' install step
  - result: exit 127, `pwsh: command not found`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `du -sh bin/Debug/net10.0/.playwright`
  - does: measures the driver in the build output
  - result: exit 0, `135M`
  - checked: 2026-11-26, sample, Microsoft.Playwright 1.63.0

## Pitfalls

**Java's Playwright hangs on its own browser install.** Without
`PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1`, `Playwright.create()` started `cli.js
install`, which sat idle with no network traffic until it was killed. I
suspect it waits on a lock it can't take in the read-only Nix store,
[claude] unverified. Set the variable for every Java run, in the command or
in `devbox.json`. Checked 2026-11-26.

**The Node each binding bundles needs nix-ld.** The wheel's
`playwright/driver/node` names `/lib64/ld-linux-x86-64.so.2` as its loader.
On NixOS that path exists only when nix-ld provides it. The host and the VM
both have nix-ld, and runs on the bundled Node passed in both. Before the VM
had nix-ld, the bundled Node exited 127 there. Where nix-ld is missing, set
`PLAYWRIGHT_NODEJS_PATH` to devbox's Node as in Environment. Python and .NET
passed that way. Checked 2026-11-26 on the host and in the VM.

**The binding and the browsers must be the same version.** Playwright
1.65.2 for Python looked for `chromium_headless_shell-1255` and failed,
since devbox's 1.63.0 browsers are revision 1243. Pin the binding to the
newest `playwright-test` devbox has. A SUT pinned to a version devbox lacks
needs a research pass. Checked 2026-11-26.

**Devbox's Playwright trails the bindings.** Devbox's newest was 1.63.0
while PyPI, Maven Central and NuGet had 1.65. Checked 2026-11-26.

**Without devbox's Node, the host's leaks in.** Before `nodejs@24` was
added, `node` on PATH was the host's. `devbox run --pure` drops the host
PATH, and all three bindings passed under it. Checked 2026-11-26.

**pytest-playwright 0.10.0 warns on pytest 9.** Every run printed a
deprecation warning about a class-scoped fixture. The test still passed.
Checked 2026-11-26.

**Browser test output lands in `sut/`.** `.pytest_cache/`, Maven's
`target/` and .NET's `bin/` and `obj/` appeared beside the tests. Playwright
writes `test-results/` when tracing or on failure. Add them to the working
repo's `.gitignore`. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store with the browsers and
toolchains. It fills the uv cache, `~/.m2` and `~/.nuget/packages` with the
Python, Java and .NET bindings.

- `profiles/samples/browser/check.sh`
  - does: re-runs every record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, 1 min 18 s, 60 s of it the Java hang
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 3.4 s
  - checked: 2026-11-26, sample, devbox 0.17.2

## Sources

- Playwright for Python, browsers: https://playwright.dev/python/docs/browsers (read 2026-11-26)
- Playwright for Python, pytest plugin: https://playwright.dev/python/docs/test-runners (read 2026-11-26)
- Playwright for Java, browsers: https://playwright.dev/java/docs/browsers (read 2026-11-26)
- Playwright for Java, installation: https://playwright.dev/java/docs/intro (read 2026-11-26)
- Playwright for Java, driver source: https://raw.githubusercontent.com/microsoft/playwright-java/v1.65.1/driver/src/main/java/com/microsoft/playwright/impl/driver/jar/DriverJar.java (read 2026-11-26)
- Playwright for .NET, browsers: https://playwright.dev/dotnet/docs/browsers (read 2026-11-26)
- Playwright for .NET, installation: https://playwright.dev/dotnet/docs/intro (read 2026-11-26)
- Playwright for Python, driver source: https://raw.githubusercontent.com/microsoft/playwright-python/main/playwright/_impl/_driver.py (read 2026-11-26)
- NixOS wiki, Playwright: https://wiki.nixos.org/wiki/Playwright (link checked 2026-11-26)

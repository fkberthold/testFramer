---
profile: scala
kind: language
origin: preset
checked: 2026-11-26
devbox: [jdk-headless@21.0.12.1+1, openjdk17_headless@17.0.21.1+2, sbt@1.12.13, mill@latest]
---
# Scala profile

Covers Scala test tools and the sbt and Mill build tools under devbox.
Java-only tools such as Testcontainers, JaCoCo, PIT and Mockito live in
`java.md`. Browser E2E, schema-driven API tests, databases and network
chaos live in the cross-language profiles.

Every record below ran on 2026-11-26 in `profiles/samples/scala/` on a
NixOS host with devbox 0.17.2. The sample is Scala 3.9.0 with both a
`build.sbt` (sbt 1.12.15) and a `build.mill` (Mill 1.1.8). `check.sh` beside
the sample re-runs all of the records. Times come from its first run. A
second run at load average 21 on 16 cores took two to three times as long,
except the first-run record, which comes from that second run. `check.sh`
also ran in the VM, which has devbox 0.22.0 and nix-ld, with 0 unexpected in
272 s.

Records dated 2026-12-08 ran in the VM. Those marked `sample` came from
`check.sh`, which now also runs a copy on JDK 17. Those marked `SUT` ran on
a Play 2.9 API at Scala 2.13.18 and sbt 1.13.1, with 213 main files, on JDK
17 against the PostGIS image its CI names. `check.sh` can't re-run those.

## Detection

| Signal | Means |
|---|---|
| `build.sbt`, `project/build.properties` | sbt project. See Environment, sbt. |
| `sbt.version` in `project/build.properties` | the sbt version the launcher downloads, whatever devbox's sbt is |
| `build.mill`, `build.mill.yaml`, `build.sc` | Mill project. See Environment, Mill. `build.sc` means Mill 0.12 or older. |
| `//\| mill-version:` in `build.mill`, `.mill-version`, `.config/mill-version` | the Mill version the launcher downloads |
| `//\| mill-jvm-version:` in `build.mill` | the JVM Mill runs on. Absent means Mill downloads a Zulu JDK (see Pitfalls). |
| `./mill` script | Mill's bootstrap script. Run `./mill`. |
| `scalaVersion` in `build.sbt` or `build.mill` | Scala version. The build tool fetches it, so devbox doesn't add it. |
| `.jvmopts`, `.sbtopts` | JVM settings sbt reads at start |
| `"org.scalatest"` in build files | existing: ScalaTest (Unit, Component) |
| `"org.scalameta" %% "munit"`, `munit` in `build.mill` | existing: MUnit (Unit, Component, E2E) |
| `"org.specs2"`, `utest`, `zio-test`, `weaver` in build files | existing: another test framework (Unit, Component). No preset, so research it. |
| `scalacheck`, `munit-scalacheck`, `scalatestplus` in build files | existing: ScalaCheck (Property) |
| `sbt-scoverage` in `project/plugins.sbt`, `ScoverageModule` in `build.mill` | existing: scoverage (Coverage) |
| `sbt-stryker4s` in `project/plugins.sbt`, `mill-stryker4s`, `stryker4s.conf` | existing: Stryker4s (Mutation) |
| `sbt-jacoco` in `project/plugins.sbt` | existing: JaCoCo through sbt-jacoco (Coverage). See Pitfalls. |
| `Test / fork` in `build.sbt` | tests run in their own JVM. See Pitfalls. |
| `sbt` or `mill` in `.github/workflows/*.yml` | commands: the CI job runs the SUT's tests |
| `java-version:` under `actions/setup-java` in `.github/workflows/*.yml` | the JDK major to add. See Environment, JDK. |
| `services:` with an `image:` in the test job of `.github/workflows/*.yml` | a service the tests expect running, such as a database. See Environment, Services from CI. |
| `sbt-plugin` from `com.typesafe.play` or `org.playframework` in `project/plugins.sbt` | Play app. scoverage needs its generated routes left out (see Pitfalls). |

## Environment

Add a JDK that the SUT's Scala and build tool accept. Scala itself and the
sbt version come from the build, so devbox needs no Scala package. sbt
keeps its downloads in `~/.sbt` and `~/.cache/coursier`. Mill uses
`~/.cache/coursier` and `~/.cache/mill`.

| Package | Add when | Version checked |
|---|---|---|
| `jdk-headless@<full version>` | always, unless the SUT builds on 17 | 21.0.12.1 from `jdk-headless@21.0.12.1+1`. See java.md for picking a version. |
| `openjdk17_headless@<full version>` | the SUT's CI or version file names JDK 17. Replace `jdk-headless` with it. | 17.0.21.1 from `openjdk17_headless@17.0.21.1+2` |
| `sbt@<version>` | sbt project | launcher 1.12.13. `sbt@2.0.10` ran the same 1.x build. |
| `mill@latest` | Mill project with no `./mill` script | 1.1.8 |

### sbt

sbt has no add command. Add a test library to `build.sbt` as
`libraryDependencies += "<org>" %% "<name>" % "<version>" % Test` and a
build plugin to `project/plugins.sbt` with `addSbtPlugin(...)`. Each `sbt
--batch` call starts a JVM and loads the build, about 3 s warm. Chain tasks
in one call, as in `sbt --batch clean coverage test coverageReport`.

- `sbt --script-version`
  - does: shows the launcher's version, which isn't the build's
  - result: exit 0, `1.12.13`
  - checked: 2026-11-26, sample, sbt launcher 1.12.13
- `h=$(mktemp -d); rc=0; HOME=$h XDG_CACHE_HOME=$h/.cache sbt -Duser.home=$h --batch test >"$h.log" 2>&1 || rc=$?; echo "$(grep "Passed: Total" "$h.log"), cache $(du -sh "$h" | cut -f1)"; rm -rf "$h" "$h.log"; exit $rc`
  - does: measures sbt's first run with empty caches. `HOME` alone didn't move them.
  - result: exit 0, `Passed: Total 21, Failed 0, Errors 0, Passed 21, cache 318M`, 35.8 s
  - checked: 2026-11-26, sample, sbt 1.12.15
- `sbt --batch test`
  - does: compiles and runs every test, all frameworks
  - result: exit 0, `Passed: Total 21, Failed 0, Errors 0, Passed 21`, 8.2 s with `clean`, 4.4 s warm
  - checked: 2026-11-26, sample, sbt 1.12.15
- `sbt --client "<task>"`
  - does: runs a task through a server that stays up between calls
  - result: exit 0, `Passed: Total 14` for `testOnly tally.unit.*`. 6.3 s on the first call, 0.64 s on the next.
  - checked: 2026-11-26, sample, sbt 1.12.15
- `sbt --client shutdown`
  - does: stops the server, which held about 1 GB
  - result: exit 0, `[info] disconnected`
  - checked: 2026-11-26, sample, sbt 1.12.15
- `devbox rm sbt && devbox add sbt@2.0.10`
  - does: swaps devbox's sbt launcher for the 2.x one, run at the working repo root
  - result: exit 0. Then `sbt --batch "testOnly tally.unit.*"` passed 14 on the 1.12.15 build.
  - checked: 2026-11-26, sample copy, devbox 0.17.2, sbt launcher 2.0.10

### JDK

devbox's sbt runs on its own JDK 21, whatever JDK devbox has (see
Pitfalls). On any other JDK, every sbt command takes `--java-home
"$JAVA_HOME"` before its other options. That covers the SUT's CI commands
too. Swap the JDK rather than add one, since the first JDK listed in
`devbox.json` sets `JAVA_HOME`.

- `devbox rm jdk-headless && devbox add openjdk17_headless@17.0.21.1+2`
  - does: swaps the JDK for 17, run at the working repo root
  - result: exit 0. Then `java -version` printed `openjdk version "17.0.21.1"`.
  - checked: 2026-12-08, sample copy, devbox 0.22.0
- `sbt --java-home "$JAVA_HOME" --batch "eval sys.props(\"java.version\")"`
  - does: shows the JDK sbt's build runs on
  - result: exit 0, `ans: String = 17.0.21.1`. Without `--java-home` it printed `21.0.12`.
  - checked: 2026-12-08, SUT, JDK 17.0.21.1, sbt 1.13.1
- `sbt --java-home "$JAVA_HOME" --batch clean coverage test coverageReport`
  - does: the sample's coverage run on JDK 17
  - result: exit 0, `Statement coverage.: 95.37%`
  - checked: 2026-12-08, sample copy, JDK 17.0.21.1, sbt-scoverage 2.4.4

### Services from CI

A test job's `services:` block names the image, port and env its tests
expect. Start the same image with `docker run`, bound to localhost on a
free port, and pass the port through the SUT's own setting. Put that
setting and the rest of the test step's `env:` in `.framer/test.env`, as
the stand-up lane does. Make a secret CI generates the same way. Docker
commands run at the working repo root, outside devbox.

- `docker run -d --rm --name <name> --label framer.root="$ROOT" -p 127.0.0.1:<port>:5432 -e POSTGRES_DB=<db> -e POSTGRES_USER=<user> -e POSTGRES_PASSWORD=<password> <image>`
  - does: starts the CI service's database with the job's env
  - result: exit 0, a container id, for `postgis/postgis:17-3.5` on port 55432
  - checked: 2026-12-08, SUT, Docker 29.9.3
- `until docker exec <name> pg_isready -q -h 127.0.0.1 -U <user> -d <db>; do sleep 1; done`
  - does: waits until it takes TCP connections, with the client inside the image
  - result: exit 0 after 7 s, then `127.0.0.1:5432 - accepting connections`
  - checked: 2026-12-08, SUT, postgis/postgis:17-3.5
- `head -c 32 /dev/urandom | base64`
  - does: makes a secret where CI runs `openssl rand -base64 32`
  - result: exit 0, 44 characters. Play needs 256 bits for its session key.
  - checked: 2026-12-08, SUT, Play 2.9
- `<test step env> sbt --java-home "$JAVA_HOME" --batch clean test`
  - does: runs the suite against the service, with the env CI sets
  - result: exit 0, `Tests: succeeded 794, failed 0, canceled 8, ignored 3`, 186 s with the compile. The 8 canceled tests call `cancel()` themselves.
  - checked: 2026-12-08, SUT, JDK 17.0.21.1, sbt 1.13.1, ScalaTest
- `docker rm -f <name>`
  - does: stops and removes the database
  - result: exit 0, `<name>`
  - checked: 2026-12-08, SUT, Docker 29.9.3

The label ties each service to its run. `framer.sh record wrap` removes
every container labelled for this run, so none outlives it, and
`framer.sh services` lists them (testFramer-own.238).

### Mill

Mill has no add command. Add a test library to the test module's
`mvnDeps` as `mvn"<org>::<name>:<version>"`, and a build plugin to the
`//| mvnDeps:` header of `build.mill`. Mill keeps a daemon between calls, so
the second call is fast.

- `mill --version`
  - does: shows the Mill version and the JVM it runs on
  - result: exit 0, `java.home: ~/.cache/coursier/arc/.../zulu21.48.15-ca-jdk21.0.10-linux_x64`, a JDK Mill downloaded
  - checked: 2026-11-26, sample, Mill 1.1.8
- `./mill --version`
  - does: runs the SUT's bootstrap script, which reads the build's `mill-version`
  - result: exit 0, `Mill Build Tool version 1.1.8`. It fetched a native `1.1.8-native-linux-amd64` binary into `~/.cache/mill/download`.
  - checked: 2026-11-26, sample, Mill 1.1.8
- `mill test`
  - does: compiles and runs the test module in a forked JVM
  - result: exit 0, `185/185, SUCCESS] mill test 6s` with `clean`
  - checked: 2026-11-26, sample, Mill 1.1.8
- `grep -c "<testcase" out/test/testForked.dest/test-report.xml`
  - does: counts the tests the last `mill test` ran. Mill prints no total.
  - result: exit 0, `19`, against sbt's 21 (see Pitfalls)
  - checked: 2026-11-26, sample, Mill 1.1.8
- `mill shutdown`
  - does: stops the Mill daemon, which held about 1.5 GB
  - result: exit 0, `0/1] mill shutdown`
  - checked: 2026-11-26, sample, Mill 1.1.8

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | MUnit | CLI SUT. Start it as its own JVM with `scala.sys.process` and check stdout and exit code. | 2 tests, 0.4 s. Needs `Test / fork := true` on sbt. |
| E2E | `browser.md` | the SUT has a web UI | see that profile |
| E2E | sttp client | service with no UI. Drive the stood-up stack over HTTP. | as the API row |
| API | sttp client | HTTP service, started in a fixture or already stood up | 2 tests, 0.2 s. One test dependency. |
| API | `api.md` | the SUT publishes an OpenAPI or GraphQL schema | see that profile |
| Component | MUnit | a module whose collaborators are passed in as functions or traits | 3 tests, 0.13 s |
| Component | `java.md` | Testcontainers or Mockito from Scala. [claude] unverified from Scala. | see that profile |
| Unit | MUnit | any Scala SUT | 10 tests, 0.13 s |
| Unit | ScalaTest | any Scala SUT. sbt runs it beside MUnit. | 2 tests in the same run |
| Coverage | scoverage | Scala 2.12, 2.13 or 3.2 and later | 9.5 s for `clean coverage test coverageReport` on sbt, and 109 s on a 213-file Play SUT. Writes `target/scala-<version>/scoverage-report/`. |
| Property | ScalaCheck | pure functions with invariants | 2 properties, 0.12 s |
| Property | `api.md` | property tests driven by an HTTP schema | see that profile |
| Mutation | Stryker4s | sbt or Mill builds, over unit and component tests | 41 mutants in 10 s on sbt. 14 mutants in 183 s on one file of a 213-file Play SUT. Writes `target/stryker4s-report/<time>/`. |
| Chaos | MUnit | a collaborator's failure, injected by passing one that throws | 1 test in the component suite |
| Chaos | `chaos.md` | network or process faults between services | see that profile |

## Tools

### MUnit

- jobs: Unit, Component, E2E, Chaos
- package: `org.scalameta %% munit`
- version: 1.3.6
- docs: https://scalameta.org/munit/docs/getting-started.html

On Mill, mix `TestModule.Munit` into the test module. MUnit filters by
glob after `--`.

- `sbt --batch "testOnly <package>.*"`
  - does: runs one layer by package, all frameworks
  - result: exit 0. unit `Passed: Total 14`, component `Passed: Total 3`, api `Passed: Total 2`, e2e `Passed: Total 2`
  - checked: 2026-11-26, sample, MUnit 1.3.6, sbt 1.12.15
- `sbt --batch "testOnly <suite> -- *<words>*"`
  - does: runs the tests in one suite whose names match a glob
  - result: exit 0, `Passed: Total 1` for `tally.unit.CoreSuite -- *formats*`. `--tests=formats` matched none and ignored 11.
  - checked: 2026-11-26, sample, MUnit 1.3.6
- `mill test.testOnly "<package>.*"`
  - does: runs one layer by package on Mill
  - result: exit 0, `185/185, SUCCESS] mill test.testOnly tally.unit.*`, 0.7 s warm
  - checked: 2026-11-26, sample, MUnit 1.3.6, Mill 1.1.8

### ScalaTest

- jobs: Unit, Component
- package: `org.scalatest %% scalatest`
- version: 3.2.20
- docs: https://www.scalatest.org/install

sbt finds ScalaTest suites with no setting. On Mill, a test module runs one
framework, so ScalaTest suites need their own module with
`TestModule.ScalaTest`.

- `sbt --batch "testOnly tally.unit.*"`
  - does: runs ScalaTest's `CoreSpec` beside the MUnit suites
  - result: exit 0, `Passed: Total 14`, which is 12 MUnit tests and ScalaTest's 2
  - checked: 2026-11-26, sample, ScalaTest 3.2.20

### ScalaCheck

- jobs: Property
- package: `org.scalacheck %% scalacheck`, or `org.scalameta %% munit-scalacheck`, or `org.scalatestplus %% scalacheck-1-20`
- version: 1.20.0 through munit-scalacheck 1.3.1
- docs: https://scalacheck.org/

The sample's properties extend `munit.ScalaCheckSuite`. MUnit prints the
seed of a failing property, and `scalaCheckInitialSeed` replays it.

- `sbt --batch "testOnly tally.unit.*"`
  - does: runs the properties with the unit layer
  - result: exit 0, `Passed: Total 14`, 2 of them properties
  - checked: 2026-11-26, sample, ScalaCheck 1.20.0, munit-scalacheck 1.3.1

### sttp client

- jobs: API, E2E
- package: `com.softwaremill.sttp.client4 %% core`
- version: 4.1.3
- docs: https://sttp.softwaremill.com/en/latest/

`DefaultSyncBackend()` sends blocking requests through the JDK's HTTP
client. The sample's fixture starts the server on port 0. The docs page
shows 4.0.27, and 4.1.3 is the newest on Maven Central. 4.1.3 was built
with Scala 3.9 (see Pitfalls).

- `sbt --batch "testOnly tally.api.*"`
  - does: runs the HTTP tests
  - result: exit 0, `Passed: Total 2`, 3.9 s with sbt start
  - checked: 2026-11-26, sample, sttp client 4.1.3

### scoverage

- jobs: Coverage
- package: sbt plugin `org.scoverage % sbt-scoverage`, or Mill's `mill-contrib-scoverage`
- version: sbt-scoverage 2.4.4, scalac-scoverage-plugin 2.5.2
- docs: https://github.com/scoverage/sbt-scoverage

scoverage instruments the build output, so run `clean` after a coverage
run before anything else uses the classes. It counted the CLI's lines when
E2E tests ran it as a child JVM, which JaCoCo doesn't do by default.

- `sbt --batch clean coverage test coverageReport`
  - does: runs the suite with coverage and writes HTML, XML and Cobertura reports
  - result: exit 0, `Statement coverage.: 95.37%`, `Branch coverage....: 88.89%`, 9.5 s
  - checked: 2026-11-26, sample, sbt-scoverage 2.4.4
- `sbt --batch clean coverage "testOnly tally.e2e.*" coverageReport`
  - does: coverage from the E2E layer alone
  - result: exit 0, `Statement coverage.: 40.74%`, and the CLI at `statement-rate="86.96"` in `scoverage.xml`
  - checked: 2026-11-26, sample, sbt-scoverage 2.4.4
- `mill scoverage.xmlReport && mill scoverage.consoleReport`
  - does: reports on the data the last `mill test` collected, once the module mixes in `ScoverageModule`
  - result: exit 0, `Statement coverage.: 94.44%`
  - checked: 2026-11-26, sample, Mill 1.1.8, scalac-scoverage-plugin 2.5.2

A SUT without scoverage gets it from a new file, so no tracked file
changes. `project/framer-plugins.sbt` holds the plugin line, the same one
prewarm's SUT stage adds (`vm/sut-extras/sbt/`). Settings for the build
itself go in a new `*.sbt` file at the SUT root. Both files are untracked
and show in `git status`.

- `echo "addSbtPlugin(\"org.scoverage\" % \"sbt-scoverage\" % \"2.4.4\")" > project/framer-plugins.sbt`
  - does: adds scoverage to an sbt SUT without editing `project/plugins.sbt`
  - result: exit 0. The next sbt call printed `loading settings for project sut-build from framer-plugins.sbt, plugins.sbt`.
  - checked: 2026-12-08, SUT, sbt 1.13.1
- `echo "coverageExcludedFiles := \".*/routes/main/.*\"" > framer-coverage.sbt`
  - does: leaves Play's generated routes out of coverage (see Pitfalls)
  - result: exit 0
  - checked: 2026-12-08, SUT, sbt-scoverage 2.4.4
- `<test step env> sbt --java-home "$JAVA_HOME" --batch clean coverage test coverageReport`
  - does: the SUT's suite under scoverage, on JDK 17, against its CI database
  - result: exit 0, `Statement coverage.: 47.07%`, `Branch coverage....: 34.80%`, 109 s. `cov2tsv.sh` on its `scoverage.xml` gave 196 rows and 1,145 of 3,290 branches, as sbt printed.
  - checked: 2026-12-08, SUT, JDK 17.0.21.1, sbt-scoverage 2.4.4

A per-test `.framer/cover-run` on sbt removes old measurement files and
JUnit reports first, then copies the suite's JUnit to `$HARNESS_JUNIT`.
scoverage reads every measurement file left in `scoverage-data`, so a
run with no test can still report lines. A test sbt can't run, such as a
hurl file, then gets no JUnit, no report and an error row, never a
footprint. Any copy of the SUT works, since `trace.sh covers` maps a
copy's paths back to `sut/` (testFramer-own.228).

- `<cover-run env>; cd "$W" && cls=$(basename "${TEST_FILE%.scala}") && rm -f target/scala-*/scoverage-data/scoverage.measurements.* target/test-reports/TEST-*.xml && sbt ${JAVA_HOME:+--java-home "$JAVA_HOME"} --batch coverage "testOnly *.$cls" coverageReport && cp target/test-reports/TEST-*."$cls".xml "$HARNESS_JUNIT" && python3 "$ROOT/.claude/skills/framer-recon/covxml.py" "$(ls target/scala-*/scoverage-report/scoverage.xml | head -1)" "$ROOT" > "$OUT"`
  - does: one suite under scoverage, as lcov at `$OUT`, with its JUnit
  - result: 2 suites gave 1,455 and 2,613 lines on `sut/` paths. The hurl test gave `Statement coverage.: 0.00%` and an error row. Without the `rm`, that same 0-test run had read 930 lines. About 30 s a suite warm, and 304 to 374 s when main code changed and sbt recompiled it instrumented.
  - checked: 2026-12-08, SUT, sbt-scoverage 2.4.4, replay of a run checkpoint

Explore's connector for scoverage's Cobertura report is `../.claude/skills/framer-run/tree/cobertura.py`.
The gain lane's `cov2tsv.sh` reads `cobertura.xml` and `scoverage.xml`.

- `python3 ../.claude/skills/framer-run/tree/cobertura.py target/scala-<version>/coverage-report/cobertura.xml --base . --out cobertura.tree.json && python3 ../.claude/skills/framer-run/tree/check.py cobertura.tree.json`
  - does: turns scoverage's Cobertura report into an Explore coverage tree and validates it
  - result: exit 0, `ok, coverage (cobertura): 29 groups, 196 files`, with paths such as `app/controllers/Application.scala`. Run from the rig's copy of the script.
  - checked: 2026-12-08, SUT, sbt-scoverage 2.4.4

### Stryker4s

- jobs: Mutation
- package: sbt plugin `io.stryker-mutator % sbt-stryker4s`, or `io.stryker-mutator::mill-stryker4s`
- version: 1.1.1
- docs: https://stryker-mutator.io/docs/stryker4s/getting-started/

Config lives in `stryker4s.conf` at the SUT root. The sample's selects the
unit and component tests. `reporters` has to name `json`, or Stryker4s
writes `index.html` alone and no `report.json`, which the mutation lane
reads. A SUT without Stryker4s gets the plugin line in
`project/framer-plugins.sbt`, as scoverage does, and an untracked
`stryker4s.conf` in this shape. The mutation lane's `stryker.py` sets
`mutate`, `reporters` and `thresholds.break` itself on each call. Its
default command passes `--java-home "$JAVA_HOME"`, and it sources
`sut-env.sh` for `.framer/test.env` when `ROOT` is exported and no caller
did.

```hocon
stryker4s {
  mutate: ["src/main/scala/**/*.scala"]
  test-filter: ["tally.unit.*", "tally.component.*"]
  reporters: ["console", "html", "json"]
}
```

- `sbt --batch clean stryker`
  - does: mutates the sources and runs the filtered tests against each mutant
  - result: exit 0, `Total mutants: 41, detected: 18, undetected: 17` and `Mutation score: 51.43% (of total)`, 10 s. It prints the score as `[error]` below 60% but exits 0.
  - checked: 2026-11-26, sample, Stryker4s 1.1.1
- `ls target/stryker4s-report/*/report.json | wc -l`
  - does: confirms the run wrote the JSON report
  - result: exit 0, `1`. Without `reporters` the prep found no `report.json`.
  - checked: 2026-12-08, sample, Stryker4s 1.1.1
- `echo "addSbtPlugin(\"io.stryker-mutator\" % \"sbt-stryker4s\" % \"1.1.1\")" >> project/framer-plugins.sbt`
  - does: adds Stryker4s to an sbt SUT beside scoverage's line
  - result: exit 0, then `sbt stryker` ran on the SUT
  - checked: 2026-12-08, SUT, Stryker4s 1.1.1
- `<test step env> sbt --java-home "$JAVA_HOME" --batch clean stryker`
  - does: Stryker4s on one 38-line file of a 213-file SUT, filtered to its one spec
  - result: exit 0, `Total mutants: 14, detected: 14, undetected: 0`, 183 s. It copies the whole SUT under `target/` and compiles it there first. `report.json` keys files as `app/...` from the SUT root and tests as `org/...` from the test source root.
  - checked: 2026-12-08, SUT, JDK 17.0.21.1, Stryker4s 1.1.1
- `mill stryker`
  - does: the same on Mill, with `Stryker4sModule` mixed into the module
  - result: exit 0, `Total mutants: 41, detected: 22, undetected: 13` and `Mutation score: 62.86% (of total)`
  - checked: 2026-11-26, sample, Stryker4s 1.1.1, Mill 1.1.8
- `python3 "$S/stryker.py" run <id> ...`, from the mutation copy
  - does: runs the files holding those ids through Stryker4s, one call a file, for `mutbatch.sh` and `mutinc.sh`
  - result: exit 0, `24 mutants in 21 s, 11 killed, 13 survived`, the same as Stryker4s's own 45.83%
  - checked: 2026-12-08, scala-prep sample in the VM, Stryker4s 1.1.1, sbt 1.12.15
- `ROOT=<working repo> python3 "$S/stryker.py" run <id> ...`, from the mutation copy, with the database up
  - does: the same on one 38-line file, filtered to its spec and the database suite, with `test.env` loaded by the script
  - result: exit 0, `14 mutants in 287 s, 11 killed, 3 timeout`. Without the test env, `Initial test run failed` and nothing recorded.
  - checked: 2026-12-08, SUT, JDK 17.0.21.1, Stryker4s 1.1.1, sbt 1.13.1

framer-recon-mutation's Stryker4s section gives the lane's other commands.

## Pitfalls

**sbt's first run downloads about 320 MB.** With empty caches, `sbt
--batch test` took 36 s and filled 318 MB, against 8 s for a warm `clean test`.
Pre-warm it, and the cost drops to about 3 s per `sbt --batch` call. Checked 2026-11-26.

**Moving `HOME` doesn't move sbt's caches.** The JVM takes `user.home` from
the system user, so `HOME=<dir> sbt` reused the full caches and finished in
4.4 s. Pass `-Duser.home=<dir>` as well. Checked 2026-11-26.

**A library built with a newer Scala 3 breaks an older compiler.** At Scala
3.3.9, `sbt test` exited 1 with `TASTy signature has wrong version` and `The
TASTy file was produced by Scala 3.9.0`. sttp client 4.1.3 was built with
3.9.0, and the build pulled in the 3.9 standard library. Pick library versions built for the
SUT's Scala, or raise the SUT's Scala, which is Frank's call. Checked
2026-11-26.

**E2E tests that start a JVM need `Test / fork := true` on sbt.** Without
it, tests run inside sbt's JVM, and `java.class.path` holds sbt's launcher
instead of the test classpath. Both CLI tests failed with `Failed: Total
2`. Mill forks test JVMs by default. Checked 2026-11-26.

**Mill runs on a JDK it downloads, not devbox's.** Mill 1.1.8 fetched Zulu
21.0.10 into `~/.cache/coursier/arc` and ignored `JAVA_HOME`. A downloaded
JDK needs nix-ld. It ran on the host and in the VM, which both have it.
Before the VM had nix-ld, Mill's daemon died at startup there on a
downloaded Zulu 25. `//| mill-jvm-version: system` in `build.mill` made it
use the Nix JDK that devbox's mill package bundles. That line edits the SUT,
so it's Frank's call. Checked 2026-11-26 on the host and in the VM.

**`./mill` downloads a native binary.** The bootstrap script fetched
`1.1.8-native-linux-amd64` into `~/.cache/mill/download`. It needs nix-ld,
and it ran on the host and in the VM. Before the VM had nix-ld, it exited
127 there. Devbox's `mill` package is the fallback. Checked 2026-11-26 on
the host and in the VM.

**Build servers hold memory after the run.** Mill's daemon held about 1.5
GB and sbt's server about 1 GB. Run `mill shutdown` and `sbt --client
shutdown` when done, or `mill --no-daemon`. Checked 2026-11-26.

**A Mill test module runs one framework.** `TestModule.Munit` ran 19
tests and skipped ScalaTest's 2, which sbt ran. Count tests from
`test-report.xml` before trusting a green Mill run. Checked 2026-11-26.

**Mill's `scoverageVersion` is the compiler plugin's version.** Setting it
to sbt-scoverage's 2.4.4 failed with `not found:
.../scalac-scoverage-domain_3/2.4.4/...`. The scalac plugin is at 2.5.2.
Checked 2026-11-26.

**Stryker4s scored the same code differently on sbt and Mill.** sbt
detected 18 of 41 mutants and Mill 22 of 41, from the same
`stryker4s.conf`. I suspect the Mill plugin ignores `test-filter` and runs
the E2E tests too, [claude] unverified. Compare scores only within one
build tool. Checked 2026-11-26.

**Tool output dirties the tree.** `target/`, `project/target/`,
`project/project/`, `.bsp/` and Mill's `out/` land in `sut/`. Check the
SUT's `.gitignore`. Checked 2026-11-26.

**devbox's sbt runs on JDK 21 whatever JDK devbox has.** With
`openjdk17_headless` in devbox, `JAVA_HOME` and `java` were 17, but sbt's
`eval sys.props("java.version")` printed `21.0.12`. The Nix sbt package
ships a `conf/sbtopts` that sets `-java-home` to its own JDK 21, and sbt
ignores `JAVA_HOME`. `--java-home "$JAVA_HOME"` on the command line wins
and gave `17.0.21.1`. Pointing `SBT_ETC_FILE` at an empty file also gave
17, since that file replaces the package's `sbtopts` and sbt falls back
to `java` on PATH. Checked 2026-12-08.

**Two JDKs in one devbox project leave the first one in charge.** With
`jdk-headless@21.0.12.1+1` listed before `openjdk17_headless`, `JAVA_HOME`
and `java` were 21. Swap the JDK with `devbox rm` and `devbox add`.
Checked 2026-12-08.

**scoverage on a Play app fails to compile with `Method too large`.** sbt
stopped at `Error while emitting generated/Routes$$anonfun$routes$1` after
58 s. scoverage instruments Play's generated routes, and the routing method
outgrows the JVM's 64 KB limit. `coverageExcludedFiles := ".*/routes/main/.*"`
in an untracked root `.sbt` file fixed it, and the routes aren't the SUT's
own code. Checked 2026-12-08.

**A Play SUT's suite aborts on a short application secret.** Without the
`APPLICATION_SECRET` its CI sets, one suite aborted with `The application
secret is too short`, and sbt exited 1 with 229 tests passed. Take every
variable in the CI test step's `env:`, and make a generated secret the
same way. Checked 2026-12-08.

**Tests that need the CI's database abort when it's down.** With nothing
on the port, the SUT's database suite aborted after 30 s with
`HikariPool-default - Connection is not available`. 367 tests passed
against 794 with PostGIS up. Start the service before the tests lane runs.
Checked 2026-12-08.

**`pg_isready` on the socket passes before the database is ready.** The
postgres images run a socket-only server during init, then restart it. On
`postgis/postgis:17-3.5` the socket check passed at 0.9 s and TCP at 2.3 s,
with PostGIS loaded in between. Check with `-h 127.0.0.1`. Checked
2026-12-08.

**sbt-jacoco writes HTML alone and counts Scala's bytecode.** On the SUT,
`sbt jacoco` passed the same 794 tests in 118 s and wrote only
`target/scala-2.13/jacoco/report/html`. The rig's `jacoco.py` reads JaCoCo
XML, and `cov2tsv.sh` doesn't read JaCoCo at all. JaCoCo printed 38.1% of
lines and 9.85% of 38,219 branches. scoverage gave 47.07% of statements
and 34.80% of 3,290 branches on the same suite. I suspect JaCoCo counts
branches the Scala compiler adds. Weigh that before taking it as the SUT's
own coverage. The plugin also instruments 733 classes on every test task,
`sbt stryker` included. Checked 2026-12-08.

**Stryker4s's initial test run fails when a test holds a fixed port.**
Stryker4s runs the initial test run twice in one test-runner JVM. On the
SUT, the first pass ran 430 tests green. The second aborted with
`BindException: [/127.0.0.1:25520] Address already in use`, since the
tests never stop their Play app's Akka remoting. The console shows only
`Initial test run failed`. `stryker4s.debug.log-test-runner-stdout = true`
in `stryker4s.conf`, with `sbt "set stryker / logLevel := Level.Debug"
stryker`, shows the runner's output. The SUT's own setting moved the port:
`export MR_AKKA_PORT=0` in `.framer/test.env`. Checked 2026-12-08.

**Stryker4s names a ScalaTest killer by its outer suite and counts
canceled tests as kills.** A test nested in a `Suites` wrapper is keyed
to the wrapper's file, so 1,073 of the SUT's 1,079 matrix rows name
`FrameworkMasterSuite.scala`. The SUT's 8 tests that call `cancel()`
showed up in `killedBy` for each of the 8 mutants with killers, 8 of 19 on
one. Read a SUT test's kills with that in mind (testFramer-own.225).
Checked 2026-12-08.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store, `~/.sbt`,
`~/.cache/coursier` and `~/.cache/mill` with what this profile uses,
including Mill's Zulu JDK. Then it builds once offline with each tool.

The front matter lists JDK 17 beside JDK 21, so prewarm's devbox stage puts
both in the Nix store. Its project keeps 21 in charge, since 21 comes first.
`prewarm.sh --sut <url>` fetches a named SUT's own dependencies, the plugins
this profile adds and the images its CI names.

- `profiles/samples/scala/check.sh`
  - does: re-runs every sample record in this profile, from the testFramer root
  - result: exit 0, `== 0 unexpected`, 12.2 minutes in the VM. It ran 3.4 minutes on the host on 2026-11-26.
  - checked: 2026-12-08, sample, devbox 0.22.0
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 26 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `COURSIER_MODE=offline sbt --batch test`
  - does: builds and tests from the caches alone, in a fresh copy
  - result: exit 0, `Passed: Total 21, Failed 0, Errors 0, Passed 21`, 9.9 s
  - checked: 2026-11-26, sample copy, sbt 1.12.15
- `COURSIER_MODE=offline mill test`
  - does: the same on Mill, in a fresh copy
  - result: exit 0, `185/185, SUCCESS] mill test 37s`
  - checked: 2026-11-26, sample copy, Mill 1.1.8

## Sources

- sbt testing, `testOnly` and `fork`: https://www.scala-sbt.org/1.x/docs/Testing.html (read 2026-11-26)
- sbt command line reference, cache directories: https://www.scala-sbt.org/1.x/docs/Command-Line-Reference.html (read 2026-11-26)
- sbt server: https://www.scala-sbt.org/1.x/docs/sbt-server.html (read 2026-11-26)
- Mill installation, versions and JVM: https://mill-build.org/mill/cli/installation-ide.html (read 2026-11-26)
- Mill Scala intro, `SbtModule`: https://mill-build.org/mill/scalalib/intro.html (read 2026-11-26)
- Mill testing: https://mill-build.org/mill/scalalib/testing.html (read 2026-11-26)
- Mill scoverage contrib: https://mill-build.org/mill/contrib/scoverage.html (read 2026-11-26)
- MUnit getting started: https://scalameta.org/munit/docs/getting-started.html (read 2026-11-26)
- MUnit filtering: https://scalameta.org/munit/docs/filtering.html (read 2026-11-26)
- MUnit ScalaCheck integration: https://scalameta.org/munit/docs/integrations/scalacheck.html (read 2026-11-26)
- ScalaTest install: https://www.scalatest.org/install (read 2026-11-26)
- ScalaCheck: https://scalacheck.org/ (read 2026-11-26)
- sttp client: https://sttp.softwaremill.com/en/latest/ (read 2026-11-26)
- sbt-scoverage README: https://github.com/scoverage/sbt-scoverage (read 2026-11-26)
- Stryker4s getting started: https://stryker-mutator.io/docs/stryker4s/getting-started/ (read 2026-11-26)
- Stryker4s configuration: https://stryker-mutator.io/docs/stryker4s/configuration/ (read 2026-11-26)
- Stryker4s README, Mill and Maven plugins: https://github.com/stryker-mutator/stryker4s (read 2026-11-26)
- Scala 3 binary compatibility, TASTy versions: https://docs.scala-lang.org/scala3/reference/language-versions/binary-compatibility.html (read 2026-11-26)
- Maven Central, `maven-metadata.xml` per artifact for versions: https://repo1.maven.org/maven2/ (read 2026-11-26)

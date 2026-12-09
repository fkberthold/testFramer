---
profile: java
kind: language
origin: preset
checked: 2026-11-26
devbox: [jdk-headless@21.0.12.1+1, maven@latest, gradle_9@latest]
---
# Java profile

Covers Java test tools and the Maven and Gradle build tools under devbox,
with their wrapper scripts. Scala builds live in `scala.md`. Browser E2E,
schema-driven API tests, databases and network chaos live in the
cross-language profiles. Testcontainers is here because Java SUTs use it from
their own tests.

Every record below ran on 2026-11-26 in `profiles/samples/java/` on a NixOS
host with devbox 0.17.2 and Docker 29.8.1, unless it says
`spring-petclinic clone`. `check.sh` beside the sample re-runs all of them,
petclinic included. The sample has both a `pom.xml` and a
`build.gradle.kts`, as petclinic does.

## Detection

| Signal | Means |
|---|---|
| `pom.xml` | Maven project. See Environment, Maven. |
| `build.gradle`, `build.gradle.kts`, `settings.gradle*` | Gradle project. See Environment, Gradle. |
| `pom.xml` and `build.gradle*` both | either tool builds it. The README and CI show which one the SUT's people use. |
| `mvnw`, `.mvn/wrapper/maven-wrapper.properties` | Maven wrapper. Run `./mvnw`. `distributionUrl` names the Maven version. |
| `gradlew`, `gradle/wrapper/gradle-wrapper.properties` | Gradle wrapper. Run `./gradlew`. `distributionUrl` names the Gradle version. |
| `<modules>` in `pom.xml`, `include(` in `settings.gradle*` | multi-module build. Run the build from its root. |
| `<java.version>`, `<maven.compiler.release>` in `pom.xml` | JDK version to add to devbox, at least this one |
| `JavaLanguageVersion.of(` in `build.gradle*` | Gradle toolchain. Devbox's JDK major must equal it (see Pitfalls). |
| `.java-version`, `.sdkmanrc`, `.tool-versions` | JDK version to add to devbox |
| `org.junit.jupiter` in build files or test imports | existing: JUnit Jupiter (Unit, Component) |
| `junit:junit`, `org.junit.Test` imports | existing: JUnit 4 (Unit, Component). No preset, so research it. |
| `testng` in build files | existing: TestNG (Unit, Component). No preset, so research it. |
| `mockito` in build files | existing: Mockito (Component, Chaos) |
| `org.testcontainers` in build files | existing: Testcontainers (Component). Check its version against Docker (see Pitfalls). |
| `rest-assured` in build files | existing: REST Assured (API) |
| `spring-boot-starter-test`, `MockMvc`, `WebTestClient` in tests | existing: framework test clients (API) |
| `jacoco` in build files | existing: JaCoCo (Coverage) |
| `net.jqwik` in build files | jqwik for Property. Recon reports it and Frank decides whether agents use it or a Property candidate. This is the one exception to existing tools winning (see Pitfalls). |
| `org.jetbrains:jetCheck` or `jetCheck` in build files | existing: jetCheck (Property) |
| `io.vavr:vavr-test` or `vavr-test` in build files | existing: Vavr Test (Property) |
| `junit-quickcheck`, `quicktheories`, `americium`, `kotest-property` in build files | existing: that tool (Property). No preset, so research it. |
| `pitest` in build files | existing: PIT (Mutation) |
| `maven-checkstyle-plugin`, `nohttp`, `spring-javaformat`, `spotless`, `maven-enforcer-plugin` in build files | lint steps that can fail a test run. See Pitfalls. |
| `maven-failsafe-plugin`, `*IT.java` | commands: integration tests run in `mvn verify`, not `mvn test` |
| `mvn`, `mvnw`, `gradle` or `gradlew` in `.github/workflows/*.yml` | commands: the CI job runs the SUT's tests |

## Environment

Add a JDK whose major version matches the SUT. Devbox's JDK sets
`JAVA_HOME`, and Maven, Gradle and both wrappers use it. Without a JDK
package, `java` on PATH is the host's (see Pitfalls).

| Package | Add when | Version checked |
|---|---|---|
| `jdk-headless@<full version>` | always, major matching the SUT | 21.0.12.1 from `jdk-headless@21.0.12.1+1`. `jdk-headless@21` gave 21+35 from 2023. |
| `maven@latest` | Maven project with no `mvnw`, or to make one | 3.9.16 |
| `gradle_9@latest` | Gradle project with no `gradlew`, or to make one | 9.8.0. `gradle@latest` gave 8.14.4. |

`devbox search jdk-headless --show-all` lists the full versions. Maven and
Gradle downloads land in `~/.m2` and `~/.gradle`, outside the working repo.

### devbox

- `devbox add jdk-headless@<full version>`
  - does: adds or replaces the JDK, run at the working repo root
  - result: exit 0, 13.2 s for `devbox rm jdk-headless && devbox add jdk-headless@17.0.20.1+1`, which downloaded JDK 17
  - checked: 2026-11-26, sample copy, devbox 0.17.2
- `command -v java && java -version 2>&1 | head -1 && echo "JAVA_HOME=$JAVA_HOME"`
  - does: shows which JDK runs
  - result: exit 0, `.devbox/nix/profile/default/bin/java`, `openjdk version "21.0.12.1"`, `JAVA_HOME=/nix/store/...-openjdk-headless-21.0.12.1+1/lib/openjdk`
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox run --pure -- "cd sut && command -v java || echo no java on PATH"`
  - does: drops the host PATH, run at the working repo root
  - result: exit 0, `no java on PATH` in a copy with no JDK package. Without `--pure` it found the host's Zulu 21.0.11.
  - checked: 2026-11-26, sample copy, devbox 0.17.2

### Maven

Maven has no add command. Add a `<dependency>` with `<scope>test</scope>`
to `pom.xml`, or call a plugin by its full coordinates, which needs no edit
(see JaCoCo). Swap `mvn` for `./mvnw` when the SUT has a wrapper.

- `mvn -version`
  - does: shows the Maven and JDK in use
  - result: exit 0, `Java version: 21.0.12.1, vendor: N/A, runtime: /nix/store/...-openjdk-headless-21.0.12.1+1/lib/openjdk`
  - checked: 2026-11-26, sample, Maven 3.9.16
- `mvn -B test`
  - does: compiles and runs every test Surefire finds
  - result: exit 0, `Tests run: 24, Failures: 0, Errors: 0, Skipped: 0`, 7.7 s with `clean`
  - checked: 2026-11-26, sample, Maven 3.9.16, Surefire 3.6.1
- `./mvnw -B test`
  - does: the same through the SUT's wrapper
  - result: exit 0, `Tests run: 24, Failures: 0, Errors: 0, Skipped: 0`, 6.1 s
  - checked: 2026-11-26, sample, Maven wrapper 3.3.4
- `MAVEN_USER_HOME=<empty dir> ./mvnw -B --version`
  - does: shows the wrapper's first-run download
  - result: exit 0, `Maven home: <empty dir>/wrapper/dists/apache-maven-3.9.16/56ba1f9f`, 1.2 s
  - checked: 2026-11-26, sample, Maven wrapper 3.3.4
- `mvn -B -q wrapper:wrapper`
  - does: writes `mvnw` and `.mvn/wrapper/maven-wrapper.properties` for the running Maven
  - result: exit 0, `distributionUrl=.../apache-maven-3.9.16-bin.zip`, 6.3 s
  - checked: 2026-11-26, sample copy without a wrapper, Maven 3.9.16
- `mvn -B test -Dcheckstyle.skip=true`
  - does: skips a checkstyle step bound to `validate`
  - result: exit 0, `Tests run: 24`. Without it, exit 1 with `You have 1 Checkstyle violation`.
  - checked: 2026-11-26, sample copy with an http URL, maven-checkstyle-plugin 3.6.0
- `./mvnw -B validate -Dcheckstyle.skip=true`
  - does: skips petclinic's NoHttp check, which runs in `validate`
  - result: exit 0, `BUILD SUCCESS`, 8.6 s. Without it, exit 1 with `NoHttp: http:// URLs are not allowed but got 'http://spring.io/'` for a stray text file.
  - checked: 2026-11-26, spring-petclinic clone, Maven 3.9.16, maven-checkstyle-plugin 3.6.0
- `./mvnw -B validate -Dspring-javaformat.skip=true`
  - does: skips petclinic's format check, which also runs in `validate`
  - result: exit 0, `BUILD SUCCESS`, 8.1 s. Without it, exit 1 with `Formatting violations` for one badly spaced method.
  - checked: 2026-11-26, spring-petclinic clone, spring-javaformat-maven-plugin 0.0.47

### Gradle

Gradle has no add command either. Add a `testImplementation(...)` line to
`build.gradle.kts` or `build.gradle`. Swap `gradle` for `./gradlew` when the
SUT has a wrapper. `--console=plain` keeps task lines readable in a log.

- `gradle --version`
  - does: shows the Gradle and the JDK its daemon uses
  - result: exit 0, `Daemon JVM: /nix/store/...-openjdk-headless-21.0.12.1+1/lib/openjdk (no Daemon JVM specified, using current Java home)`
  - checked: 2026-11-26, sample, Gradle 9.8.0
- `gradle test --console=plain`
  - does: compiles and runs every test. Prints no count on success.
  - result: exit 0, `BUILD SUCCESSFUL in 20s` with `clean`
  - checked: 2026-11-26, sample, Gradle 9.8.0
- `cat build/test-results/test/*.xml | grep -c "<testcase"`
  - does: counts the tests the last run executed
  - result: exit 0, `24`
  - checked: 2026-11-26, sample, Gradle 9.8.0
- `gradle test --rerun --console=plain`
  - does: runs the tests even when Gradle thinks they're up to date
  - result: exit 0. Without `--rerun` a second run printed `Task :test UP-TO-DATE` in 2.0 s.
  - checked: 2026-11-26, sample, Gradle 9.8.0
- `./gradlew test --rerun --console=plain`
  - does: the same through the SUT's wrapper
  - result: exit 0, `BUILD SUCCESSFUL in 21s`
  - checked: 2026-11-26, sample, Gradle wrapper 9.8.0
- `GRADLE_USER_HOME=<empty dir> ./gradlew --version`
  - does: shows the wrapper's first-run download
  - result: exit 0, `Downloading https://services.gradle.org/distributions/gradle-9.8.0-bin.zip`, then `Gradle 9.8.0`, 4.9 s
  - checked: 2026-11-26, sample, Gradle wrapper 9.8.0
- `gradle wrapper --console=plain`
  - does: writes `gradlew` and `gradle/wrapper/` for the running Gradle
  - result: exit 0, `distributionUrl=https\://services.gradle.org/distributions/gradle-9.8.0-bin.zip`, 3.0 s
  - checked: 2026-11-26, sample copy without a wrapper, Gradle 9.8.0
- `gradle build -x checkstyleMain -x checkstyleTest --console=plain`
  - does: runs the full build without its checkstyle tasks
  - result: exit 0, 2.2 s. Without `-x`, exit 1 on the http URL. `gradle test` passed with the URL in place.
  - checked: 2026-11-26, sample copy with an http URL, Gradle 9.8.0
- `gradle --status`
  - does: lists running Gradle daemons. `gradle --stop` ends them.
  - result: exit 0, `772043 IDLE 9.8.0`
  - checked: 2026-11-26, sample, Gradle 9.8.0

## Candidates

| Job | Candidate | Fits when | Cost |
|---|---|---|---|
| E2E | JUnit Jupiter | CLI SUT. Start it as its own JVM with `ProcessBuilder` and check stdout and exit code. | 2 tests, 0.4 s. No new packages. |
| E2E | `browser.md` | the SUT has a web UI | see that profile |
| E2E | REST Assured | service with no UI. Drive the stood-up stack over HTTP. | as the API row |
| API | REST Assured | HTTP service, started in a fixture or already stood up | 2 tests, 1.8 s. One dependency that pulls in Groovy. |
| API | JDK HttpClient | HTTP service, and no new dependency wanted | 1 test, 0.2 s. Ships with the JDK. |
| API | framework test clients | Spring MockMvc or WebTestClient. Requests run in process. | not measured |
| API | `api.md` | the SUT publishes an OpenAPI or GraphQL schema | see that profile |
| Component | JUnit Jupiter | a class with collaborators passed in | 2 tests, 0.03 s |
| Component | Mockito | a collaborator to fake, such as a `DataSource` | 1 test, 1.3 s |
| Component | Testcontainers | a real database or broker in Docker | 1 test, 3.0 s with the image present. Needs Docker. |
| Unit | JUnit Jupiter | any Java SUT | 11 tests, 0.1 s |
| Coverage | JaCoCo | any Java SUT. Maven runs it with no pom edit. Gradle needs a plugin line or an init script. | 8.9 s against 7.7 s without it, on Maven with `clean`. Writes `target/site/jacoco/`. |
| Property | jetCheck | pure functions with invariants, when a shrunk failing input helps. Also generates command sequences for stateful code. | 2 properties, 100 tries each, 0.05 s. One 86 kB jar and JetBrains annotations. |
| Property | Vavr Test | pure functions with invariants, when the first failing input is enough | 2 properties, 1000 tries each, 0.04 s. An 82 kB jar plus Vavr at 1.1 MB. |
| Property | `api.md` | property tests driven by an HTTP schema | see that profile |
| Mutation | PIT | unit and component tests over in-process code | 44 mutations in 11 s, 19 s with Maven start. Writes `target/pit-reports/`. |
| Chaos | Mockito | a collaborator's failure, injected with `thenThrow` | 1 test in the component suite |
| Chaos | `chaos.md` | network or process faults between services | see that profile |

## Tools

### JUnit Jupiter

- jobs: Unit, Component, E2E
- package: `org.junit.jupiter:junit-jupiter`, with `org.junit:junit-bom` for the version
- version: 6.1.3
- docs: https://docs.junit.org/current/user-guide/

JUnit 6 kept the Jupiter API of JUnit 5 and needs Java 17. Platform,
Jupiter and Vintage now share one version number. A SUT on JUnit 5 runs the
same commands. Surefire picks tests by path pattern. The sample keeps one
package per layer.

- `mvn -B test -Dtest="<package path>/**"`
  - does: runs one layer by package
  - result: exit 0. unit `Tests run: 15`, component `Tests run: 4`, api `Tests run: 3`, e2e `Tests run: 2`
  - checked: 2026-11-26, sample, JUnit 6.1.3, Surefire 3.6.1
- `mvn -B test -Dtest=<class>`
  - does: runs one test class by simple name
  - result: exit 0, `Tests run: 1, Failures: 0, Errors: 0, Skipped: 0` for `LedgerContainerTest`
  - checked: 2026-11-26, sample, JUnit 6.1.3, Surefire 3.6.1
- `mvn -B test -Dtest="tally.unit.*"`
  - does: shows that a dotted package pattern fails
  - result: exit 1, `No tests matching pattern "tally.unit.*" were executed!`
  - checked: 2026-11-26, sample, Surefire 3.6.1
- `gradle test --rerun --tests "<package>.*" --console=plain`
  - does: runs one layer by package on Gradle
  - result: exit 0, `BUILD SUCCESSFUL in 6s`, 15 test results written for `tally.unit.*`
  - checked: 2026-11-26, sample, JUnit 6.1.3, Gradle 9.8.0

### Mockito

- jobs: Component, Chaos
- package: `org.mockito:mockito-core`
- version: 5.24.0
- docs: https://javadoc.io/doc/org.mockito/mockito-core/latest/org.mockito/org/mockito/Mockito.html

`when(db.getConnection()).thenThrow(new SQLException("connection refused"))`
makes a collaborator fail on cue. On JDK 21 Mockito attaches its agent at
run time and prints a warning (see Pitfalls).

- `mvn -B test -Dtest="tally/component/**"`
  - does: runs component tests, one with an injected fault
  - result: exit 0, `Tests run: 4, Failures: 0, Errors: 0, Skipped: 0`, 20.4 s including the container test
  - checked: 2026-11-26, sample, Mockito 5.24.0

### Testcontainers

- jobs: Component
- package: `org.testcontainers:testcontainers-<module>` and `org.testcontainers:testcontainers-junit-jupiter`, with `org.testcontainers:testcontainers-bom`
- version: 2.0.5
- docs: https://java.testcontainers.org/

Version 2 renamed the modules (`postgresql` became
`testcontainers-postgresql`), moved container classes to per-module packages
such as `org.testcontainers.postgresql`, and dropped JUnit 4.
`@Testcontainers(disabledWithoutDocker = true)` skips the class when Docker
is missing. Testcontainers starts a `testcontainers/ryuk` container that
removes the others when the JVM exits.

- `mvn -B test -Dtest=LedgerContainerTest`
  - does: runs a test against PostgreSQL in Docker
  - result: exit 0, `Tests run: 1, Failures: 0, Errors: 0, Skipped: 0`, 3.0 s in the test, 19.2 s with Maven start. 0 postgres containers left after.
  - checked: 2026-11-26, sample, Testcontainers 2.0.5, Docker 29.8.1, `postgres:15-alpine`
- `mvn -B test -Dtest=LedgerContainerTest`, with Testcontainers 1.21.3
  - does: shows an old Testcontainers against Docker 29
  - result: exit 0, `Tests run: 1, Failures: 0, Errors: 0, Skipped: 1`. Without `disabledWithoutDocker`, exit 1 with `Could not find a valid Docker environment`. 1.21.4 passed.
  - checked: 2026-11-26, sample copy, Testcontainers 1.21.3 and 1.21.4, Docker 29.8.1

### REST Assured

- jobs: API, E2E
- package: `io.rest-assured:rest-assured`
- version: 6.3.0
- docs: https://rest-assured.io/docs/getting-started/

The sample's tests start the server on port 0, so parallel runs don't
collide. Against a stood-up stack, set `baseURI` and `port` to it. The docs
page shows 7.0.0-RC1, and 6.3.0 is the newest release on Maven Central.

- `mvn -B test -Dtest="tally/api/**"`
  - does: runs the HTTP tests, REST Assured and JDK HttpClient
  - result: exit 0, `Tests run: 3, Failures: 0, Errors: 0, Skipped: 0`, 16.2 s with Maven start
  - checked: 2026-11-26, sample, REST Assured 6.3.0

### JDK HttpClient

- jobs: API
- package: none, `java.net.http` in the JDK
- version: JDK 21.0.12.1
- docs: https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html

- `mvn -B test -Dtest=HttpClientTest`
  - does: runs the one HttpClient test
  - result: exit 0 as part of the api layer run above, 0.2 s in the test
  - checked: 2026-11-26, sample, JDK 21.0.12.1

### framework test clients

- jobs: API
- package: ships with the framework, such as `spring-boot-starter-test`
- version: [claude] unverified
- docs: https://docs.spring.io/spring-framework/reference/testing/mockmvc.html

Spring's MockMvc and WebTestClient send requests without a socket. The
sample has no framework, so none of this ran. A SUT that already uses one
has it as an existing tool.

### JaCoCo

- jobs: Coverage
- package: `org.jacoco:jacoco-maven-plugin`, or Gradle's `jacoco` plugin
- version: 0.8.16
- docs: https://www.jacoco.org/jacoco/trunk/doc/

JaCoCo's agent counts code in the test JVM only. The sample's E2E test
passes the agent on to the child JVM it starts (see Pitfalls).

- `mvn -B org.jacoco:jacoco-maven-plugin:0.8.16:prepare-agent test org.jacoco:jacoco-maven-plugin:0.8.16:report`
  - does: coverage with no pom edit. Writes `target/site/jacoco/` with HTML, XML and CSV.
  - result: exit 0, `Analyzed bundle 'tally' with 6 classes`, 8.9 s with `clean`
  - checked: 2026-11-26, sample, JaCoCo 0.8.16
- `awk -F, "NR>1 {m+=\$8; c+=\$9} END {printf \"lines %d/%d %.1f%%\\n\", c, m+c, 100*c/(m+c)}" target/site/jacoco/jacoco.csv`
  - does: prints the line total, for the recon report
  - result: exit 0, `lines 75/84 89.3%`
  - checked: 2026-11-26, sample, JaCoCo 0.8.16
- `mvn -B -q clean org.jacoco:jacoco-maven-plugin:0.8.16:prepare-agent test org.jacoco:jacoco-maven-plugin:0.8.16:report -Dtest="tally/e2e/**" && grep ",Cli," target/site/jacoco/jacoco.csv | cut -d, -f3,8,9`
  - does: shows the CLI's lines missed and covered from E2E alone
  - result: exit 0, `Cli,4,7`. Before the test passed the agent on, the CLI showed 0 of 11.
  - checked: 2026-11-26, sample, JaCoCo 0.8.16
- `gradle test --rerun jacocoTestReport --console=plain`
  - does: coverage on Gradle with the `jacoco` plugin applied. `jacocoTestReport` doesn't run the tests itself.
  - result: exit 0, `BUILD SUCCESSFUL in 22s`, then `lines 75/84 89.3%` from `build/reports/jacoco/test/jacocoTestReport.csv`
  - checked: 2026-11-26, sample, JaCoCo 0.8.16, Gradle 9.8.0
- `gradle test jacocoTestReport --init-script <init script> --console=plain`
  - does: coverage on Gradle with no build edit. The script is `profiles/samples/java/jacoco.init.gradle`. Keep it outside `sut/`.
  - result: exit 0, `BUILD SUCCESSFUL in 22s`, `lines 75/84 89.3%`. Without it, exit 1 with `Task 'jacocoTestReport' not found`.
  - checked: 2026-11-26, sample copy without the jacoco plugin, Gradle 9.8.0

Explore's connector for the XML report is `../.claude/skills/framer-run/tree/jacoco.py`. Groups
are the report's packages.

- `python3 ../.claude/skills/framer-run/tree/jacoco.py <jacoco xml> --base . --out jacoco.tree.json && python3 ../.claude/skills/framer-run/tree/check.py jacoco.tree.json`
  - does: turns the XML report into an Explore coverage tree and validates it
  - result: exit 0, `jacoco.tree.json: ok, coverage (jacoco): 3 groups, 3 files`
  - checked: 2026-12-04, testFramer's JaCoCo fixture, JaCoCo 0.8.16, JDK 21

### jetCheck

- jobs: Property
- package: `org.jetbrains:jetCheck`
- version: 0.3.0
- docs: https://github.com/JetBrains/jetCheck

jetCheck is a plain library with no test engine. Call
`PropertyChecker.forAll(generator, predicate)` inside a Jupiter `@Test`, and
Surefire and Gradle run it with no config. It tries 100 inputs by default
and shrinks a failing one. The failure message holds a `rechecking("...")`
string that replays the shrunk case. It has no `long` generator, so the
sample zips two `Generator.integers(min, max)` into a record. Its one
dependency is `org.jetbrains:annotations`. The records for both property
tools ran under `devbox run --pure`, so no host JDK could answer.
`check.sh` plants a bug in `Core.split` on a copy, giving the leftover cents
to one share too few.

- `mvn -B test -Dtest="CoreProperties*"`
  - does: runs the jetCheck and Vavr Test properties together
  - result: exit 0, `Tests run: 4, Failures: 0, Errors: 0, Skipped: 0`, 0.05 s for the 2 jetCheck properties
  - checked: 2026-11-26, sample, jetCheck 0.3.0, Vavr Test 1.0.0, Surefire 3.6.1
- `mvn -B test -Dtest=CorePropertiesJetCheckTest`
  - does: shows a property catching a bug planted in `Core.split`
  - result: exit 1, `Falsified on Bill[total=1746067, people=3]`, `Shrunk in 6 stages, by trying 10 examples`, counted under `Errors: 1`. With the bug removed, `-Dtest="CoreProperties*"` exited 0 with `Tests run: 4`.
  - checked: 2026-11-26, sample copy with a planted bug, jetCheck 0.3.0
- `gradle test --rerun --tests "tally.unit.CoreProperties*" --console=plain`
  - does: runs both tools' properties on Gradle
  - result: exit 0, `BUILD SUCCESSFUL in 13s`. With the planted bug, exit 1 with `4 tests completed, 2 failed`.
  - checked: 2026-11-26, sample and sample copy, jetCheck 0.3.0, Vavr Test 1.0.0, Gradle 9.8.0

### Vavr Test

- jobs: Property
- package: `io.vavr:vavr-test`
- version: 1.0.0
- docs: https://github.com/vavr-io/vavr-test

Vavr Test is a plain library too. Inside a Jupiter `@Test`, chain
`Property.def(name).forAll(arbitraries).suchThat(predicate).check().assertIsSatisfied()`.
It tries 1000 inputs by default and prints one `OK, passed` line per
property. It doesn't shrink, so a failure shows the first input that
failed. Its README's example uses JUnit 4, and the same calls work under
Jupiter. It pulls in `io.vavr:vavr` 1.0.1, a 1.1 MB jar.

- `mvn -B test -Dtest=CorePropertiesVavrTest`
  - does: runs the Vavr Test properties
  - result: exit 0, `shares add up to the total: OK, passed 1000 tests in 2 ms.`
  - checked: 2026-11-26, sample, Vavr Test 1.0.0
- `mvn -B test -Dtest=CorePropertiesVavrTest`, with the planted bug
  - does: shows a property catching a bug planted in `Core.split`
  - result: exit 1, `Falsified(propertyName = shares add up to the total, count = 1, sample = (5656971, 21))`, counted under `Failures: 1`
  - checked: 2026-11-26, sample copy with a planted bug, Vavr Test 1.0.0

### PIT

- jobs: Mutation
- package: `org.pitest:pitest-maven` plus `org.pitest:pitest-junit5-plugin`, or Gradle plugin `info.solidsoft.pitest`
- version: 1.30.2, junit5 plugin 1.2.3, Gradle plugin 1.19.0
- docs: https://pitest.org/quickstart/maven/, https://gradle-pitest-plugin.solidsoft.info/

The JUnit 5 plugin goes under the Maven plugin's `<dependencies>`, so PIT
needs a pom edit. The sample's config targets `tally.*` and selects the
unit and component tests.

```xml
<targetClasses><param>tally.*</param></targetClasses>
<targetTests><param>tally.unit.*</param><param>tally.component.*</param></targetTests>
<excludedTestClasses><param>tally.component.LedgerContainerTest</param></excludedTestClasses>
<timestampedReports>false</timestampedReports>
```

- `mvn -B test-compile org.pitest:pitest-maven:mutationCoverage`
  - does: mutates the classes and runs the selected tests against each mutant
  - result: exit 0, `Generated 44 mutations Killed 25 (57%)`, 19 mutants with no coverage, 19.3 s
  - checked: 2026-11-26, sample, PIT 1.30.2, pitest-junit5-plugin 1.2.3
- `mvn -B test-compile org.pitest:pitest-maven:1.30.2:mutationCoverage -DtargetClasses="tally.*" -DtargetTests="tally.unit.*"`
  - does: shows that PIT can't run from the command line alone
  - result: exit 1, `Please check you have correctly installed the pitest plugin for your project's test library (JUnit 5, TestNG, JUnit 4 etc)`
  - checked: 2026-11-26, sample copy without PIT in the pom, PIT 1.30.2
- `gradle pitest --console=plain`
  - does: the same on Gradle, with the plugin's `pitest { }` block set like the pom
  - result: exit 0, `Generated 44 mutations Killed 25 (57%)`, 14.4 s. Writes `build/reports/pitest/`.
  - checked: 2026-11-26, sample, gradle-pitest-plugin 1.19.0, PIT 1.30.2, Gradle 9.8.0

## Pitfalls

**A worktree must test its own classes.** Each bead's worktree has its own
`sut/`, and `harness/run` exports it as `$FRAMER_SUT`. A layer that puts
main's `target/classes` or `build/classes` on the classpath runs main's
code, and a break in the worktree stays green. Build in the tree, such as
`mvn -f "$FRAMER_SUT/pom.xml"` or `gradle -p "$FRAMER_SUT"`, and share only
the dependency cache (`~/.m2`, `~/.gradle`), [claude] unverified.

**Devbox's short JDK version picks an old build.** `jdk-headless@21`
resolved to 21+35 from 2023, and `jdk21@latest` did the same. `jdk@21` gave
21.0.9 and pulled in GTK. Pin the full version from `devbox search
jdk-headless --show-all`. Checked 2026-11-26.

**Without a JDK package, two JDKs answer.** `java` on PATH was the host's
Zulu 21.0.11, while `mvn -version` showed a Nix JDK 21.0.12.1 that the
Maven package falls back to when `JAVA_HOME` is unset. Gradle's package does
the same with a JDK 25. Add a JDK package so `JAVA_HOME` points at it, or
use `devbox run --pure`. Checked 2026-11-26 on the host. The VM has no host
JDK, [claude] unverified.

**A lint step fails the test run before any test starts.** Checkstyle,
NoHttp, spring-javaformat and the enforcer often bind to `validate`, which
`mvn test` runs first. Skip each one by its plugin's property, such as
`-Dcheckstyle.skip=true` or `-Dspring-javaformat.skip=true`. Gradle's
`test` task doesn't depend on `checkstyleMain`, but `build` and `check` do,
so exclude those tasks with `-x`. Skipping a lint step is Frank's call when
the SUT's own CI runs it. Checked 2026-11-26.

**Maven ignores a misspelled skip property.** `-Dcheckstyle.skipp=true`
ran the check anyway and failed with `You have 1 Checkstyle violation`. An
exit 0 after a skip flag doesn't prove the flag worked. Check the plugin's
docs for the exact name. Checked 2026-11-26.

**Surefire's `-Dtest` takes paths, not dotted packages.**
`-Dtest="tally.unit.*"` matched nothing and exited 1, and
`-Dtest="tally/unit/**"` ran 15 tests. Gradle's `--tests "tally.unit.*"`
takes the dotted form. Checked 2026-11-26.

**JaCoCo misses code run in a child JVM.** The CLI showed 0 of 11 lines
covered while its E2E tests passed, because they start it as a new JVM. The
sample's test copies JaCoCo's `-javaagent` argument from
`ManagementFactory.getRuntimeMXBean().getInputArguments()` to the child, and
the CLI reached 7 of 11. Checked 2026-11-26.

**Mockito warns on JDK 21.** It prints `Mockito is currently self-attaching
to enable the inline-mock-maker` and a JDK warning about dynamic agents. The
tests pass. Mockito's docs say to add it as a `-javaagent` to the test JVM,
which edits the build. Checked 2026-11-26.

**jqwik is excluded from the rig.** [frank] Rig agents don't use jqwik, and
the profile offers jetCheck and Vavr Test for Property instead. Version
1.10.2 printed a stdout line addressed to AI agents on every run. Its user
guide has an anti-AI usage clause saying the project isn't meant for AI
coding agents, and its repo has a `.noai` file. The author's stance is
clear, so the rig respects it. When a SUT already uses jqwik, recon reports
it and Frank decides. That's the one exception to the SUT's existing tools
winning. Checked 2026-11-26.

**jetCheck failures count as errors.** A falsified property throws
`PropertyFalsified`, which isn't an `AssertionError`, so Surefire reported
`Failures: 0, Errors: 1`. Read both counts. Vavr Test throws
`AssertionError` and shows under `Failures`. Checked 2026-11-26.

**jetCheck's shrink can stop well short of the smallest case.** With the
planted bug, any total not divisible by the head count fails, so `total=1,
people=2` is the smallest case. In three runs jetCheck stopped at totals of
1746067, 4467137 and 2881. Treat the printed case as a lead and write the
small regression test by hand. Checked 2026-11-26.

**Most other JVM property tools are stale or awkward from Java.**
junit-quickcheck 1.0 (2020), QuickTheories 0.26 (2019) and
functionaljava-quickcheck 5.0 (2022) had no commits in the past year.
Americium 2.3.0 (2026-10-29) is active and shrinks. It pulls Scala 3, cats,
fs2, circe, Guava and Byte Buddy onto the test classpath. I suspect those
would clash with a SUT's own Guava or Byte Buddy. Kotest 6.2.7's `checkAll`
and `forAll` take a Kotlin `Continuation`, as `javap` showed for the one-
and two-input forms. Java would need a coroutine bridge to call them. None
of these tools restricts AI use in its license or README. Checked
2026-11-26.

**Testcontainers 1.21.3 skips its tests on this Docker.** With
`disabledWithoutDocker = true` the container test reported `Skipped: 1` and
Maven exited 0. Without that flag it exited 1 with an error. 1.21.4 and
2.0.5 passed against Docker 29.8.1. A SUT pinned below 1.21.4 can look green
while its database tests never run. Read Surefire's `Skipped` count.
Checked 2026-11-26.

**`dependency:go-offline` doesn't fetch everything a test run needs.** In an
empty local repository it finished, then `mvn -o test` exited 1 with `The
following artifacts could not be resolved`. Surefire fetches its JUnit
Platform provider at run time. Run the real test command once instead (see
Pre-warm). Checked 2026-11-26.

**Gradle skips tests it thinks are up to date.** A second `gradle test`
printed `Task :test UP-TO-DATE` and ran nothing. Use `--rerun` for one task
or `--rerun-tasks` for all. Checked 2026-11-26.

**A Gradle toolchain needs devbox's JDK at the same major version.** With
`JavaLanguageVersion.of(17)` and devbox on JDK 21, `gradle test` exited 1
with `Cannot find a Java installation on your machine (Linux 6.18.55 amd64)
matching: {languageVersion=17, ...}`. No toolchain download repository was
set, so Gradle couldn't fetch one. Switching devbox to `jdk-headless@17.0.20.1+1` fixed it, and the switch
took 13 s. Maven's `<maven.compiler.release>` has no such rule, and JDK 21
built the sample's release-21 code. Checked 2026-11-26.

**Maven Central's newest gradle-pitest-plugin breaks on Gradle 9.** Version
1.15.0 is the newest there, and it failed with `Could not get unknown
property 'baseDir' for extension 'reporting'`. The Gradle plugin portal has
1.19.0, which works. Plugin versions come from the portal. Checked
2026-11-26.

**The Gradle daemon holds about 1 GB after the build.** One idle 9.8.0
daemon held 980 MB, and devbox's Gradle and the wrapper shared it.
`gradle --status` lists daemons and `gradle --stop` ends them. Checked
2026-11-26.

**Devbox's gradle plugin writes `gradle.properties` at the working repo
root.** It holds `org.gradle.java.home` set to devbox's JDK. The plugin
writes it only when the file is missing or empty, so a later JDK change
leaves it stale. Gradle reads it only for a build rooted there, and the SUT
builds from `sut/`. Add it to the working repo's `.gitignore`. Checked
2026-11-26.

**Tool output dirties the tree.** `target/`, `build/` and `.gradle/` land
in `sut/`. Most SUTs ignore all three. Check the SUT's `.gitignore` before
the first run. Checked 2026-11-26.

## Pre-warm

Run `check.sh` before the day. It fills the Nix store, `~/.m2` and
`~/.gradle` with what this profile uses, and pulls `postgres:15-alpine` and
`testcontainers/ryuk:0.14.0` (4.8 MB). Then it builds once offline with
each tool. For a known SUT, run its own test command once with the network
on, since `dependency:go-offline` misses Surefire's provider.

- `profiles/samples/java/check.sh`
  - does: re-runs every record in this profile, from the testFramer root. Needs Docker and network.
  - result: exit 0, `== 0 unexpected`, 246 s warm. An earlier run the same night had 2 unexpected in the Gradle toolchain and offline copies, with no output past devbox's own lines. Both passed when run again by hand.
  - checked: 2026-11-26, sample, devbox 0.17.2
- `devbox install`
  - does: fills the Nix store with the sample's packages, run at the sample root
  - result: exit 0, `Finished installing packages.`, 71 ms warm
  - checked: 2026-11-26, sample, devbox 0.17.2
- `mvn -B -o test`
  - does: runs the suite from `~/.m2` alone, in a fresh copy
  - result: exit 0, `Tests run: 24, Failures: 0, Errors: 0, Skipped: 0`, 7.8 s
  - checked: 2026-11-26, sample copy, Maven 3.9.16
- `r=$(mktemp -d); rc=0; mvn -B -q dependency:go-offline -Dmaven.repo.local=$r && mvn -B -o test -Dmaven.repo.local=$r || rc=$?; rm -rf "$r"; exit $rc`
  - does: tests whether `go-offline` alone fills a repository
  - result: exit 1, `could not be resolved: org.apache.maven.surefire:surefire-junit-platform:jar:3.6.1`, 59 s
  - checked: 2026-11-26, sample copy, Maven 3.9.16, maven-dependency-plugin default
- `gradle --offline test --console=plain`
  - does: runs the suite from `~/.gradle` alone, in a fresh copy
  - result: exit 0, `BUILD SUCCESSFUL in 23s`
  - checked: 2026-11-26, sample copy, Gradle 9.8.0

## Sources

- JUnit user guide, 6.1.3: https://docs.junit.org/current/user-guide/ (read 2026-11-26)
- JUnit 6.0.0 release notes: https://docs.junit.org/6.0.0/release-notes/ (read 2026-11-26)
- Surefire, running a single test: https://maven.apache.org/surefire/maven-surefire-plugin/examples/single-test.html (read 2026-11-26)
- Failsafe usage: https://maven.apache.org/surefire/maven-failsafe-plugin/usage.html (read 2026-11-26)
- Mockito javadoc: https://javadoc.io/doc/org.mockito/mockito-core/latest/org.mockito/org/mockito/Mockito.html (link checked 2026-11-26)
- Testcontainers for Java: https://java.testcontainers.org/ (link checked 2026-11-26)
- Testcontainers PostgreSQL module: https://java.testcontainers.org/modules/databases/postgres/ (read 2026-11-26)
- Testcontainers 2.0.0 release: https://github.com/testcontainers/testcontainers-java/releases/tag/2.0.0 (read 2026-11-26)
- Testcontainers 1.21.4 release: https://github.com/testcontainers/testcontainers-java/releases/tag/1.21.4 (read 2026-11-26)
- REST Assured getting started: https://rest-assured.io/docs/getting-started/ (read 2026-11-26)
- JDK 21 HttpClient: https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html (link checked 2026-11-26)
- Spring MockMvc: https://docs.spring.io/spring-framework/reference/testing/mockmvc.html (link checked 2026-11-26)
- JaCoCo docs: https://www.jacoco.org/jacoco/trunk/doc/ (link checked 2026-11-26)
- JaCoCo Maven plugin: https://www.jacoco.org/jacoco/trunk/doc/maven.html (read 2026-11-26)
- Gradle JaCoCo plugin: https://docs.gradle.org/current/userguide/jacoco_plugin.html (read 2026-11-26)
- jqwik user guide, anti-AI usage clause: https://jqwik.net/docs/current/user-guide.html (read 2026-11-26)
- jqwik `.noai` file: https://github.com/jqwik-team/jqwik/blob/main/.noai (read 2026-11-26)
- jetCheck README: https://github.com/JetBrains/jetCheck (read 2026-11-26)
- jetCheck `PropertyChecker` source, defaults: https://github.com/JetBrains/jetCheck/blob/master/src/main/java/org/jetbrains/jetCheck/PropertyChecker.java (read 2026-11-26)
- jetCheck `Generator` source: https://github.com/JetBrains/jetCheck/blob/master/src/main/java/org/jetbrains/jetCheck/Generator.java (read 2026-11-26)
- jetCheck license, Apache 2.0: https://github.com/JetBrains/jetCheck/blob/master/LICENSE (read 2026-11-26)
- Vavr Test README: https://github.com/vavr-io/vavr-test (read 2026-11-26)
- Vavr Test license, Apache 2.0: https://github.com/vavr-io/vavr-test/blob/main/LICENSE (read 2026-11-26)
- Americium README: https://github.com/sageserpent-open/americium (read 2026-11-26)
- Americium 2.3.0 pom, dependencies: https://repo1.maven.org/maven2/com/sageserpent/americium_3/2.3.0/americium_3-2.3.0.pom (read 2026-11-26)
- Kotest property testing docs: https://kotest.io/docs/proptest/property-based-testing.html (read 2026-11-26)
- junit-quickcheck README: https://github.com/pholser/junit-quickcheck (read 2026-11-26)
- QuickTheories README: https://github.com/quicktheories/QuickTheories (read 2026-11-26)
- Functional Java README: https://github.com/functionaljava/functionaljava (read 2026-11-26)
- PIT Maven quickstart: https://pitest.org/quickstart/maven/ (read 2026-11-26)
- gradle-pitest-plugin: https://gradle-pitest-plugin.solidsoft.info/ (read 2026-11-26)
- Gradle plugin portal, gradle-pitest-plugin versions: https://plugins.gradle.org/m2/info/solidsoft/pitest/info.solidsoft.pitest.gradle.plugin/maven-metadata.xml (read 2026-11-26)
- Gradle toolchains: https://docs.gradle.org/current/userguide/toolchains.html (read 2026-11-26)
- Gradle command line, `--rerun` and `-x`: https://docs.gradle.org/current/userguide/command_line_interface.html (read 2026-11-26)
- Gradle wrapper: https://docs.gradle.org/current/userguide/gradle_wrapper.html (read 2026-11-26)
- Maven wrapper: https://maven.apache.org/tools/wrapper/ (read 2026-11-26)
- maven-checkstyle-plugin `check`, `checkstyle.skip`: https://maven.apache.org/plugins/maven-checkstyle-plugin/check-mojo.html (read 2026-11-26)
- spring-javaformat, skip properties: https://github.com/spring-io/spring-javaformat (read 2026-11-26)
- maven-dependency-plugin `go-offline`: https://maven.apache.org/plugins/maven-dependency-plugin/go-offline-mojo.html (read 2026-11-26)
- devbox gradle plugin source: https://github.com/jetify-com/devbox/blob/main/plugins/gradle.json (read 2026-11-26)
- spring-petclinic pom: https://github.com/spring-projects/spring-petclinic/blob/main/pom.xml (read 2026-11-26)
- Maven Central, `maven-metadata.xml` per artifact for versions: https://repo1.maven.org/maven2/ (read 2026-11-26)

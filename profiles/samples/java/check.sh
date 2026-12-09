#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/java.md and print one result line
# for each, to refresh the profile's command records. The sample builds with
# Maven and with Gradle. Checks that break the build run on copies in a temp
# directory that is removed on exit. The last block clones spring-petclinic.
# Needs Docker for the Testcontainers test. Took 4 minutes warm on 2026-11-26.
# usage: profiles/samples/java/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the Gradle daemons this script started, then remove the copies.
cleanup() {
  (cd "$here" && devbox run -- 'cd sut && gradle --stop' >/dev/null 2>&1)
  rm -rf "$scratch"
}
trap cleanup EXIT

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter is skipped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | grep -v -e '^Info:' -e '^[[:space:]]*$' \
    -e '^Error: error running script' | grep -E -- "$pattern" | tail -n 1 | cut -c 1-160)
  if [[ $rc != "$want" ]]; then
    flag="  UNEXPECTED, wanted exit $want"
    unexpected=$((unexpected + 1))
  fi
  printf '%s\n  exit %s, %s ms: %s%s\n' "$cmd" "$rc" "$ms" "${line:-(no output)}" "$flag"
}

# in_sut <dir> <wanted exit> <command> [pattern]
# Runs a command from <dir>/sut inside <dir>'s devbox, as the profile says to.
# With pure=--pure set, devbox drops the host PATH.
in_sut() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  # shellcheck disable=SC2086
  out=$(cd "$dir" && devbox run ${pure:-} -- "cd sut && $cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# at_root <dir> <wanted exit> <command> [pattern]
# Runs a command in <dir> outside devbox. Used for devbox's own commands.
at_root() {
  local dir=$1 want=$2 cmd=$3 pattern=${4:-.} start out rc
  start=${EPOCHREALTIME/./}
  out=$(cd "$dir" && bash -c "$cmd" 2>&1)
  rc=$?
  report "$cmd" "$want" "$rc" "$(((${EPOCHREALTIME/./} - start) / 1000))" "$out" "$pattern"
}

# copy_sample <name>: print the path of a fresh copy with no build output.
copy_sample() {
  local dest=$scratch/$1
  mkdir -p "$dest"
  cp "$here/devbox.json" "$here/devbox.lock" "$here/jacoco.init.gradle" "$dest/"
  tar -C "$here" -cf - --exclude=target --exclude=build --exclude=.gradle sut |
    tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

# Maven's summary line.
mvn_ok='Tests run: [0-9]+, Failures: [0-9]+, Errors: [0-9]+, Skipped: [0-9]+$'
# The jacoco.csv line total, as a percentage.
csv_total='awk -F, "NR>1 {m+=\$8; c+=\$9} END {printf \"lines %d/%d %.1f%%\\n\", c, m+c, 100*c/(m+c)}"'
running_containers() { docker ps -q --filter ancestor=postgres:15-alpine | wc -l; }

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'command -v java && java -version 2>&1 | head -1 && echo "JAVA_HOME=$JAVA_HOME"' 'version|JAVA_HOME'
in_sut "$here" 0 'mvn -version' 'Java version'
in_sut "$here" 0 'gradle --version' 'Daemon JVM|Launcher JVM'
in_sut "$here" 0 'grep -h distributionUrl .mvn/wrapper/maven-wrapper.properties gradle/wrapper/gradle-wrapper.properties'

echo "== host tools leak in when devbox has no JDK: a copy without one"
j=$(copy_sample nojdk)
at_root "$j" 0 'devbox rm jdk-headless'
in_sut "$j" 0 'echo "$(command -v java): $(java -version 2>&1 | grep -i runtime)"' 'Runtime'
in_sut "$j" 0 'mvn -version' 'Java version'
in_sut "$j" 0 'gradle --version' 'Daemon JVM'
at_root "$j" 0 'devbox run --pure -- "cd sut && command -v java || echo no java on PATH"'

echo "== Maven: the sample"
in_sut "$here" 0 'mvn -B clean test' "$mvn_ok"
for layer in unit component api e2e; do
  in_sut "$here" 0 "mvn -B test -Dtest=\"tally/$layer/**\"" "$mvn_ok"
done
in_sut "$here" 1 'mvn -B test -Dtest="tally.unit.*"' 'No tests matching'
in_sut "$here" 0 'mvn -B test -Dtest=LedgerContainerTest' "$mvn_ok"
echo "postgres containers left running: $(running_containers)"
in_sut "$here" 0 'mvn -B clean org.jacoco:jacoco-maven-plugin:0.8.16:prepare-agent test org.jacoco:jacoco-maven-plugin:0.8.16:report' 'Analyzed bundle|BUILD'
in_sut "$here" 0 "$csv_total target/site/jacoco/jacoco.csv"
in_sut "$here" 0 'mvn -B -q clean org.jacoco:jacoco-maven-plugin:0.8.16:prepare-agent test org.jacoco:jacoco-maven-plugin:0.8.16:report -Dtest="tally/e2e/**" && grep ",Cli," target/site/jacoco/jacoco.csv | cut -d, -f3,8,9'
in_sut "$here" 0 'mvn -B test-compile org.pitest:pitest-maven:mutationCoverage' 'Generated [0-9]+ mutations|BUILD FAILURE'
in_sut "$here" 0 './mvnw -B test' "$mvn_ok"
in_sut "$here" 0 'h=$(mktemp -d); rc=0; MAVEN_USER_HOME=$h ./mvnw -B --version || rc=$?; rm -rf "$h"; exit $rc' 'Maven home'

echo "== Property: jetCheck and Vavr Test, under devbox --pure"
pure=--pure in_sut "$here" 0 'mvn -B test -Dtest="CoreProperties*"' "$mvn_ok"
pure=--pure in_sut "$here" 0 'mvn -B test -Dtest=CorePropertiesVavrTest' 'passed [0-9]+ tests'
pure=--pure in_sut "$here" 0 'gradle test --rerun --tests "tally.unit.CoreProperties*" --console=plain' 'BUILD'

echo "== Property: a planted bug in split, on a copy, then restored"
b=$(copy_sample propbug)
# Give the leftover cents to one share too few, so the shares no longer sum.
sed -i 's|shares\[i\] = i < extra ?|shares[i] = i + 1 < extra ?|' "$b/sut/src/main/java/tally/Core.java"
pure=--pure in_sut "$b" 1 'mvn -B test -Dtest=CorePropertiesJetCheckTest' 'Falsified on'
pure=--pure in_sut "$b" 1 'mvn -B test -Dtest=CorePropertiesVavrTest' 'Falsified\('
pure=--pure in_sut "$b" 1 'gradle test --tests "tally.unit.CoreProperties*" --console=plain' 'tests completed'
sed -i 's|shares\[i\] = i + 1 < extra ?|shares[i] = i < extra ?|' "$b/sut/src/main/java/tally/Core.java"
pure=--pure in_sut "$b" 0 'mvn -B test -Dtest="CoreProperties*"' "$mvn_ok"

echo "== Maven: PIT with no pom edit, on a copy without the plugin"
n=$(copy_sample nopit)
# Drop the pitest-maven plugin block, so the copy has no PIT config. This uses
# sed because the VM has no python3 outside devbox.
sed -i '/<plugin>/{N;/<groupId>org\.pitest<\/groupId>/{:a;/<\/plugin>/!{N;ba};d}}' "$n/sut/pom.xml"
in_sut "$n" 1 'mvn -B test-compile org.pitest:pitest-maven:1.30.2:mutationCoverage -DtargetClasses="tally.*" -DtargetTests="tally.unit.*"' 'pitest plugin|BUILD'

echo "== Maven: wrapper generation, on a copy without mvnw"
w=$(copy_sample mvnwrapper)
rm -rf "$w/sut/mvnw" "$w/sut/mvnw.cmd" "$w/sut/.mvn"
in_sut "$w" 0 'mvn -B -q wrapper:wrapper && cat .mvn/wrapper/maven-wrapper.properties' 'distributionUrl'

echo "== Maven: a lint step in validate, on a copy with an http URL"
l=$(copy_sample mvnlint)
sed -i 's|^/\*\* Money parsing|// Spec: http://spring.io/money\n&|' "$l/sut/src/main/java/tally/Core.java"
in_sut "$l" 1 'mvn -B test' 'Use https|You have'
in_sut "$l" 1 'mvn -B test -Dcheckstyle.skipp=true' 'Use https|ERROR\] Failed to execute'
in_sut "$l" 0 'mvn -B test -Dcheckstyle.skip=true' "$mvn_ok"

echo "== Maven: offline runs"
o=$(copy_sample mvnoffline)
in_sut "$o" 0 'mvn -B -o test' "$mvn_ok"
in_sut "$o" 1 'r=$(mktemp -d); rc=0; mvn -B -q dependency:go-offline -Dmaven.repo.local=$r && mvn -B -o test -Dmaven.repo.local=$r || rc=$?; rm -rf "$r"; exit $rc' 'could not be resolved'

echo "== Testcontainers 1.x against this Docker, on a copy"
t=$(copy_sample tc1)
sed -i -e 's|<version>2.0.5</version>|<version>1.21.3</version>|' \
  -e 's|<artifactId>testcontainers-postgresql</artifactId>|<artifactId>postgresql</artifactId>|' \
  -e 's|<artifactId>testcontainers-junit-jupiter</artifactId>|<artifactId>junit-jupiter</artifactId>|' "$t/sut/pom.xml"
sed -i 's|org.testcontainers.postgresql.PostgreSQLContainer|org.testcontainers.containers.PostgreSQLContainer|' \
  "$t/sut/src/test/java/tally/component/LedgerContainerTest.java"
in_sut "$t" 0 'mvn -B test -Dtest=LedgerContainerTest' "$mvn_ok"
sed -i 's|(disabledWithoutDocker = true)||' "$t/sut/src/test/java/tally/component/LedgerContainerTest.java"
in_sut "$t" 1 'mvn -B test -Dtest=LedgerContainerTest' 'Could not find a valid Docker'
sed -i 's|<version>1.21.3</version>|<version>1.21.4</version>|' "$t/sut/pom.xml"
in_sut "$t" 0 'mvn -B test -Dtest=LedgerContainerTest' "$mvn_ok"
echo "postgres containers left running: $(running_containers)"

echo "== Gradle: the sample"
in_sut "$here" 0 'gradle clean test --console=plain' 'BUILD'
in_sut "$here" 0 'cat build/test-results/test/*.xml | grep -c "<testcase"'
in_sut "$here" 0 'gradle test --console=plain' 'Task :test'
in_sut "$here" 0 'gradle test --rerun --tests "tally.unit.*" --console=plain' 'Task :test'
in_sut "$here" 0 'gradle test --rerun jacocoTestReport --console=plain' 'BUILD'
in_sut "$here" 0 "$csv_total build/reports/jacoco/test/jacocoTestReport.csv"
in_sut "$here" 0 'gradle pitest --console=plain' 'Generated [0-9]+ mutations|BUILD FAILED'
in_sut "$here" 0 './gradlew test --rerun --console=plain' 'BUILD'
in_sut "$here" 0 'h=$(mktemp -d); rc=0; GRADLE_USER_HOME=$h ./gradlew --version || rc=$?; rm -rf "$h"; exit $rc' 'Downloading|^Gradle '
in_sut "$here" 0 'gradle --status' 'IDLE|BUSY|No Gradle daemons'

echo "== Gradle: JaCoCo from an init script, on a copy without the plugin"
g=$(copy_sample gradleinit)
sed -i -e '/^\s*jacoco$/d' -e '/^jacoco {/,/^}/d' -e '/^tasks.jacocoTestReport {/,/^}/d' "$g/sut/build.gradle.kts"
in_sut "$g" 1 'gradle jacocoTestReport --console=plain' 'not found'
in_sut "$g" 0 'gradle test jacocoTestReport --init-script ../jacoco.init.gradle --console=plain' 'BUILD'
in_sut "$g" 0 "$csv_total build/reports/jacoco/test/jacocoTestReport.csv"

echo "== Gradle: wrapper generation, on a copy without gradlew"
gw=$(copy_sample gradlewrapper)
rm -rf "$gw/sut/gradlew" "$gw/sut/gradlew.bat" "$gw/sut/gradle"
in_sut "$gw" 0 'gradle wrapper --console=plain && grep distributionUrl gradle/wrapper/gradle-wrapper.properties' 'distributionUrl'

echo "== Gradle: a lint task, on a copy with an http URL"
gl=$(copy_sample gradlelint)
sed -i 's|^/\*\* Money parsing|// Spec: http://spring.io/money\n&|' "$gl/sut/src/main/java/tally/Core.java"
in_sut "$gl" 0 'gradle test --console=plain' 'BUILD'
in_sut "$gl" 1 'gradle build --console=plain' 'Use https'
in_sut "$gl" 0 'gradle build -x checkstyleMain -x checkstyleTest --console=plain' 'BUILD'

echo "== Gradle: breakages, each on its own copy"
gt=$(copy_sample gradle-toolchain)
sed -i 's|JavaLanguageVersion.of(21)|JavaLanguageVersion.of(17)|' "$gt/sut/build.gradle.kts"
in_sut "$gt" 1 'gradle test --console=plain' 'Cannot find a Java installation|toolchain download'
at_root "$gt" 0 'devbox rm jdk-headless && devbox add jdk-headless@17.0.20.1+1'
in_sut "$gt" 0 'gradle test --console=plain' 'BUILD'
in_sut "$gt" 0 'gradle --stop'
gp=$(copy_sample gradle-oldpitest)
sed -i 's|version "1.19.0"|version "1.15.0"|' "$gp/sut/build.gradle.kts"
in_sut "$gp" 1 'gradle test --console=plain' 'baseDir'

echo "== Gradle: offline run"
go=$(copy_sample gradleoffline)
in_sut "$go" 0 'gradle --offline test --console=plain' 'BUILD'

echo "== spring-petclinic: lint steps in validate, on a fresh clone"
p=$scratch/petclinic
mkdir -p "$p"
cp "$here/devbox.json" "$here/devbox.lock" "$p/"
git clone -q --depth 1 https://github.com/spring-projects/spring-petclinic "$p/sut"
in_sut "$p" 0 './mvnw -B validate' 'BUILD'
printf 'see http://spring.io/\n' >"$p/sut/notes.txt"
in_sut "$p" 1 './mvnw -B validate' 'NoHttp'
in_sut "$p" 0 './mvnw -B validate -Dcheckstyle.skip=true' 'BUILD'
rm "$p/sut/notes.txt"
sed -i '0,/^}/s|^}|  int  badlyFormatted( ) { return 1 ; }\n}|' "$p/sut/src/main/java/org/springframework/samples/petclinic/PetClinicApplication.java"
in_sut "$p" 1 './mvnw -B validate' 'Formatting violations|ERROR\] Failed to execute'
in_sut "$p" 0 './mvnw -B validate -Dspring-javaformat.skip=true' 'BUILD'

echo "== $unexpected unexpected"
((unexpected == 0))

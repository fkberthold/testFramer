#!/usr/bin/env bash
# shellcheck disable=SC2016
# Re-run the commands recorded in profiles/scala.md and print one result line
# for each, to refresh the profile's command records. The sample builds with
# sbt and with Mill. Checks that break the build run on copies in a temp
# directory that is removed on exit. The first sbt run uses an empty HOME, to
# measure sbt's first-run downloads. Takes 3 to 9 minutes warm, by load.
# usage: profiles/samples/scala/check.sh
# Commands are single-quoted on purpose: devbox expands them, not this script.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
unexpected=0

# Stop the sbt server and Mill daemon this script started, then remove the copies.
cleanup() {
  (cd "$here" && devbox run -- 'cd sut && sbt --client shutdown; mill shutdown' >/dev/null 2>&1)
  rm -rf "$scratch"
}
trap cleanup EXIT

# report <command> <wanted exit> <exit> <ms> <output> [pattern]
# Prints the command, then its exit code, its time and the last output line
# that matches pattern, cut to 160 characters. Devbox chatter and terminal
# colors are dropped.
report() {
  local cmd=$1 want=$2 rc=$3 ms=$4 out=$5 pattern=${6:-.} line flag=""
  line=$(printf '%s\n' "$out" | tr '\r' '\n' | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' |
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
  out=$(cd "$dir" && devbox run -- "cd sut && $cmd" 2>&1)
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
  cp "$here/devbox.json" "$here/devbox.lock" "$dest/"
  tar -C "$here" -cf - --exclude=target --exclude=out --exclude=.bsp sut | tar -C "$dest" -xf -
  printf '%s\n' "$dest"
}

# sbt's summary line, and Mill's last line.
sbt_ok='Passed: Total|Failed: Total|error\]'
mill_ok='[0-9]+/[0-9]+, (SUCCESS|FAILED)\]'
cli_rate='tr "\n" " " < target/scala-3.9.0/scoverage-report/scoverage.xml | grep -oE "name=\"tally.Cli\"[^>]*statement-rate=\"[0-9.]+\"" | grep -oE "statement-rate.*"'

echo "== devbox"
at_root "$here" 0 'devbox install'
in_sut "$here" 0 'pwd'
in_sut "$here" 0 'command -v java && java -version 2>&1 | head -1 && echo "JAVA_HOME=$JAVA_HOME"' 'version|JAVA_HOME'
in_sut "$here" 0 'sbt --script-version'
in_sut "$here" 0 'mill --version' 'java.home'

echo "== sbt: first run with empty caches"
in_sut "$here" 0 'h=$(mktemp -d); rc=0; HOME=$h XDG_CACHE_HOME=$h/.cache sbt -Duser.home=$h --batch test >"$h.log" 2>&1 || rc=$?; echo "$(grep "Passed: Total" "$h.log"), cache $(du -sh "$h" | cut -f1)"; rm -rf "$h" "$h.log"; exit $rc' 'Passed: Total|cache'

echo "== sbt: the sample"
in_sut "$here" 0 'sbt --batch clean test' "$sbt_ok"
in_sut "$here" 0 'sbt --batch test' 'Total time'
for layer in unit component api e2e; do
  in_sut "$here" 0 "sbt --batch \"testOnly tally.$layer.*\"" "$sbt_ok"
done
in_sut "$here" 0 'sbt --batch "testOnly tally.unit.CoreSuite -- *formats*"' "$sbt_ok"
in_sut "$here" 0 'sbt --batch clean coverage test coverageReport' 'Statement coverage'
in_sut "$here" 0 'sbt --batch clean coverage "testOnly tally.e2e.*" coverageReport' 'Statement coverage'
in_sut "$here" 0 "$cli_rate"
in_sut "$here" 0 'sbt --batch clean stryker' 'Mutation score'
in_sut "$here" 0 'ls target/stryker4s-report/*/report.json | wc -l'
in_sut "$here" 0 'sbt --client "testOnly tally.unit.*"' "$sbt_ok"
in_sut "$here" 0 'sbt --client "testOnly tally.unit.*"' "$sbt_ok"
in_sut "$here" 0 'sbt --client shutdown'

echo "== sbt: breakages, each on its own copy"
f=$(copy_sample sbt-nofork)
sed -i 's|Test / fork := true|Test / fork := false|' "$f/sut/build.sbt"
in_sut "$f" 1 'sbt --batch "testOnly tally.e2e.*"' 'Failed: Total'
o=$(copy_sample sbt-scala33)
sed -i 's|scalaVersion := "3.9.0"|scalaVersion := "3.3.9"|' "$o/sut/build.sbt"
in_sut "$o" 1 'sbt --batch test' 'TASTy signature has wrong version|produced by Scala'

echo "== sbt: devbox's sbt 2 launcher on an sbt 1 build"
two=$(copy_sample sbt2)
at_root "$two" 0 'devbox rm sbt && devbox add sbt@2.0.10'
in_sut "$two" 0 'sbt --script-version && sbt --batch "testOnly tally.unit.*"' "$sbt_ok"

echo "== sbt: a JDK 17 in devbox, which sbt reaches only through --java-home"
j17=$(copy_sample sbt-jdk17)
at_root "$j17" 0 'devbox rm jdk-headless && devbox add openjdk17_headless@17.0.21.1+2'
in_sut "$j17" 0 'echo "JAVA_HOME=$JAVA_HOME"; java -version 2>&1 | head -1' 'version'
in_sut "$j17" 0 'sbt --batch "eval sys.props(\"java.version\")"' 'ans:'
in_sut "$j17" 0 'sbt --java-home "$JAVA_HOME" --batch "eval sys.props(\"java.version\")"' 'ans:'
in_sut "$j17" 0 'sbt --java-home "$JAVA_HOME" --batch clean coverage test coverageReport' 'Statement coverage'

echo "== sbt: offline run from the caches"
so=$(copy_sample sbt-offline)
in_sut "$so" 0 'COURSIER_MODE=offline sbt --batch test' "$sbt_ok"

echo "== Mill: the sample"
in_sut "$here" 0 'mill clean && mill test' "$mill_ok"
in_sut "$here" 0 'grep -c "<testcase" out/test/testForked.dest/test-report.xml'
in_sut "$here" 0 'mill test.testOnly "tally.unit.*"' 'Test run .* finished|SUCCESS|FAILED'
in_sut "$here" 0 'mill scoverage.xmlReport && mill scoverage.consoleReport' 'Statement coverage'
in_sut "$here" 0 'mill stryker' 'Mutation score'
in_sut "$here" 0 './mill --version' 'Mill Build Tool version'
in_sut "$here" 0 'mill shutdown' 'shutdown'

echo "== Mill: copies"
mj=$(copy_sample mill-systemjvm)
sed -i 's#^//| mill-version: 1.1.8$#&\n//| mill-jvm-version: system#' "$mj/sut/build.mill"
in_sut "$mj" 0 'mill --version' 'java.home'
in_sut "$mj" 0 'mill shutdown' 'shutdown'
ms=$(copy_sample mill-scoverage)
sed -i 's|def scoverageVersion = "2.5.2"|def scoverageVersion = "2.4.4"|' "$ms/sut/build.mill"
in_sut "$ms" 1 'mill test && mill scoverage.xmlReport' 'not found: .*2.4.4|FAILED'
in_sut "$ms" 0 'mill shutdown' 'shutdown'
mo=$(copy_sample mill-offline)
in_sut "$mo" 0 'COURSIER_MODE=offline mill test' "$mill_ok"
in_sut "$mo" 0 'mill shutdown' 'shutdown'

echo "== $unexpected unexpected"
((unexpected == 0))

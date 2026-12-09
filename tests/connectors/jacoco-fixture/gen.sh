#!/usr/bin/env bash
# Build the JaCoCo fixture and write its XML report.
# usage: tests/connectors/jacoco-fixture/gen.sh <scratch dir> <out.xml>
# Needs a JDK and JaCoCo 0.8.16's agent, core and report jars plus ASM 9.11.1
# in ~/.m2, as Maven leaves them.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
w=$1 out=$2
m=$HOME/.m2/repository
v=0.8.16 asm=9.11.1
cp="$m/org/jacoco/org.jacoco.core/$v/org.jacoco.core-$v.jar:$m/org/jacoco/org.jacoco.report/$v/org.jacoco.report-$v.jar"
for a in asm asm-commons asm-tree; do cp="$cp:$m/org/ow2/asm/$a/$asm/$a-$asm.jar"; done
mkdir -p "$w/classes" "$w/gen"
mapfile -t srcs < <(find "$here/src" -name '*.java' | sort)
javac -d "$w/classes" "${srcs[@]}"
java -javaagent:"$m/org/jacoco/org.jacoco.agent/$v/org.jacoco.agent-$v-runtime.jar=destfile=$w/jacoco.exec" -cp "$w/classes" shop.Main
javac -cp "$cp" -d "$w/gen" "$here/gen/Report.java"
java -cp "$cp:$w/gen" Report "$w/jacoco.exec" "$w/classes" "$here/src" "$out"

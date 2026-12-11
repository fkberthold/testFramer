#!/usr/bin/env bats
# cov2tsv.sh turns a coverage report into the per-file TSV that maturity.sh,
# gaps.sh and gain.sh read: path from the repo root, covered, statements,
# missing line ranges (testFramer-own.91).

setup() {
  C="$BATS_TEST_DIRNAME/cov2tsv.sh"
  T="$BATS_TEST_TMPDIR"
}

@test "coverage.py JSON: relative paths get the base, missing lines become ranges" {
  cat > "$T/cov.json" <<'EOF'
{"meta": {"version": "7.6"}, "files": {
  "kiosk/orders.py": {"summary": {"covered_lines": 7, "num_statements": 12}, "missing_lines": [3, 4, 5, 9, 12]},
  "kiosk/money.py": {"summary": {"covered_lines": 4, "num_statements": 4}, "missing_lines": []}},
 "totals": {"covered_lines": 11, "num_statements": 16}}
EOF
  run bash "$C" "$T/cov.json" /work sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'sut/kiosk/money.py\t4\t4\t' ]
  [ "${lines[1]}" = $'sut/kiosk/orders.py\t7\t12\t3-5,9,12' ]
}

@test "coverage.py JSON: absolute paths under the root lose the root" {
  printf '{"files": {"/work/sut/a/b.py": {"summary": {"covered_lines": 1, "num_statements": 2}, "missing_lines": [2]}}}\n' > "$T/cov.json"
  run bash "$C" "$T/cov.json" /work sut
  [ "$output" = $'sut/a/b.py\t1\t2\t2' ]
}

@test "lcov: DA lines give covered, statements and missing" {
  cat > "$T/lcov.info" <<'EOF'
TN:
SF:src/cart.js
DA:1,1
DA:2,0
DA:3,0
DA:5,4
end_of_record
SF:/work/sut/src/pay.js
DA:1,2
end_of_record
EOF
  run bash "$C" "$T/lcov.info" /work sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'sut/src/cart.js\t2\t4\t2-3' ]
  [ "${lines[1]}" = $'sut/src/pay.js\t1\t1\t' ]
}

@test "an unknown format is an error" {
  echo 'mode: set' > "$T/cov.out"
  run bash "$C" "$T/cov.out" /work sut
  [ "$status" -eq 1 ]
  [[ $output == *"coverage.py JSON, lcov, Cobertura or scoverage XML"* ]]
}

@test "coverage.py JSON with branches: covered, total and missing branches follow" {
  cat > "$T/cov.json" <<'EOF2'
{"files": {
  "kiosk/orders.py": {"summary": {"covered_lines": 7, "num_statements": 12, "covered_branches": 3, "num_branches": 6},
                      "missing_lines": [3], "missing_branches": [[2, 4], [9, -1], [11, 12]]},
  "kiosk/money.py": {"summary": {"covered_lines": 4, "num_statements": 4, "covered_branches": 0, "num_branches": 0},
                     "missing_lines": [], "missing_branches": []}}}
EOF2
  run bash "$C" "$T/cov.json" /work sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'sut/kiosk/money.py\t4\t4\t\t0\t0\t' ]
  [ "${lines[1]}" = $'sut/kiosk/orders.py\t7\t12\t3\t3\t6\t2>4,9>-1,11>12' ]
}

@test "lcov with BRDA lines: covered, total and missing branches follow" {
  cat > "$T/lcov.info" <<'EOF2'
SF:src/cart.js
DA:1,1
DA:2,0
BRDA:1,0,0,1
BRDA:1,0,1,0
BRDA:2,1,0,-
end_of_record
EOF2
  run bash "$C" "$T/lcov.info" /work sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'sut/src/cart.js\t1\t2\t2\t1\t3\t1.0.1,2.1.0' ]
}

# Run 10 passed the absolute dir pytest ran in as <base>, so every row came
# out as /home/.../sut/... while before.tsv said sut/... (testFramer-own.182).
@test "an absolute base under the root gives the same sut/ path as a relative one" {
  printf '{"files": {"kiosk/a.py": {"summary": {"covered_lines": 1, "num_statements": 2}, "missing_lines": [2]}}}\n' > "$T/cov.json"
  run bash "$C" "$T/cov.json" /work /work/sut/
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/kiosk/a.py\t1\t2\t2' ]
  run bash "$C" "$T/cov.json" /work/ ./sut
  [ "$output" = $'sut/kiosk/a.py\t1\t2\t2' ]
}

@test "a report that names one file in two path forms stops, never a doubled row" {
  printf '{"files": {"/work/sut/kiosk/a.py": {"summary": {"covered_lines": 1, "num_statements": 2}, "missing_lines": [2]}, "kiosk/a.py": {"summary": {"covered_lines": 2, "num_statements": 2}, "missing_lines": []}}}\n' > "$T/cov.json"
  run bash "$C" "$T/cov.json" /work sut
  [ "$status" -eq 1 ]
  [[ $output == *"sut/kiosk/a.py appears twice"* ]]
}

# The Scala rehearsal prep's sample (rehearsals/scala-prep.md), as sbt-scoverage
# 2.4.4 wrote it on Scala 3.3.9. Price.scala has 8 lines with statements.
# Lines 11 and 12 never ran. scoverage's Cobertura report lists one line
# element per statement, so line numbers repeat, and it marks branch lines
# with no condition-coverage (testFramer-own.198).
scoverage_cobertura() {
  sed "s#@SRC@#$1#" > "$T/cobertura.xml" <<'EOF2'
<?xml version="1.0"?>
<!DOCTYPE coverage SYSTEM "https://cobertura.sourceforge.net/xml/coverage-04.dtd">
<coverage line-rate="0.62" lines-valid="21" lines-covered="13" branches-valid="8" branches-covered="4" branch-rate="0.50" complexity="0" version="1.0" timestamp="1796581407831">
    <sources>
        <source>--source</source>
        <source>@SRC@</source>
    </sources>
    <packages>
        <package name="tiny" line-rate="0.62" branch-rate="0.50" complexity="0">
            <classes>
                <class name="tiny.Price" filename="tiny/Price.scala" line-rate="0.62" branch-rate="0.50" complexity="0">
                    <methods>
                        <method name="tiny/Price/grade" signature="()V" line-rate="0.40" branch-rate="0.25" complexity="0">
                            <lines>
                                <line number="12" hits="0" branch="false"/>
                                <line number="10" hits="1" branch="false"/>
                                <line number="9" hits="1" branch="false"/>
                                <line number="11" hits="0" branch="false"/>
                            </lines>
                        </method>
                    </methods>
                    <lines>
                        <line number="12" hits="0" branch="false"/>
                        <line number="7" hits="1" branch="true"/>
                        <line number="10" hits="1" branch="false"/>
                        <line number="9" hits="1" branch="false"/>
                        <line number="5" hits="0" branch="true"/>
                        <line number="6" hits="1" branch="false"/>
                        <line number="11" hits="0" branch="false"/>
                        <line number="10" hits="1" branch="true"/>
                        <line number="6" hits="1" branch="false"/>
                        <line number="11" hits="0" branch="true"/>
                        <line number="6" hits="1" branch="true"/>
                        <line number="5" hits="0" branch="false"/>
                        <line number="4" hits="1" branch="false"/>
                        <line number="11" hits="0" branch="true"/>
                        <line number="12" hits="0" branch="true"/>
                        <line number="6" hits="1" branch="true"/>
                        <line number="6" hits="1" branch="false"/>
                        <line number="10" hits="1" branch="false"/>
                        <line number="11" hits="0" branch="false"/>
                        <line number="6" hits="1" branch="false"/>
                        <line number="5" hits="1" branch="false"/>
                    </lines>
                </class>
            </classes>
        </package>
    </packages>
</coverage>
EOF2
}

# The same run's scoverage.xml, one statement element per statement, each
# with its absolute source path, cut to the attributes read. The last
# statement is an ignored one added to show it stays out.
scoverage_xml() {
  sed "s#@SRC@#$1#" > "$T/scoverage.xml" <<'EOF2'
<scoverage statement-count="21" statements-invoked="13" statement-rate="61.90" branch-rate="50.00" version="1.0" timestamp="1796581407865">
    <packages>
        <package name="tiny" statement-count="21" statements-invoked="13" statement-rate="61.90">
            <classes>
                <class name="tiny.Price" filename="tiny/Price.scala" statement-count="21" statements-invoked="13" statement-rate="61.90" branch-rate="50.00">
                    <methods>
                        <method name="tiny/Price/grade" statement-count="10" statements-invoked="4" statement-rate="40.00" branch-rate="25.00">
                            <statements>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="272" end="275" line="12" branch="false" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="216" end="227" line="10" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="176" end="185" line="9" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="246" end="257" line="11" branch="false" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="229" end="232" line="10" branch="true" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="259" end="262" line="11" branch="true" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="242" end="275" line="11" branch="true" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="272" end="275" line="12" branch="true" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="229" end="232" line="10" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="grade" start="259" end="262" line="11" branch="false" invocation-count="0" ignored="false">
</statement>
                            </statements>
                        </method>
                        <method name="tiny/Price/discount" statement-count="11" statements-invoked="9" statement-rate="81.82" branch-rate="75.00">
                            <statements>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="167" end="172" line="7" branch="true" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="100" end="101" line="5" branch="true" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="139" end="157" line="6" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="125" end="137" line="6" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="139" end="157" line="6" branch="true" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="100" end="101" line="5" branch="false" invocation-count="0" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="31" end="43" line="4" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="111" end="172" line="6" branch="true" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="115" end="137" line="6" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="147" end="157" line="6" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="88" end="98" line="5" branch="false" invocation-count="1" ignored="false">
</statement>
                                <statement source="@SRC@/tiny/Price.scala" method="discount" start="1" end="13" line="2" branch="true" invocation-count="0" ignored="true">
</statement>
                            </statements>
                        </method>
                    </methods>
                </class>
            </classes>
        </package>
    </packages>
</scoverage>
EOF2
}

# Hand count from Price.scala: statements on lines 4 5 6 7 9 10 11 12, so 8.
# Every line ran but 11 and 12, so 6 covered and 11-12 missing.
@test "scoverage's Cobertura: one row per line, not per statement, and no made-up branches" {
  mkdir -p "$T/work/sut/src/main/scala/tiny"
  touch "$T/work/sut/src/main/scala/tiny/Price.scala"
  scoverage_cobertura "$T/work/sut/src/main/scala"
  run bash "$C" "$T/cobertura.xml" "$T/work" sut
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/src/main/scala/tiny/Price.scala\t6\t8\t11-12' ]
}

@test "Cobertura: a source under the root that isn't on this machine still gives the root path" {
  scoverage_cobertura /work/sut/src/main/scala
  run bash "$C" "$T/cobertura.xml" /work sut
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/src/main/scala/tiny/Price.scala\t6\t8\t11-12' ]
}

@test "Cobertura: with no usable source, the filename gets the base" {
  scoverage_cobertura /elsewhere/src/main/scala
  run bash "$C" "$T/cobertura.xml" /work sut
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/tiny/Price.scala\t6\t8\t11-12' ]
}

# Hand count of branch statements, the ignored one left out: line 5 one,
# 6 two, 7 one, 10 one, 11 two, 12 one. 4 of 8 ran, as sbt printed
# "Branch coverage: 50.00%". The missed ones sit on 5, 11 twice and 12.
@test "scoverage XML: lines as in Cobertura, plus its branch statements as branches" {
  scoverage_xml /work/sut/src/main/scala
  run bash "$C" "$T/scoverage.xml" /work sut
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/src/main/scala/tiny/Price.scala\t6\t8\t11-12\t4\t8\t5.0.0,11.0.0,11.0.1,12.0.0' ]
}

@test "Cobertura with condition-coverage: branch counts come from it" {
  cat > "$T/cov.xml" <<'EOF2'
<?xml version="1.0" ?>
<coverage version="7.6" timestamp="1" lines-valid="4" lines-covered="3" line-rate="0.75" branches-covered="1" branches-valid="2" branch-rate="0.5" complexity="0">
	<sources>
		<source>/work/sut</source>
	</sources>
	<packages>
		<package name="kiosk" line-rate="0.75" branch-rate="0.5" complexity="0">
			<classes>
				<class name="orders.py" filename="kiosk/orders.py" complexity="0" line-rate="0.75" branch-rate="0.5">
					<methods/>
					<lines>
						<line number="1" hits="1"/>
						<line number="2" hits="1" branch="true" condition-coverage="50% (1/2)" missing-branches="4"/>
						<line number="3" hits="1"/>
						<line number="4" hits="0"/>
					</lines>
				</class>
			</classes>
		</package>
	</packages>
</coverage>
EOF2
  run bash "$C" "$T/cov.xml" /work sut
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/kiosk/orders.py\t3\t4\t4\t1\t2\t2.0.1' ]
}

@test "XML that's none of Cobertura, scoverage or JaCoCo is an error" {
  echo '<testsuites/>' > "$T/junit.xml"
  run bash "$C" "$T/junit.xml" /work sut
  [ "$status" -eq 1 ]
  [[ $output == *"isn't Cobertura, scoverage or JaCoCo XML"* ]]
}

@test "Cobertura with no class elements is an error, not an empty baseline" {
  echo '<coverage/>' > "$T/cov.xml"
  run bash "$C" "$T/cov.xml" /work sut
  [ "$status" -eq 1 ]
  [[ $output == *"no files"* ]]
}

# trace.sh covers and covunion.py read per-test reports as coverage.py JSON
# or lcov. A tool that writes XML turns it into lcov at $OUT with covxml.py.
@test "covxml.py writes lcov that the lcov readers count the same as the XML" {
  scoverage_xml /work/sut/src/main/scala
  run python3 "$BATS_TEST_DIRNAME/covxml.py" "$T/scoverage.xml" /work
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "SF:/work/sut/src/main/scala/tiny/Price.scala" ]
  [[ $output == *$'BRDA:11,0,1,0\n'* ]]
  [[ $output == *$'DA:12,0\nLF:8\nLH:6\nend_of_record'* ]]
  printf '%s\n' "$output" > "$T/one.info"
  run bash "$C" "$T/one.info" /work sut
  [ "$output" = $'sut/src/main/scala/tiny/Price.scala\t6\t8\t11-12\t4\t8\t5.0.0,11.0.0,11.0.1,12.0.0' ]
}

# A Java SUT's coverage comes from JaCoCo, whose XML the readers didn't
# take, so a cover verb written for Java had nowhere to send its report
# (testFramer-2fw).
@test "covxml.py turns JaCoCo XML into lcov: a line ran when it covered an instruction, its branches covered then missed" {
  cat > "$BATS_TEST_TMPDIR/jacoco.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?><!DOCTYPE report PUBLIC "-//JACOCO//DTD Report 1.1//EN" "report.dtd"><report name="cli"><package name="org/x"><class name="org/x/A" sourcefilename="A.java"/><sourcefile name="A.java"><line nr="3" mi="0" ci="4" mb="1" cb="1"/><line nr="5" mi="2" ci="0" mb="0" cb="0"/></sourcefile></package></report>
XML
  run python3 "$BATS_TEST_DIRNAME/covxml.py" "$BATS_TEST_TMPDIR/jacoco.xml"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'SF:org/x/A.java\nBRDA:3,0,0,1\nBRDA:3,0,1,0\nBRF:2\nBRH:1\nDA:3,1\nDA:5,0\nLF:2\nLH:1\nend_of_record')" ]
  # cov2tsv.sh reads it with the source root as its base.
  run bash "$BATS_TEST_DIRNAME/cov2tsv.sh" "$BATS_TEST_TMPDIR/jacoco.xml" "$BATS_TEST_TMPDIR" sut/src/main/java
  [ "$status" -eq 0 ]
  [[ $output == *"sut/src/main/java/org/x/A.java"$'\t'"1"$'\t'"2"$'\t'"5"* ]]
}

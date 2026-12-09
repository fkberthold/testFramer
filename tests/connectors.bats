#!/usr/bin/env bats
# The Explore tree's coverage connectors and its validator
# (testFramer-own.154). Each connector turns one report format into a
# coverage document, and check.py holds every document to schema.json.
# The samples in tests/connectors/samples are real reports:
#   coverage.json, cobertura.xml  coverage.py 7.18.0 on fixtures/sut-ci (tally)
#   lcov.info, lcov-partial.info  c8 10.1.3 on fixtures/sut-lib, all tests and range.test.ts alone
#   jacoco.xml                    JaCoCo 0.8.16 on tests/connectors/jacoco-fixture (gen.sh)
#   cover.out                     go test -coverprofile, go 1.26.7, on fixtures/sut-cli (sources in go-sample/)

setup() {
  T="$BATS_TEST_DIRNAME/../skills/framer-run/tree"
  S="$BATS_TEST_DIRNAME/connectors/samples"
  J="$BATS_TEST_DIRNAME/connectors/jacoco-fixture"
  O="$BATS_TEST_TMPDIR/out.json"
}

conv() { python3 "$T/$1.py" "$S/$2" "${@:3}" > "$O"; }
q() { jq -cr "$1" "$O"; }
file() { q ".project.groups[].files[] | select(.path == \"$1\") | $2"; }

@test "coverage.py json: lines, branches and functions per file, grouped by package" {
  conv coveragepy coverage.json
  python3 "$T/check.py" "$O"
  [ "$(q '[.project.groups[] | [.id, .kind, .lang]]')" = '[["tally","package","python"]]' ]
  [ "$(q '.format')" = "coverage.py json" ]
  [ "$(q '.when')" = 2026-12-04T18:49:47.492647 ]
  [ "$(file tally/__main__.py .totals)" = '{"lines":[0,34],"branches":[0,8]}' ]
  [ "$(file tally/count.py '.functions[0]')" = '{"name":"count_words","line":6,"end":13,"lines":[6,6]}' ]
  [ "$(file tally/count.py '.branches["9"]')" = '{"covered":2,"total":2}' ]
  [ "$(file tally/__main__.py '.branches["11"]')" = '{"covered":0,"total":2,"missed":[12,13]}' ]
}

@test "cobertura from coverage.py: the same files and counts as its json, with relative paths" {
  conv cobertura cobertura.xml
  python3 "$T/check.py" "$O"
  cobertura=$(q '[.project.groups[].files[] | [.path, .totals]]')
  [ "$(q '.when')" = 2026-12-04T18:49:47 ]
  [ "$(file tally/__main__.py '.branches["11"]')" = '{"covered":0,"total":2,"missed":[12,13]}' ]
  conv coveragepy coverage.json
  [ "$cobertura" = "$(q '[.project.groups[].files[] | [.path, .totals]]')" ]
}

@test "lcov from c8: files group by directory, FN gives functions and a missed line stays missed" {
  conv lcov lcov.info
  python3 "$T/check.py" "$O"
  [ "$(q '[.project.groups[] | [.id, .kind, .lang]]')" = '[["src","directory","typescript"]]' ]
  [ "$(q '[.project.groups[].files[].path] | join(",")')" = src/index.ts,src/ops.ts,src/range.ts ]
  [ "$(file src/ops.ts .totals.lines)" = '[45,45]' ]
  [ "$(file src/ops.ts '.functions | map(.name) | join(",")')" = union,intersect,subtract,total ]
  conv lcov lcov-partial.info
  [ "$(file src/ops.ts .totals.lines)" = '[13,45]' ]
  [ "$(file src/ops.ts '.functions[0]')" = '{"name":"union","line":4,"end":8,"lines":[3,5]}' ]
  [ "$(file src/ops.ts '.lines.miss[0:3] | join(",")')" = 5,6,10 ]
}

@test "lcov: absolute paths under --base become relative, and the root package.json is no workspace" {
  b="$BATS_TEST_TMPDIR/sut"
  mkdir -p "$b/packages/core/src" "$b/src"
  echo '{"name":"root"}' > "$b/package.json"
  echo '{"name":"@acme/core"}' > "$b/packages/core/package.json"
  printf 'SF:%s\nFNL:0,1,3\nFNA:0,1,f\nDA:1,1\nDA:2,0\nBRDA:2,0,0,-\nBRDA:2,0,1,4\nend_of_record\nSF:src/a.js\nDA:1,1\n' "$b/packages/core/src/x.ts" > "$BATS_TEST_TMPDIR/l.info"
  python3 "$T/lcov.py" "$BATS_TEST_TMPDIR/l.info" --base "$b" > "$O"
  python3 "$T/check.py" "$O"
  [ "$(q '[.project.groups[] | [.id, .kind]]')" = '[["@acme/core","workspace"],["src","directory"]]' ]
  [ "$(file packages/core/src/x.ts '.functions[0]')" = '{"name":"f","line":1,"end":3,"lines":[1,2]}' ]
  [ "$(file packages/core/src/x.ts '.branches["2"]')" = '{"covered":1,"total":2}' ]
  # The last record had no end_of_record and still counts.
  [ "$(file src/a.js .totals.lines)" = '[1,1]' ]
}

@test "jacoco: packages are groups, sourcefiles are found under the source root, methods are functions" {
  conv jacoco jacoco.xml --base "$J"
  python3 "$T/check.py" "$O"
  [ "$(q '[.project.groups[] | .id] | join(",")')" = shop,shop.cart,shop.price ]
  [ "$(q '[.project.groups[].kind] | unique | join(",")')" = package ]
  [ "$(file src/shop/price/Price.java .totals)" = '{"lines":[2,6],"branches":[1,6]}' ]
  [ "$(file src/shop/price/Price.java '.functions | map([.name, .lines]) | tostring')" = '[["Price.withTax",[2,3]],["Price.discount",[0,3]]]' ]
  [ "$(file src/shop/price/Price.java '.branches["14"]')" = '{"covered":0,"total":4}' ]
  # With no base, the report's own package path stands.
  conv jacoco jacoco.xml
  [ "$(q '[.project.groups[].files[].path] | join(",")')" = shop/Main.java,shop/cart/Cart.java,shop/price/Price.java ]
}

@test "go coverprofile: the module path comes off, func lines give functions, and there's no branch level" {
  conv goprofile cover.out --base "$BATS_TEST_DIRNAME/connectors/go-sample"
  python3 "$T/check.py" "$O"
  [ "$(q '[.project.groups[] | [.id, .kind, .lang]]')" = '[[".","package","go"]]' ]
  [ "$(file sum.go .totals)" = '{"lines":[35,44],"branches":null}' ]
  [ "$(file sum.go '.functions | map(.name) | join(",")')" = Error,Sum ]
  [ "$(file main.go '.functions[0] | [.name, .line] | tostring')" = '["main",21]' ]
  conv goprofile cover.out
  [ "$(q '[.project.groups[].files[].path] | join(",")')" = example.com/colsum/main.go,example.com/colsum/sum.go ]
}

# One file in two path forms would put it in the tree twice and double its
# totals, as gain.md did in run 10 (testFramer-own.182).
@test "a file a report names twice, absolute and relative to --base, exits 1 and names it" {
  b="$BATS_TEST_TMPDIR/sut"
  mkdir -p "$b/src"
  printf 'SF:%s\nDA:1,1\nend_of_record\nSF:./src//a.js\nDA:1,0\nend_of_record\n' "$b/src/a.js" > "$BATS_TEST_TMPDIR/l.info"
  run python3 "$T/lcov.py" "$BATS_TEST_TMPDIR/l.info" --base "$b"
  [ "$status" -eq 1 ]
  [[ $output == *"src/a.js appears twice"* ]]
}

@test "a report in the wrong format exits 1 and says so, and a missing one exits 2" {
  run python3 "$T/jacoco.py" "$S/cobertura.xml"
  [ "$status" -eq 1 ]
  [[ $output == *"isn't a jacoco report: root element is coverage"* ]]
  run python3 "$T/lcov.py" "$S/coverage.json"
  [ "$status" -eq 1 ]
  run python3 "$T/coveragepy.py" "$S/nope.json"
  [ "$status" -eq 2 ]
}

@test "--out writes the file whole, and hostile path text stays data" {
  printf 'SF:src/<img src=x onerror=alert(1)>.ts\nDA:1,1\nend_of_record\n' > "$BATS_TEST_TMPDIR/h.info"
  python3 "$T/lcov.py" "$BATS_TEST_TMPDIR/h.info" --out "$O"
  [ ! -e "$O.tmp" ]
  python3 "$T/check.py" "$O"
  [ "$(q '.project.groups[0].files[0].path')" = 'src/<img src=x onerror=alert(1)>.ts' ]
}

@test "groups.py: each language's middle level, with a directory fallback" {
  b="$BATS_TEST_TMPDIR/sut"
  mkdir -p "$b/src/app/core" "$b/svc/Api" "$b/lib/Util" "$b/cmd/tool" "$b/misc" "$b/java/x"
  : > "$b/svc/Api/Api.csproj"
  printf 'namespace Acme.Util\n{\n}\n' > "$b/lib/Util/Strings.cs"
  printf 'package com.acme.x;\nclass A {}\n' > "$b/java/x/A.java"
  run python3 - "$T" "$b" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import groups
r = groups.Reader(sys.argv[2])
for p in ["src/app/core/models.py", "top.py", "svc/Api/Controllers/Home.cs", "lib/Util/Strings.cs",
          "java/x/A.java", "src/main/java/org/z/B.java", "cmd/tool/main.go", "misc/run.sh", "README"]:
    print(p, *groups.group_of(p, r))
PY
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"src/app/core/models.py python app.core package"* ]]
  [[ $output == *"top.py python . directory"* ]]
  [[ $output == *"svc/Api/Controllers/Home.cs csharp Api project"* ]]
  [[ $output == *"lib/Util/Strings.cs csharp Acme.Util namespace"* ]]
  [[ $output == *"java/x/A.java java com.acme.x package"* ]]
  [[ $output == *"src/main/java/org/z/B.java java org.z package"* ]]
  [[ $output == *"cmd/tool/main.go go cmd/tool package"* ]]
  [[ $output == *"misc/run.sh shell misc directory"* ]]
  [[ $output == *"README other . directory"* ]]
}

@test "check.py: a broken document names each problem and exits 1, usage exits 2" {
  conv lcov lcov-partial.info
  jq '.project.groups[0].files[1].totals.lines = [50, 45]
      | .project.groups[0].files[1].lines.hit += [5]
      | del(.project.groups[0].files[0].lang)
      | .project.groups[0].files[2].branches["3"] = {"covered": 3, "total": 2}' "$O" > "$BATS_TEST_TMPDIR/bad.json"
  run python3 "$T/check.py" "$BATS_TEST_TMPDIR/bad.json"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *'$.project.groups[0].files[0]: has no lang'* ]]
  jq 'del(.project.groups[0].files[0].lang) | .kind = "nope"' "$O" > "$BATS_TEST_TMPDIR/bad2.json"
  run python3 "$T/check.py" "$BATS_TEST_TMPDIR/bad2.json"
  [ "$status" -eq 1 ]
  [[ $output == *"kind"* ]]
  jq '.project.groups[0].files[1].lines.hit += [5]' "$O" > "$BATS_TEST_TMPDIR/bad3.json"
  run python3 "$T/check.py" "$BATS_TEST_TMPDIR/bad3.json"
  [ "$status" -eq 1 ]
  [[ $output == *"has lines both hit and missed: [5]"* ]]
  jq '.project.groups[0].files[2].branches["3"] = {"covered": 3, "total": 2}' "$O" > "$BATS_TEST_TMPDIR/bad4.json"
  run python3 "$T/check.py" "$BATS_TEST_TMPDIR/bad4.json"
  [ "$status" -eq 1 ]
  [[ $output == *'branches.3: covers 3 of 2'* ]]
  run python3 "$T/check.py"
  [ "$status" -eq 2 ]
  run python3 "$T/check.py" "$O"
  [ "$status" -eq 0 ]
  [[ $output == *"ok, coverage (lcov): 1 groups, 3 files"* ]]
}

@test "the JaCoCo sample matches what gen.sh builds, when a JDK and the jars are here" {
  command -v javac >/dev/null && [ -f "$HOME/.m2/repository/org/jacoco/org.jacoco.agent/0.8.16/org.jacoco.agent-0.8.16-runtime.jar" ] || skip "needs a JDK and JaCoCo 0.8.16 in ~/.m2"
  bash "$J/gen.sh" "$BATS_TEST_TMPDIR/j" "$BATS_TEST_TMPDIR/j.xml" > /dev/null
  python3 "$T/jacoco.py" "$BATS_TEST_TMPDIR/j.xml" --base "$J" | jq -c '[.project.groups[].files[] | [.path, .totals, .branches]]' > "$BATS_TEST_TMPDIR/a"
  conv jacoco jacoco.xml --base "$J"
  [ "$(cat "$BATS_TEST_TMPDIR/a")" = "$(q '[.project.groups[].files[] | [.path, .totals, .branches]]')" ]
}

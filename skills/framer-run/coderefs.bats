#!/usr/bin/env bats
# Every function name and file:line in a rendered doc opens Explore's code
# view: the function with its real line numbers and the cited lines marked
# (testFramer-1mq.13). coderefs.py makes the links from tree.json's code map,
# explore.py writes the map, and the export's check holds each link to it.

setup() {
  H="$BATS_TEST_DIRNAME"
  R="$BATS_TEST_TMPDIR/run"
  mkdir -p "$R/.framer/viewer/explore" "$R/sut/pkg" "$R/harness/unit"
  # orders.py: total runs 3-9, refund 12-15, a module constant on line 17.
  cat > "$R/.framer/viewer/explore/tree.json" <<'EOF'
{"code": {
  "sut/pkg/orders.py": {"kind": "sut", "lines": 17, "functions": [["total", 3, 9], ["refund", 12, 15]]},
  "sut/pkg/stats.py": {"kind": "sut", "lines": 40, "functions": [["sharpe", 10, 30], ["Calc.mean", 32, 38]]},
  "harness/unit/test_orders.py": {"kind": "harness", "lines": 12, "functions": [["test_total", 5, 9]]}
}}
EOF
  printf 'line\n%.0s' $(seq 1 30) > "$R/sut/CHANGELOG.md"
}

py() { (cd "$H" && python3 -c "$1"); }
link() { py "import coderefs; ix = coderefs.Index.for_run('$R'); print(ix.linkify('''$1''', root='$R'))"; }

@test "coderefs: a file:line, with or without its directory, opens that line in the function's view" {
  run link 'Break planted: sut/pkg/orders.py:5 flipped. See orders.py:12-13.'
  echo "$output"
  [[ $output == *"[sut/pkg/orders.py:5](viewer/index.html#explore/code/sut/pkg/orders.py/L5)"* ]]
  [[ $output == *"[orders.py:12-13](viewer/index.html#explore/code/sut/pkg/orders.py/L12-L13)"* ]]
}

@test "coderefs: a name with its line, a call and a module-qualified name open the function" {
  run link 'stakes lane: sharpe L10, total L5, total(), stats.sharpe and refund.'
  echo "$output"
  [[ $output == *"[sharpe L10](viewer/index.html#explore/code/sut/pkg/stats.py/sharpe)"* ]]
  # A line inside the function marks that line.
  [[ $output == *"[total L5](viewer/index.html#explore/code/sut/pkg/orders.py/L5)"* ]]
  [[ $output == *"[total()](viewer/index.html#explore/code/sut/pkg/orders.py/total)"* ]]
  [[ $output == *"[stats.sharpe](viewer/index.html#explore/code/sut/pkg/stats.py/sharpe)"* ]]
  # A bare word stays text: too many plain words share a function's name.
  [[ $output == *" and refund."* ]]
}

@test "coderefs: a backticked name or file:line links, a code span with neither stays as it was" {
  run link 'Calls `refund` and `harness/unit/test_orders.py:6`, not `rf` or `qty`.'
  echo "$output"
  [[ $output == *'[`refund`](viewer/index.html#explore/code/sut/pkg/orders.py/refund)'* ]]
  [[ $output == *'[`harness/unit/test_orders.py:6`](viewer/index.html#explore/code/harness/unit/test_orders.py/L6)'* ]]
  [[ $output == *'not `rf` or `qty`.'* ]]
}

@test "coderefs: a link to a code file's lines becomes a code view link, and a line past the end stays as it was" {
  run link '[orders.py:3](../sut/pkg/orders.py#L3) [x](../sut/pkg/orders.py#L99) and orders.py:99'
  echo "$output"
  [[ $output == *"[orders.py:3](viewer/index.html#explore/code/sut/pkg/orders.py/L3)"* ]]
  [[ $output == *"[x](../sut/pkg/orders.py#L99)"* ]]
  [[ $output == *"and orders.py:99" ]]
}

@test "coderefs: a file:line in a run file the map lacks links to the file's lines, and headings and fences stay" {
  run link $'## sharpe L10\nSee CHANGELOG.md:4-5 and sut/CHANGELOG.md:9.\n```\nsharpe L10\n```'
  echo "$output"
  [[ $output == *"[CHANGELOG.md:4-5](../sut/CHANGELOG.md#L4-L5)"* ]]
  [[ $output == *"[sut/CHANGELOG.md:9](../sut/CHANGELOG.md#L9)"* ]]
  [[ $output == $'## sharpe L10\n'* ]]
  [[ $output == *$'```\nsharpe L10\n```' ]]
}

@test "coderefs: with no code map the doc is unchanged" {
  rm "$R/.framer/viewer/explore/tree.json"
  run link 'sut/pkg/orders.py:5 and total()'
  [ "$output" = 'sut/pkg/orders.py:5 and total()' ]
}

@test "coderefs: check passes a function, a line range and a whole file, and names what's wrong with the rest" {
  run py "
import coderefs
ix = coderefs.Index.for_run('$R')
for f in ['explore/code/sut/pkg/orders.py/total', 'explore/code/sut/pkg/orders.py/L16-L17',
          'explore/code/sut/pkg/stats.py', 'explore/code/sut/pkg/stats.py/Calc.mean',
          'explore/code/sut/pkg/orders.py/nope', 'explore/code/sut/pkg/orders.py/L18',
          'explore/code/sut/pkg/orders.py/L9-L3', 'explore/code/sut/pkg/gone.py/L1']:
    print(f, '->', ix.check(f))
"
  echo "$output"
  [[ $output == *"orders.py/total -> None"* ]]
  [[ $output == *"orders.py/L16-L17 -> None"* ]]
  [[ $output == *"stats.py -> None"* ]]
  [[ $output == *"stats.py/Calc.mean -> None"* ]]
  [[ $output == *"orders.py/nope -> no function nope in sut/pkg/orders.py"* ]]
  [[ $output == *"orders.py/L18 -> sut/pkg/orders.py has 17 lines, not 18"* ]]
  [[ $output == *"orders.py/L9-L3 -> sut/pkg/orders.py has 17 lines, not 9-3"* ]]
  [[ $output == *"gone.py/L1 -> Explore holds no source for sut/pkg/gone.py"* ]]
}

@test "coderefs: the viewer draws the code view from tree.json's code map, with real line numbers" {
  E="$H/../../templates/framer/viewer/explore.js"
  grep -q 'v === "code") renderCode' "$E"
  grep -q 'D.code' "$E"
  # Each row's number is the file's line number, from the function's first line.
  grep -q 'for (var ln = lo; ln <= hi; ln++)' "$E"
  grep -q 'el("span", "n", ln)' "$E"
  grep -q 'row.classList.add("hit")' "$E"
  grep -q 'See the whole file' "$E"
  grep -q '\.src\.codeview' "$H/../../templates/framer/viewer/explore.css"
}

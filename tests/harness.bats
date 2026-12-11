#!/usr/bin/env bats
# The harness template's runner: harness/run finds layers by path, runs all or
# some of them, writes summary.json and shows the log tail of a failed layer.
# Layers here are small shell scripts, so no test tool is assumed.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  TREE="$BATS_TEST_TMPDIR/tree"
  mkdir -p "$TREE"
  cp -R "$ROOT/templates/harness" "$TREE/harness"
  RUN="$TREE/harness/run"
  unset FRAMER_BEAD HARNESS_TIMEOUT HARNESS_TAIL
}

# Write harness/<layer>/run from stdin and make it executable.
layer() {
  mkdir -p "$TREE/harness/$1"
  { printf '#!/usr/bin/env bash\n'; cat; } > "$TREE/harness/$1/run"
  chmod +x "$TREE/harness/$1/run"
}

summary() { jq -r "$1" "$TREE/harness/results/summary.json"; }

@test "the template holds the runner, its docs and a results ignore" {
  [ -x "$RUN" ]
  [ -f "$TREE/harness/README.md" ]
  grep -qx 'results/' "$TREE/harness/.gitignore"
}

@test "no layers yet: exits 0, says so, writes an empty summary" {
  run "$RUN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no layers"* ]]
  [ "$(summary .result)" = pass ]
  [ "$(summary '.layers | length')" -eq 0 ]
}

@test "a passing layer exits 0 and shows PASS" {
  layer unit <<<'echo all good'
  run "$RUN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"PASS  unit"* ]]
  [ "$(summary '.layers[0].layer')" = unit ]
  [ "$(summary '.layers[0].result')" = pass ]
  grep -q 'all good' "$TREE/harness/results/unit.log"
}

@test "a failing layer exits 1, names the layer and shows its log tail" {
  layer unit <<<'echo fine'
  layer api <<'SH'
for i in $(seq 1 60); do echo "line $i"; done
echo "expected 30, got 0"
exit 3
SH
  run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  api"* ]]
  [[ "$output" == *"exit 3"* ]]
  [[ "$output" == *"expected 30, got 0"* ]]
  [[ "$output" == *"harness/results/api.log"* ]]
  # Only the tail is shown, not the whole log.
  [[ "$output" != *"line 5"$'\n'* ]]
  [ "$(summary .result)" = fail ]
  [ "$(summary '.layers[] | select(.layer=="api") | .exit')" -eq 3 ]
  [ "$(summary '.layers[] | select(.layer=="unit") | .result')" = pass ]
}

@test "every layer runs even after one fails" {
  layer unit <<<'exit 1'
  layer e2e <<<'touch "$HARNESS_RESULTS/e2e-ran"'
  run "$RUN"
  [ "$status" -eq 1 ]
  [ -f "$TREE/harness/results/e2e-ran" ]
}

@test "no arguments runs layers cheapest first: unit, component, api, e2e" {
  for l in e2e api component unit; do
    layer "$l" <<<'echo "$HARNESS_LAYER" >> "$HARNESS_RESULTS/order"'
  done
  run "$RUN"
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$TREE/harness/results/order")" = "unit component api e2e" ]
}

@test "named layers run alone, in the order given" {
  for l in unit api e2e; do
    layer "$l" <<<'echo "$HARNESS_LAYER" >> "$HARNESS_RESULTS/order"'
  done
  run "$RUN" e2e unit
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$TREE/harness/results/order")" = "e2e unit" ]
  [ "$(summary '[.layers[].layer] | join(" ")')" = "e2e unit" ]
}

@test "an unknown layer name exits 2 and lists the layer names" {
  layer unit <<<'true'
  run "$RUN" smoke
  [ "$status" -eq 2 ]
  [[ "$output" == *"smoke"* ]]
  [[ "$output" == *"unit, component, api, e2e"* ]]
}

@test "a known layer that isn't present exits 2 and lists those present" {
  layer unit <<<'true'
  run "$RUN" api
  [ "$status" -eq 2 ]
  [[ "$output" == *"no api layer"* ]]
  [[ "$output" == *"present: unit"* ]]
}

@test "--list prints the layers present, one per line" {
  layer api <<<'true'
  layer unit <<<'true'
  run "$RUN" --list
  [ "$status" -eq 0 ]
  [ "$output" = $'unit\napi' ]
}

@test "works from any directory" {
  layer unit <<<'pwd > "$HARNESS_RESULTS/cwd"'
  mkdir -p "$TREE/sut/deep"
  cd "$TREE/sut/deep"
  run ../../harness/run
  [ "$status" -eq 0 ]
  cd /
  run "$RUN" unit
  [ "$status" -eq 0 ]
  # The layer always starts in its own directory.
  [ "$(cat "$TREE/harness/results/cwd")" = "$(cd "$TREE/harness/unit" && pwd -P)" ]
}

@test "runs when called from zsh" {
  command -v zsh >/dev/null || skip "zsh not installed"
  layer unit <<<'echo ok'
  run zsh -c "cd / && FRAMER_BEAD=framer-z '$RUN' unit"
  [ "$status" -eq 0 ]
  [ "$(summary .bead)" = framer-z ]
}

@test "FRAMER_BEAD defaults to main and reaches the layer with the HARNESS variables" {
  layer unit <<'SH'
env | grep -E '^(FRAMER_BEAD|HARNESS_[A-Z_]+)=' | sort > "$HARNESS_RESULTS/env"
SH
  run "$RUN"
  [ "$status" -eq 0 ]
  env_file="$TREE/harness/results/env"
  grep -qx 'FRAMER_BEAD=main' "$env_file"
  h=$(cd "$TREE/harness" && pwd -P)
  grep -qx "HARNESS_DIR=$h" "$env_file"
  grep -qx "HARNESS_TREE=$(dirname "$h")" "$env_file"
  grep -qx "HARNESS_RESULTS=$h/results" "$env_file"
  grep -qx "HARNESS_LAYER=unit" "$env_file"
  grep -qx "HARNESS_JUNIT=$h/results/unit.xml" "$env_file"
  grep -qE '^HARNESS_RUN_ID=main-[0-9]+-[0-9]+$' "$env_file"
}

@test "FRAMER_BEAD set by the caller names the run" {
  layer unit <<<'echo "$HARNESS_RUN_ID" > "$HARNESS_RESULTS/id"'
  FRAMER_BEAD=framer-api-orders run "$RUN"
  [ "$status" -eq 0 ]
  [ "$(summary .bead)" = framer-api-orders ]
  [[ "$(cat "$TREE/harness/results/id")" == framer-api-orders-* ]]
}

@test "JUnit XML from a layer fills the counts in the summary and the PASS line" {
  layer unit <<'SH'
cat > "$HARNESS_JUNIT" <<'XML'
<?xml version="1.0"?>
<testsuites tests="3"><testsuite name="s" tests="3" failures="0" skipped="1">
<testcase name="a"/><testcase name="b"></testcase>
<testcase name="c"><skipped/></testcase>
</testsuite></testsuites>
XML
SH
  run "$RUN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"3 tests"* ]]
  [ "$(summary '.layers[0].tests')" -eq 3 ]
  [ "$(summary '.layers[0].failures')" -eq 0 ]
  [ "$(summary '.layers[0].skipped')" -eq 1 ]
  [ "$(summary '.layers[0].junit')" = harness/results/unit.xml ]
}

@test "a layer without JUnit XML has null counts" {
  layer unit <<<'true'
  run "$RUN"
  [ "$(summary '.layers[0].tests')" = null ]
  [ "$(summary '.layers[0].junit')" = null ]
}

@test "failures in the JUnit XML fail the layer even when it exits 0" {
  layer unit <<'SH'
printf '<testsuite><testcase name="a"><failure message="boom"/></testcase>\n<testcase name="b"><error/></testcase></testsuite>\n' > "$HARNESS_JUNIT"
SH
  run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  unit"* ]]
  [ "$(summary '.layers[0].failures')" -eq 1 ]
  [ "$(summary '.layers[0].errors')" -eq 1 ]
}

@test "a stale JUnit file from an earlier run is removed before the layer runs" {
  layer unit <<<'true'
  mkdir -p "$TREE/harness/results"
  echo '<testsuite><testcase name="old"><failure/></testcase></testsuite>' > "$TREE/harness/results/unit.xml"
  run "$RUN"
  [ "$status" -eq 0 ]
  [ ! -e "$TREE/harness/results/unit.xml" ]
}

@test "a layer past HARNESS_TIMEOUT is stopped and reported as timeout" {
  command -v timeout >/dev/null || skip "no timeout command"
  layer unit <<<'sleep 30'
  HARNESS_TIMEOUT=1 run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL  unit"*"timeout after 1s"* ]]
  [ "$(summary '.layers[0].result')" = timeout ]
}

@test "a layer run file without the execute bit still runs" {
  layer unit <<<'echo ran > "$HARNESS_RESULTS/ran"'
  chmod -x "$TREE/harness/unit/run"
  run "$RUN"
  [ "$status" -eq 0 ]
  [ -f "$TREE/harness/results/ran" ]
}

@test "support env.sh files export variables to every layer" {
  mkdir -p "$TREE/harness/support/lifecycle" "$TREE/harness/support/auth"
  echo 'export SUT_URL="http://localhost:8000"' > "$TREE/harness/support/lifecycle/env.sh"
  echo 'export SUT_TOKEN="token-for-$FRAMER_BEAD$NOT_SET_ANYWHERE"' > "$TREE/harness/support/auth/env.sh"
  layer api <<<'echo "$SUT_URL $SUT_TOKEN" > "$HARNESS_RESULTS/seen"'
  FRAMER_BEAD=framer-api-x run "$RUN"
  [ "$status" -eq 0 ]
  [ "$(cat "$TREE/harness/results/seen")" = "http://localhost:8000 token-for-framer-api-x" ]
}

@test "a failing support env.sh stops the run with exit 1 and names the file" {
  mkdir -p "$TREE/harness/support/lifecycle"
  echo 'echo "SUT did not answer on 8000" >&2; return 4' > "$TREE/harness/support/lifecycle/env.sh"
  layer unit <<<'touch "$HARNESS_RESULTS/ran"'
  run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"support/lifecycle/env.sh"* ]]
  [[ "$output" == *"SUT did not answer on 8000"* ]]
  [ ! -e "$TREE/harness/results/ran" ]
  [ "$(summary .result)" = fail ]
}

# Recon's stand-up writes .framer/test.env with the settings the SUT needs,
# such as its database host. Layers see them, with FRAMER_TREE set (.88).
@test "the tree's .framer/test.env reaches every layer and env.sh" {
  mkdir -p "$TREE/.framer" "$TREE/harness/support/lifecycle"
  printf 'export PGHOST=127.0.0.1\nexport TOOLS="$FRAMER_TREE/bin"\n' > "$TREE/.framer/test.env"
  echo 'export SEEN_IN_ENV="$PGHOST"' > "$TREE/harness/support/lifecycle/env.sh"
  layer unit <<<'echo "$PGHOST $TOOLS $SEEN_IN_ENV" > "$HARNESS_RESULTS/seen"'
  run "$RUN"
  [ "$status" -eq 0 ]
  [ "$(cat "$TREE/harness/results/seen")" = "127.0.0.1 $TREE/bin 127.0.0.1" ]
}

# Postgres restarts empty and takes seconds to accept connections. Run right
# after compose up, all 6 component tests failed on the reset (.88).
@test "the runner waits for each support ready.sh before any layer" {
  mkdir -p "$TREE/harness/support/lifecycle"
  cat > "$TREE/harness/support/lifecycle/ready.sh" <<'SH'
n=$(cat "$HARNESS_RESULTS/tries" 2>/dev/null || echo 0)
echo $((n + 1)) > "$HARNESS_RESULTS/tries"
[ "$n" -ge 2 ]
SH
  layer unit <<<'cp "$HARNESS_RESULTS/tries" "$HARNESS_RESULTS/tries-at-start"'
  run "$RUN"
  [ "$status" -eq 0 ]
  [ "$(cat "$TREE/harness/results/tries-at-start")" -eq 3 ]
}

@test "a service never ready stops the run with exit 1 and names ready.sh" {
  mkdir -p "$TREE/harness/support/lifecycle"
  echo 'echo "no response on 5432" >&2; exit 2' > "$TREE/harness/support/lifecycle/ready.sh"
  layer unit <<<'touch "$HARNESS_RESULTS/ran"'
  HARNESS_READY_TIMEOUT=2 run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"support/lifecycle/ready.sh"* ]]
  [[ "$output" == *"no response on 5432"* ]]
  [ ! -e "$TREE/harness/results/ran" ]
  [ "$(summary .result)" = fail ]
  [[ "$(summary .error)" == *"ready.sh"* ]]
}

@test "-v streams layer output while it runs" {
  layer unit <<<'echo streamed-line'
  run "$RUN" -v
  [ "$status" -eq 0 ]
  [[ "$output" == *"streamed-line"* ]]
  run "$RUN"
  [[ "$output" != *"streamed-line"* ]]
}

@test "-h prints usage" {
  run "$RUN" -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"usage: harness/run"* ]]
}

@test "results are ignored by git and the rest of harness/ is not" {
  git -C "$TREE" init -q
  layer unit <<<'true'
  "$RUN"
  git -C "$TREE" check-ignore -q harness/results/summary.json
  ! git -C "$TREE" check-ignore -q harness/run
  ! git -C "$TREE" check-ignore -q harness/unit/run
}

@test "two trees run at once without touching each other's results" {
  other="$BATS_TEST_TMPDIR/other"
  mkdir -p "$other"
  cp -R "$ROOT/templates/harness" "$other/harness"
  for t in "$TREE" "$other"; do
    mkdir -p "$t/harness/unit"
    printf '#!/usr/bin/env bash\nsleep 1\necho "$HARNESS_RUN_ID" > "$HARNESS_RESULTS/id"\n' > "$t/harness/unit/run"
    chmod +x "$t/harness/unit/run"
  done
  FRAMER_BEAD=framer-unit-a "$TREE/harness/run" > "$BATS_TEST_TMPDIR/a.out" &
  FRAMER_BEAD=framer-unit-b "$other/harness/run" > "$BATS_TEST_TMPDIR/b.out" &
  wait
  [ "$(summary .bead)" = framer-unit-a ]
  [ "$(jq -r .bead "$other/harness/results/summary.json")" = framer-unit-b ]
  [[ "$(cat "$TREE/harness/results/id")" == framer-unit-a-* ]]
  [[ "$(cat "$other/harness/results/id")" == framer-unit-b-* ]]
}

# devbox run -c starts the tool in the tree root, not in the layer dir, so a
# runner that passes "." collects the whole tree, sut/tests included (.82).
@test "the README's sample runner passes its layer dir, not ." {
  line=$(grep -E '^exec devbox run -c' "$TREE/harness/README.md")
  [[ $line == *'"$HARNESS_DIR/$HARNESS_LAYER"' ]]
  grep -q 'starts the tool in the tree root' "$TREE/harness/README.md"
}

# Recon's stand-up can still hold the SUT's usual port at wrap, so a
# capability that starts the SUT on a fixed port fails on main (.92).
# harness/run --free-port gives a port nothing listens on.
listen() {
  python3 -c 'import socket,sys,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0)); s.listen(1); print(s.getsockname()[1], flush=True); time.sleep(int(sys.argv[1]))' "$1" &
}

@test "--free-port prints a port nothing listens on, skipping a held one" {
  command -v python3 >/dev/null || skip "python3 not found"
  listen 20 > "$BATS_TEST_TMPDIR/port"
  for _ in $(seq 50); do [ -s "$BATS_TEST_TMPDIR/port" ] && break; sleep 0.1; done
  held=$(cat "$BATS_TEST_TMPDIR/port")
  run "$RUN" --free-port "$held"
  kill %1 2>/dev/null || true
  [ "$status" -eq 0 ]
  [[ $output =~ ^[0-9]+$ ]]
  [ "$output" -gt "$held" ]
}

@test "--free-port with no start picks a port in 20000 to 59999, and runs no layer" {
  layer unit <<<'echo ran > "$HARNESS_RESULTS/ran"'
  run "$RUN" --free-port
  [ "$status" -eq 0 ]
  [ "$output" -ge 20000 ] && [ "$output" -le 59999 ]
  [ ! -e "$TREE/harness/results/ran" ]
  run "$RUN" --free-port nope
  [ "$status" -eq 2 ]
}

@test "the README tells capabilities to take ports from --free-port, not fixed or offset ports" {
  grep -q 'harness/run --free-port' "$TREE/harness/README.md"
  grep -q 'FRAMER_PORT_OFFSET' "$TREE/harness/README.md"
}

@test "a port picked in env.sh reaches the layer and a child that sources env.sh again" {
  mkdir -p "$TREE/harness/support/lifecycle"
  sed -n '/^# harness\/support\/lifecycle\/env.sh: a port/,/^```/p' "$TREE/harness/README.md" | sed '$d' > "$TREE/harness/support/lifecycle/env.sh"
  grep -q free-port "$TREE/harness/support/lifecycle/env.sh"
  layer unit <<'EOS'
echo "layer $SUT_PORT" > "$HARNESS_RESULTS/port"
bash -c ". '$HARNESS_DIR/support/lifecycle/env.sh'; echo child \$SUT_PORT" >> "$HARNESS_RESULTS/port"
EOS
  run "$RUN"
  [ "$status" -eq 0 ]
  p=$(sed -n 's/^layer //p' "$TREE/harness/results/port")
  [[ $p =~ ^[0-9]+$ ]]
  [ "$(sed -n 's/^child //p' "$TREE/harness/results/port")" = "$p" ]
}

# testFramer-own.111: a layer that runs SUT tests skips the slow ones and
# the ones Frank deselected, the way sut-env.sh does in recon. The lists
# live in the root's .framer/, untracked, so a worktree reads the root's.
@test "deselect: a layer gets the root's slow and deselect lists, even in a worktree" {
  git -C "$TREE" init -q
  git -C "$TREE" add harness
  git -C "$TREE" -c user.name=t -c user.email=t@t commit -qm harness
  mkdir -p "$TREE/.framer"
  echo tests/a.py::test_picked > "$TREE/.framer/deselect.txt"
  echo tests/big.py::test_build > "$TREE/.framer/slow.txt"
  git -C "$TREE" worktree add -q "$TREE/.framer/wt/b1" -b b1
  layer unit <<<'echo "ADDOPTS=$PYTEST_ADDOPTS SLOW=$FRAMER_SLOW DESELECT=$FRAMER_DESELECT"'
  cp -R "$TREE/harness/unit" "$TREE/.framer/wt/b1/harness/"
  for tree in "$TREE" "$TREE/.framer/wt/b1"; do
    PYTEST_ADDOPTS=-q run "$tree/harness/run"
    [ "$status" -eq 0 ]
    grep -qx "ADDOPTS=-q --deselect=tests/a.py::test_picked --deselect=tests/big.py::test_build SLOW=$TREE/.framer/slow.txt DESELECT=$TREE/.framer/deselect.txt" "$tree/harness/results/unit.log"
  done
}

@test "deselect: with no lists the layer's options are left alone" {
  layer unit <<<'echo "ADDOPTS=${PYTEST_ADDOPTS-unset} SLOW=${FRAMER_SLOW-unset}"'
  run env -u PYTEST_ADDOPTS "$RUN"
  [ "$status" -eq 0 ]
  grep -qx "ADDOPTS=unset SLOW=unset" "$TREE/harness/results/unit.log"
}

# A Python SUT installed editable into one shared venv at the tree root, the
# way devbox and uv leave it: deps from the venv, the code from main's sut/.
# $1 is the install style: pth (a path in a .pth file, as uv, hatchling and
# a src layout do) or finder (setuptools' meta path finder for a flat
# layout). $2 is the layout: flat or src. The e2e layer runs the console
# script as a subprocess, and the component layer imports the package.
pysut() {
  local style=$1 lay=${2:-flat} pkgroot=$TREE/sut
  [[ $lay == src ]] && pkgroot=$TREE/sut/src
  mkdir -p "$pkgroot/pkg"
  printf '[project]\nname = "pkg"\n[project.scripts]\npkgcli = "pkg:main"\n' > "$TREE/sut/pyproject.toml"
  printf 'def total():\n    return 30\n\n\ndef main():\n    print(total())\n' > "$pkgroot/pkg/__init__.py"
  python3 -m venv --without-pip "$TREE/.venv"
  local site
  site=$(echo "$TREE"/.venv/lib/python3*/site-packages)
  if [[ $style == pth ]]; then
    echo "$pkgroot" > "$site/_pkg.pth"
  else
    cat > "$site/__editable___pkg_finder.py" <<PY
import importlib.util, sys
MAPPING = {"pkg": "$pkgroot/pkg"}
class Finder:
    @classmethod
    def find_spec(cls, name, path=None, target=None):
        if name in MAPPING:
            return importlib.util.spec_from_file_location(name, MAPPING[name] + "/__init__.py",
                                                          submodule_search_locations=[MAPPING[name]])
        return None
def install():
    sys.meta_path.append(Finder)
PY
    echo "import __editable___pkg_finder; __editable___pkg_finder.install()" > "$site/__editable__.pkg.pth"
  fi
  printf '#!%s\nimport sys\nfrom pkg import main\nsys.exit(main())\n' "$TREE/.venv/bin/python" > "$TREE/.venv/bin/pkgcli"
  chmod +x "$TREE/.venv/bin/pkgcli"
  echo '.venv/' > "$TREE/.gitignore"
  echo '.framer/' >> "$TREE/.gitignore"
  layer e2e <<<'out=$(PATH="$FRAMER_ROOT/.venv/bin:$PATH" pkgcli); echo "cli printed $out"; [ "$out" = 30 ]'
  layer component <<<'"$FRAMER_ROOT/.venv/bin/python" -c "import pkg; print(pkg.__file__); assert pkg.total() == 30"'
  git -C "$TREE" init -q
  git -C "$TREE" add -A
  git -C "$TREE" -c user.name=t -c user.email=t@t commit -qm sut
  git -C "$TREE" worktree add -q "$TREE/.framer/wt/b1" -b b1
  WT=$TREE/.framer/wt/b1
}

# Break total() in the worktree's sut/ only.
wt_break() {
  local f
  f=$(find "$WT/sut" -name __init__.py -path '*/pkg/*')
  sed -i 's/return 30/return 0/' "$f"
}

@test "tree SUT: a break in a worktree's sut/ turns its e2e and component layers red, through a shared venv's .pth install" {
  pysut pth
  run "$WT/harness/run"
  [ "$status" -eq 0 ]
  wt_break
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL  component"* ]]
  [[ $output == *"FAIL  e2e"* ]]
  grep -q "cli printed 0" "$WT/harness/results/e2e.log"
  grep -q "$WT/sut/pkg/__init__.py" "$WT/harness/results/component.log"
  # main still imports its own sut/ and passes.
  run "$RUN"
  [ "$status" -eq 0 ]
}

@test "tree SUT: the same through setuptools' editable finder" {
  pysut finder
  wt_break
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  grep -q "cli printed 0" "$WT/harness/results/e2e.log"
}

@test "tree SUT: a src layout puts sut/src first" {
  pysut pth src
  wt_break
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  grep -q "$WT/sut/src/pkg/__init__.py" "$WT/harness/results/component.log"
}

@test "tree SUT: the tree's sut/ stays ahead of a PYTHONPATH an env.sh points at main" {
  pysut pth
  mkdir -p "$WT/harness/support/cli"
  echo 'export PYTHONPATH="$FRAMER_ROOT/sut${PYTHONPATH:+:$PYTHONPATH}"' > "$WT/harness/support/cli/env.sh"
  wt_break
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  grep -q "cli printed 0" "$WT/harness/results/e2e.log"
}

@test "tree SUT: FRAMER_SUT and FRAMER_ROOT name the tree's sut/ and the main checkout, and a non-Python SUT's PYTHONPATH is left alone" {
  mkdir -p "$TREE/sut"
  echo 'module x' > "$TREE/sut/go.mod"
  git -C "$TREE" init -q
  git -C "$TREE" add -A
  git -C "$TREE" -c user.name=t -c user.email=t@t commit -qm sut
  git -C "$TREE" worktree add -q "$TREE/.framer/wt/b1" -b b1
  layer unit <<<'echo "SUT=$FRAMER_SUT ROOT=$FRAMER_ROOT PP=${PYTHONPATH-unset}"'
  cp -R "$TREE/harness/unit" "$TREE/.framer/wt/b1/harness/"
  run env -u PYTHONPATH "$TREE/.framer/wt/b1/harness/run"
  [ "$status" -eq 0 ]
  grep -qx "SUT=$TREE/.framer/wt/b1/sut ROOT=$TREE PP=unset" "$TREE/.framer/wt/b1/harness/results/unit.log"
}

@test "the README tells layers that the tree's SUT comes first and the venv is shared" {
  grep -q 'FRAMER_SUT' "$TREE/harness/README.md"
  grep -q 'FRAMER_ROOT' "$TREE/harness/README.md"
  grep -qi 'PYTHONPATH' "$TREE/harness/README.md"
}

@test "tree SUT: a same-size break with the old mtime still runs, since no stale .pyc survives" {
  pysut pth
  f=$WT/sut/pkg/__init__.py
  PYTHONPATH=$WT/sut "$TREE/.venv/bin/python" -c 'import pkg'
  ls "$WT/sut/pkg/__pycache__/"*.pyc
  cp -p "$f" "$BATS_TEST_TMPDIR/orig"
  sed -i 's/return 30/return 31/' "$f"
  touch -r "$BATS_TEST_TMPDIR/orig" "$f"
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  grep -q "cli printed 31" "$WT/harness/results/e2e.log"
  # and the run itself leaves no cache behind to go stale.
  [ -z "$(find "$WT/sut" -name '*.pyc')" ]
}

# testFramer-6w8.22: in smoke run cc-smoke-1 the e2e runner installed
# fast-check from harness/package.json for itself, and a copy that ran the
# tests with plain node failed every import. harness/run now installs each
# harness package.json through the rig's js-deps.sh, so every layer's node
# finds the packages, in main and in a worktree. A worktree's sut/ has no
# node_modules, so the SUT's own deps come from main's.
jsharness() {
  command -v node >/dev/null && command -v npm >/dev/null || skip "needs node and npm"
  export npm_config_offline=true npm_config_cache="$BATS_TEST_TMPDIR/npm-cache" npm_config_userconfig=/dev/null \
    npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
  unset NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS FRAMER_NPM
  local p=$BATS_TEST_TMPDIR/pkgs/fakeprop
  mkdir -p "$p" "$TREE/.claude/skills/framer-recon" "$TREE/sut/node_modules/sutdep" "$TREE/harness/e2e"
  cp "$ROOT/skills/framer-recon/js-deps.sh" "$ROOT/skills/framer-recon/js-deps.mjs" "$TREE/.claude/skills/framer-recon/"
  printf '{"name": "fakeprop", "version": "1.0.0", "type": "module", "main": "index.js"}\n' > "$p/package.json"
  printf 'export const prop = () => "held";\n' > "$p/index.js"
  printf '{"name": "sut", "version": "1.0.0", "type": "module"}\n' > "$TREE/sut/package.json"
  printf 'import two from "sutdep";\nexport const add = (a) => a + two;\n' > "$TREE/sut/index.js"
  printf '{"name": "sutdep", "version": "1.0.0", "main": "index.js"}\n' > "$TREE/sut/node_modules/sutdep/package.json"
  printf 'module.exports = 2;\n' > "$TREE/sut/node_modules/sutdep/index.js"
  printf '{"name": "harness", "private": true, "devDependencies": {"fakeprop": "file:%s"}}\n' "$p" > "$TREE/harness/package.json"
  printf "import test from 'node:test';\nimport assert from 'node:assert/strict';\nimport { prop } from 'fakeprop';\nimport { add } from '../../sut/index.js';\n\ntest('prop holds', () => {\n  assert.equal(prop(), 'held');\n  assert.equal(add(1), 3);\n});\n" > "$TREE/harness/e2e/prop.test.mjs"
  layer e2e <<<'node --test "$HARNESS_DIR/e2e/prop.test.mjs"'
  printf 'node_modules/\n.framer/\n' > "$TREE/.gitignore"
  git -C "$TREE" init -q
  git -C "$TREE" add -A
  git -C "$TREE" -c user.name=t -c user.email=t@t commit -qm js
  git -C "$TREE" worktree add -q "$TREE/.framer/wt/b1" -b b1
  WT=$TREE/.framer/wt/b1
}

@test "js deps: harness/run installs harness/package.json's packages, and a layer's node finds them, in main and in a worktree" {
  jsharness
  [ ! -e "$WT/sut/node_modules" ]
  for tree in "$TREE" "$WT"; do
    run "$tree/harness/run"
    [ "$status" -eq 0 ]
    [[ $output == *"PASS  e2e"* ]]
    [ -d "$tree/harness/results/deps/node_modules/fakeprop" ]
  done
  # A break in the worktree's sut/ reaches its test, so main's deps came without main's code.
  sed -i 's/a + two/a - two/' "$WT/sut/index.js"
  run "$WT/harness/run"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL  e2e"* ]]
}

@test "js deps: an install that fails is named, and the layers still run" {
  jsharness
  FRAMER_NPM=false run "$RUN"
  [ "$status" -eq 1 ]
  [[ $output == *"harness: couldn't install harness/package.json with npm install, exit 1, so a layer that needs it fails. See harness/results/js-deps.log"* ]]
  [[ $output == *"FAIL  e2e"* ]]
  grep -q "Cannot find package 'fakeprop'" "$TREE/harness/results/e2e.log"
}

# Smoke run py-smoke-2 (humanize): the gate's kill check ran the layers in a
# tree with no harness packages, so every test that imports hypothesis never
# ran. harness/run installs them through the run's install-deps verb.
@test "a Python harness's requirements install through the install-deps verb before the layers, and only then" {
  layer unit <<< 'echo unit ran'
  mkdir -p "$TREE/.framer/scripts"
  printf '#!/usr/bin/env bash\necho "$@" >> "%s/calls"\n' "$BATS_TEST_TMPDIR" > "$TREE/.framer/scripts/install-deps"
  chmod +x "$TREE/.framer/scripts/install-deps"
  printf 'verb: install-deps\nstatus: present\n' > "$TREE/.framer/scripts/install-deps.manifest"
  # No requirements file: no install.
  run "$RUN" unit
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/calls" ]
  echo 'hypothesis==6.0' > "$TREE/harness/unit/requirements.txt"
  run "$RUN" unit
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/calls")" = "$TREE --harness --out $TREE/harness/results/install-deps" ]
  # A verb written missing installs nothing.
  rm "$BATS_TEST_TMPDIR/calls"
  printf 'verb: install-deps\nstatus: missing\nwhy: x\n' > "$TREE/.framer/scripts/install-deps.manifest"
  run "$RUN" unit
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/calls" ]
}

@test "a failed harness install says where its log is, and the layers still run" {
  layer unit <<< 'echo unit ran'
  mkdir -p "$TREE/.framer/scripts"
  printf '#!/usr/bin/env bash\necho "no wheel"\nexit 1\n' > "$TREE/.framer/scripts/install-deps"
  chmod +x "$TREE/.framer/scripts/install-deps"
  printf 'verb: install-deps\nstatus: present\n' > "$TREE/.framer/scripts/install-deps.manifest"
  echo 'hypothesis==6.0' > "$TREE/harness/requirements.txt"
  run "$RUN" unit
  [ "$status" -eq 0 ]
  [[ $output == *"install-deps --harness failed"*"harness/results/install-deps.log"* ]]
  grep -q 'no wheel' "$TREE/harness/results/install-deps.log"
}

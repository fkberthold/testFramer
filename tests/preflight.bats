#!/usr/bin/env bats
# Preflight report: one line per check, a failed required check fails the run,
# and low RAM only warns. Every check points at a fake, so a pass or fail here
# never depends on the state of the machine running the tests.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SCRIPT="$ROOT/preflight.sh"
  load helpers
  isolate_home
  FAKE="$BATS_TEST_TMPDIR/fake"
  mkdir -p "$FAKE"
  healthy_machine
}

# Write an executable fake command to $FAKE/<name> from stdin.
fake() {
  { printf '#!/usr/bin/env bash\n'; cat; } > "$FAKE/$1"
  chmod +x "$FAKE/$1"
}

# A machine where every check passes, built only from fakes and temp files.
healthy_machine() {
  printf 'MemTotal:       8000000 kB\nMemAvailable:   6000000 kB\n' > "$FAKE/meminfo"
  export PREFLIGHT_MEMINFO="$FAKE/meminfo"
  export PREFLIGHT_MIN_DISK_GB=0

  # curl answers file:// URLs, so endpoints need no server or network.
  touch "$FAKE/endpoint"
  export PREFLIGHT_ENDPOINTS="github|file://$FAKE/endpoint|fail
docker hub|file://$FAKE/endpoint|fail"

  fake docker <<'EOF'
case $1 in
  info) echo 29.0.0 ;;
  run) echo "Hello from Docker!" ;;
esac
EOF
  fake claude <<'EOF'
case $1 in
  --version) echo "2.1.0 (Claude Code)" ;;
  auth) printf '{\n  "loggedIn": true,\n  "authMethod": "claude.ai",\n  "loginExpiresAt": "2026-12-01T13:31:43.218Z"\n}\n' ;;
esac
EOF
  echo 'echo 0.17.2' | fake devbox
  echo 'echo "bd version 1.3.0 (f45b249ce)"' | fake bd
  echo 'echo "git version 2.54.0"' | fake git
  export PREFLIGHT_DOCKER="$FAKE/docker" PREFLIGHT_CLAUDE="$FAKE/claude" \
    PREFLIGHT_DEVBOX="$FAKE/devbox" PREFLIGHT_BD="$FAKE/bd" PREFLIGHT_GIT="$FAKE/git"
}

# The line a check printed, found by its name column.
line_for() {
  printf '%s\n' "$output" | grep -E "^(pass|warn|fail) +$1  "
}

@test "a healthy machine passes the fast checks and exits 0" {
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  for name in ram disk docker "net github" "net docker hub" claude "claude login" devbox bd git; do
    line_for "$name" | grep -q '^pass'
  done
}

@test "each check prints one line with its number or version" {
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$(printf '%s\n' "$output" | grep -cE '^(pass|warn|fail) ')" -eq 10 ]
  line_for ram | grep -q '5859 MB available'
  line_for docker | grep -q 'daemon 29.0.0'
  line_for "claude login" | grep -q 'claude.ai'
  line_for bd | grep -q '1.3.0'
  [[ "$output" == *"10 passed, 0 warnings, 0 failed"* ]]
}

@test "fast is the default mode" {
  run "$SCRIPT" "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"preflight fast:"* ]]
}

@test "a stopped Docker daemon is a failure with the reason" {
  command -v docker >/dev/null || skip "no docker CLI to point at a dead socket"
  # The real docker CLI, aimed at a socket nothing listens on.
  unset PREFLIGHT_DOCKER
  export DOCKER_HOST="unix://$BATS_TEST_TMPDIR/no-daemon.sock"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for docker | grep -q '^fail'
  line_for docker | grep -q 'no-daemon.sock'
}

@test "a missing docker CLI is a failure" {
  export PREFLIGHT_DOCKER="$BATS_TEST_TMPDIR/nowhere/docker"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for docker | grep -q '^fail.*not found'
}

@test "low RAM is a warning with the number and doesn't fail the run" {
  printf 'MemTotal:       8000000 kB\nMemAvailable:   1048576 kB\n' > "$FAKE/meminfo"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  line_for ram | grep -q '^warn.*1024 MB available, under 4096 MB'
  [[ "$output" == *"1 warning"* ]]
}

@test "the RAM threshold can be set" {
  export PREFLIGHT_MIN_RAM_MB=8000
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  line_for ram | grep -q '^warn.*under 8000 MB'
}

@test "a stopped Docker daemon and low RAM are both reported in one run" {
  printf 'MemTotal:       8000000 kB\nMemAvailable:   1048576 kB\n' > "$FAKE/meminfo"
  fake docker <<'EOF'
echo "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?" >&2
exit 1
EOF
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for ram | grep -q '^warn.*1024 MB'
  line_for docker | grep -q '^fail.*Is the docker daemon running'
  [[ "$output" == *"1 warning, 1 failed"* ]]
}

@test "low disk is a failure with the number" {
  export PREFLIGHT_MIN_DISK_GB=999999
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for disk | grep -qE '^fail.* GB free at .*, under 999999 GB'
}

# testFramer-own.211: run 11's VM was at 95% disk. Preflight warns under
# a threshold and refuses under the floor, naming the biggest old working
# repos beside the new one, so Frank knows what framer clean can remove.
old_repos() {
  local d
  for d in big mid small; do mkdir -p "$BATS_TEST_TMPDIR/repos/$d/.framer"; touch "$BATS_TEST_TMPDIR/repos/$d/.framer/sut.env"; done
  mkdir -p "$BATS_TEST_TMPDIR/repos/notes"
  head -c 5000000 /dev/zero > "$BATS_TEST_TMPDIR/repos/big/blob"
  head -c 2000000 /dev/zero > "$BATS_TEST_TMPDIR/repos/mid/blob"
  head -c 9000000 /dev/zero > "$BATS_TEST_TMPDIR/repos/notes/blob"
}

@test "disk under the warning threshold warns, names the biggest old working repos, and passes" {
  old_repos
  export PREFLIGHT_WARN_DISK_GB=999999
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR/repos/new"
  [ "$status" -eq 0 ]
  line_for disk | grep -qE '^warn.* GB free at .*, under 999999 GB\. Biggest old working repos: big [0-9.]+ MB, mid [0-9.]+ MB, small [0-9.]+ [KM]B\. framer clean lists and removes them$'
}

@test "disk under the floor refuses and names the biggest old working repos" {
  old_repos
  export PREFLIGHT_MIN_DISK_GB=999999
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR/repos/new"
  [ "$status" -eq 1 ]
  line_for disk | grep -qE '^fail.*under 999999 GB\. Biggest old working repos: big '
  line_for disk | grep -vq notes
}

@test "the warning threshold defaults to twice the floor" {
  export PREFLIGHT_MIN_DISK_GB=500000
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  line_for disk | grep -qE '^fail.*under 500000 GB'
  export PREFLIGHT_MIN_DISK_GB=0
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  line_for disk | grep -q '^pass'
}

@test "disk is checked where a missing working dir would be created" {
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR/not/yet/made"
  [ "$status" -eq 0 ]
  line_for disk | grep -q "free at $BATS_TEST_TMPDIR\$"
}

@test "an unreachable required endpoint is a failure naming it" {
  # Port 1 on loopback has no listener, so curl's connect is refused.
  export PREFLIGHT_ENDPOINTS="github|http://127.0.0.1:1/|fail"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for "net github" | grep -q "^fail.*can't connect"
}

@test "an unreachable optional endpoint is a warning" {
  export PREFLIGHT_ENDPOINTS="pypi|http://127.0.0.1:1/|warn"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  line_for "net pypi" | grep -q '^warn'
}

@test "the default endpoints cover GitHub and Docker Hub, and full adds more" {
  unset PREFLIGHT_ENDPOINTS
  source "$ROOT/lib/preflight.sh"
  fast=$(preflight_endpoints fast)
  full=$(preflight_endpoints full)
  [[ "$fast" == *"https://github.com"* ]]
  [[ "$fast" == *"docker.io"* ]]
  [[ "$fast" != *"|warn"* ]]
  [ "$(wc -l <<<"$full")" -gt "$(wc -l <<<"$fast")" ]
  while IFS= read -r line; do [[ "$full" == *"$line"* ]]; done <<<"$fast"
}

@test "claude missing is a failure for install and login" {
  export PREFLIGHT_CLAUDE="$BATS_TEST_TMPDIR/nowhere/claude"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for claude | grep -q '^fail.*not found'
  line_for "claude login" | grep -q '^fail'
}

@test "claude logged out is a failure that says how to log in" {
  fake claude <<'EOF'
case $1 in
  --version) echo "2.1.0 (Claude Code)" ;;
  auth) printf '{\n  "loggedIn": false,\n  "authMethod": "none"\n}\n'; exit 1 ;;
esac
EOF
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for claude | grep -q '^pass'
  line_for "claude login" | grep -q '^fail.*claude auth login'
}

@test "the real claude CLI with no stored login is reported logged out" {
  command -v claude >/dev/null || skip "claude isn't installed here"
  unset PREFLIGHT_CLAUDE
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/claude-config"
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for "claude login" | grep -q '^fail.*not logged in'
}

@test "a missing devbox, bd or git is a failure" {
  for tool in devbox bd git; do
    var="PREFLIGHT_${tool^^}"
    export "$var=$BATS_TEST_TMPDIR/nowhere/$tool"
    run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
    [ "$status" -eq 1 ]
    line_for "$tool" | grep -q '^fail.*not found'
    export "$var=$FAKE/$tool"
  done
}

@test "a hung check times out and fast mode still ends under 10 seconds" {
  echo 'sleep 30' | fake docker
  echo 'sleep 30' | fake devbox
  start=$SECONDS
  run "$SCRIPT" --fast "$BATS_TEST_TMPDIR"
  [ $((SECONDS - start)) -lt 10 ]
  [ "$status" -eq 1 ]
  line_for docker | grep -q '^fail.*no answer in 5 s'
  line_for devbox | grep -q '^fail.*no answer in 5 s'
}

@test "full mode adds a container run" {
  run "$SCRIPT" --full "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  line_for "docker run" | grep -q '^pass.*hello-world'
  [[ "$output" == *"preflight full:"* ]]
}

@test "full mode fails when a container won't run" {
  fake docker <<'EOF'
case $1 in
  info) echo 29.0.0 ;;
  run) echo "docker: Error response from daemon: no space left on device." >&2; exit 125 ;;
esac
EOF
  run "$SCRIPT" --full "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for "docker run" | grep -q '^fail.*no space left on device'
}

@test "an unknown flag prints usage and exits 2" {
  run "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: preflight.sh"* ]]
}

@test "run_preflight works sourced under strict mode and leaves the caller's EXIT trap alone" {
  # The same shell options setup_framer.sh sets before it sources lib files.
  run bash -c "
    set -euo pipefail
    trap 'echo caller trap ran' EXIT
    source '$ROOT/lib/preflight.sh'
    run_preflight fast '$BATS_TEST_TMPDIR' >/dev/null
  "
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "caller trap ran" ]
}

# The pre-departure checks (testFramer-6w8.18): event mode runs full plus a
# real claude call, the gh login, the VM and the last prewarm's gaps.
event_machine() {
  fake claude <<'EOF2'
case $1 in
  --version) echo "2.1.0 (Claude Code)" ;;
  auth) printf '{\n  "loggedIn": true,\n  "authMethod": "claude.ai"\n}\n' ;;
  -p) printf "Warning: this sign-in ends soon.\nok\n" ;;
esac
EOF2
  fake gh <<'EOF2'
echo "github.com"
echo "  ✓ Logged in to github.com account someone (keyring)"
EOF2
  fake framer <<'EOF2'
[ "$1" = status ] || exit 2
printf 'VM: up, pid 1\nClaude: Login method: Claude account\nmemory: 1 of 40109 MB used\ndisk: 32G used, 43G free\n'
EOF2
  printf '== devbox\nok\n' > "$FAKE/prewarm.log"
  export PREFLIGHT_GH="$FAKE/gh" PREFLIGHT_FRAMER="$FAKE/framer" PREWARM_LOG="$FAKE/prewarm.log"
}

@test "event mode adds a claude call, gh, the VM and prewarm, and passes on a ready machine" {
  event_machine
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"preflight event:"* ]]
  line_for "claude call" | grep -q "^pass.*answered: ok$"
  line_for "gh login" | grep -q '^pass.*someone'
  line_for vm | grep -q '^pass.*43G free'
  line_for prewarm | grep -q '^pass'
  line_for "docker run" | grep -q '^pass'
}

@test "event mode fails when claude can't answer a prompt" {
  event_machine
  fake claude <<'EOF2'
case $1 in
  --version) echo "2.1.0 (Claude Code)" ;;
  auth) printf '{\n  "loggedIn": true,\n  "authMethod": "claude.ai"\n}\n' ;;
  -p) echo "API Error: 429 rate limited" >&2; exit 1 ;;
esac
EOF2
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for "claude call" | grep -q '^fail.*429'
}

@test "event mode only warns without a gh login, since history then skips GitHub" {
  event_machine
  fake gh <<'EOF2'
echo "You are not logged into any GitHub hosts. To log in, run: gh auth login" >&2; exit 1
EOF2
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  line_for "gh login" | grep -q '^warn.*gh auth login'
}

@test "event mode fails when the VM is down or Claude isn't signed in there" {
  event_machine
  fake framer <<'EOF2'
echo "VM: down"
EOF2
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for vm | grep -q '^fail.*framer up'
  fake framer <<'EOF2'
printf 'VM: up, pid 1\nClaude: not signed in\ndisk: 32G used, 43G free\n'
EOF2
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for vm | grep -q '^fail.*framer login'
}

@test "event mode passes a prewarm whose only gap is VS Code, which no run needs" {
  event_machine
  printf '== devbox\nGAP: no VS Code on the host, so the VM has no VS Code server for Remote-SSH\n' > "$FAKE/prewarm.log"
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  line_for prewarm | grep -q '^pass'
}

@test "event mode fails on prewarm gaps and on a missing prewarm log" {
  event_machine
  printf '== devbox\nGAP: npm registry for js sample\n' > "$FAKE/prewarm.log"
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for prewarm | grep -q '^fail.*1 gap.*npm registry'
  rm "$FAKE/prewarm.log"
  run "$SCRIPT" --event "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  line_for prewarm | grep -q '^fail.*prewarm.sh'
}

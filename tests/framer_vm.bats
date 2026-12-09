#!/usr/bin/env bats
# The framer wrapper against the real VM. It boots the VM when it isn't up
# and shuts it down after, so it only runs with FRAMER_VM_TEST=1. When the VM
# won't boot, every test skips. It also runs a busybox container on host
# Docker for the --host side.

bats_require_minimum_version 1.5.0

setup_file() {
  [[ ${FRAMER_VM_TEST:-} == 1 ]] || skip "set FRAMER_VM_TEST=1 to boot the VM"
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export FRAMER="$ROOT/framer"
  if "$FRAMER" status | grep -q '^VM: up'; then
    export BOOTED_HERE=false
  else
    export BOOTED_HERE=true
  fi
  "$FRAMER" up || skip "the VM didn't come up, see vm/state/console.log"
}

teardown_file() {
  if [[ ${BOOTED_HERE:-false} == true ]]; then "$FRAMER" down; fi
}

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  load helpers
  isolate_home
  make_fixture_sut
  # A SUT that serves a page, so port forwarding has something to show.
  mkdir -p "$FIXTURE/www"
  echo "framer fixture page" > "$FIXTURE/www/index.html"
  cat > "$FIXTURE/compose.yaml" <<'YAML'
services:
  web:
    image: busybox:1.37
    command: httpd -f -p 8001 -h /www
    ports: ["8001:8001"]
    volumes: ["./www:/www:ro"]
YAML
  git -C "$FIXTURE" add . && git -C "$FIXTURE" commit -qm "serve a page"
  # With HOME isolated, $HOME/framer-test maps to ~/framer-test in the VM.
  source "$ROOT/lib/vm.sh"
  FRAMER_HOME=$ROOT
  vm_run 'rm -rf framer-test'
  # isolate_home's FRAMER_SKIP_PREFLIGHT doesn't cross SSH, and the VM's
  # preflight fails until Claude is signed in there. This stand-in for ssh
  # sets it in the VM, so setup runs without a login.
  cat > "$BATS_TEST_TMPDIR/vm-ssh" <<SH
#!/usr/bin/env bash
FRAMER_HOME=$(printf %q "$ROOT")
source "\$FRAMER_HOME/lib/vm.sh"
unset FRAMER_VM_SSH
vm_run "export FRAMER_SKIP_PREFLIGHT=1; \$1"
SH
  chmod +x "$BATS_TEST_TMPDIR/vm-ssh"
}

teardown() {
  vm_run 'cd framer-test/vmwork/sut 2>/dev/null && docker compose -p framer-test down -t 1 >/dev/null 2>&1; rm -rf ~/framer-test' || true
  # shellcheck disable=SC2016 # expands in the VM
  vm_run 'f=~/.claude.json p=$HOME/framer-test/vmwork
    if [ -s "$f" ] && jq -e --arg p "$p" ".projects | has(\$p)" "$f" >/dev/null; then
      jq --arg p "$p" "del(.projects[\$p])" "$f" > "$f.t" && mv "$f.t" "$f"
    fi' || true
  if [[ -d $BATS_TEST_TMPDIR/hostwork/sut ]]; then
    (cd "$BATS_TEST_TMPDIR/hostwork/sut" && docker compose -p framer-test down -t 1 >/dev/null 2>&1) || true
  fi
}

in_vm() { vm_run "cd framer-test/vmwork && $1"; }

# framer with the VM's preflight skipped. These tests are about the working
# repo, not the login.
framer_no_preflight() { FRAMER_VM_SSH="$BATS_TEST_TMPDIR/vm-ssh" "$FRAMER" "$@"; }

@test "the fixture builds the same working repo in the VM and on the host" {
  "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE"
  framer_no_preflight "$HOME/framer-test/vmwork" "$FIXTURE"
  host=$BATS_TEST_TMPDIR/hostwork
  [ "$(git -C "$host" rev-parse HEAD:sut)" = "$(in_vm 'git rev-parse HEAD:sut')" ]
  [ "$(git -C "$host" ls-tree -r --name-only HEAD)" = "$(in_vm 'git ls-tree -r --name-only HEAD')" ]
  # The import subject names the SUT's location, which differs by design.
  subjects() { sed 's/^Import SUT from .* at /Import SUT at /'; }
  [ "$(git -C "$host" log --format=%s | subjects)" = "$(in_vm 'git log --format=%s' | subjects)" ]
  [ "$(git -C "$host" tag)" = "$(in_vm 'git tag')" ]
  [ "$(cd "$host" && bd list --json </dev/null | jq length)" = "$(in_vm 'bd list --json </dev/null | jq length')" ]
}

@test "the fixture's page answers at guest port + 10000, or directly with --host" {
  "$FRAMER" --host "$BATS_TEST_TMPDIR/hostwork" "$FIXTURE"
  framer_no_preflight "$HOME/framer-test/vmwork" "$FIXTURE"
  in_vm 'cd sut && docker compose -p framer-test up -d --quiet-pull 2>&1'
  (cd "$BATS_TEST_TMPDIR/hostwork/sut" && docker compose -p framer-test up -d --quiet-pull 2>&1)
  for url in http://127.0.0.1:18001/ http://127.0.0.1:8001/; do
    for _ in $(seq 1 20); do curl -fs "$url" | grep -q "framer fixture page" && break; sleep 0.5; done
    curl -fs "$url" | grep -q "framer fixture page"
  done
}

@test "an SSH-style GitHub SUT clones over https in the VM" {
  run framer_no_preflight "$HOME/framer-test/vmwork" git@github.com:octocat/Hello-World.git
  [ "$status" -eq 0 ]
  in_vm 'test -f sut/README'
}

@test "the VM can't reach a LAN gateway port the host can reach" {
  # Port 53 is in the probe. Guest DNS reaches the host's resolver only
  # through its own fixed name server, never by the gateway's address.
  gw=$(ip -4 route show default | awk '{print $3; exit}')
  port=""
  for p in 53 80 443; do
    if timeout 3 bash -c "exec 3<>/dev/tcp/$gw/$p" 2>/dev/null; then port=$p; break; fi
  done
  [ -n "$port" ] || skip "the host reaches neither port 80 nor 443 on its gateway $gw"
  run vm_run "timeout 5 bash -c 'exec 3<>/dev/tcp/$gw/$port'"
  [ "$status" -ne 0 ]
  vm_run 'curl -fsS -m 10 -o /dev/null https://github.com/'
}

@test "the guest firewall lets a forwarded port through to the host" {
  # Bind eth0, where passt delivers forwarded traffic.
  vm_run 'ip=$(ip -4 -o addr show eth0 | awk "{print \$4}" | cut -d/ -f1)
    mkdir -p ~/framer-test/fw && echo framer-fw-probe > ~/framer-test/fw/index.html
    setsid nohup python3 -m http.server 9090 --bind "$ip" --directory ~/framer-test/fw >/dev/null 2>&1 </dev/null &'
  ok=false
  for _ in $(seq 1 20); do
    if curl -fs http://127.0.0.1:19090/ | grep -q framer-fw-probe; then ok=true; break; fi
    sleep 0.5
  done
  vm_run 'pkill -f "http.server 9090"' || true
  [ "$ok" = true ]
}

@test "the VM resolves names through its fixed name server" {
  run vm_run 'cat /etc/resolv.conf'
  [[ "$output" == *"nameserver 192.0.2.53"* ]]
  vm_run 'getent hosts api.anthropic.com'
  vm_run 'curl -sS -m 10 -o /dev/null https://api.anthropic.com/'
}

@test "--go in the VM records trust for the working dir before Claude starts" {
  # true stands in for Claude, so the run ends when setup does.
  go_ssh=$BATS_TEST_TMPDIR/vm-ssh-go
  sed 's/export FRAMER_SKIP_PREFLIGHT=1;/export FRAMER_SKIP_PREFLIGHT=1 FRAMER_CLAUDE=true;/' \
    "$BATS_TEST_TMPDIR/vm-ssh" > "$go_ssh"
  chmod +x "$go_ssh"
  run env FRAMER_VM_SSH="$go_ssh" "$FRAMER" "$HOME/framer-test/vmwork" "$FIXTURE" --go early
  [ "$status" -eq 0 ]
  [[ "$output" == *"pre-accepted Claude's trust dialog"* ]]
  [[ "$output" != *"Press Down"* ]]
  # shellcheck disable=SC2016 # expands in the VM
  [ "$(vm_run 'jq -r --arg p "$(cd framer-test/vmwork && pwd -P)" ".projects[\$p].hasTrustDialogAccepted" ~/.claude.json')" = true ]
}

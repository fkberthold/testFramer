#!/usr/bin/env bash
# Fill the VM's caches before the day, so a run there costs only boot time.
# Boots the VM if it's down, runs each stage of lib/prewarm.sh inside it,
# lists what the day would still have to fetch, and shuts the VM down.
# Running it again fetches only what changed upstream or in the samples.
# Exits 1 when it found a gap.
set -euo pipefail

FRAMER_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/vm.sh
source "$FRAMER_HOME/lib/vm.sh"
# shellcheck source=lib/args.sh
source "$FRAMER_HOME/lib/args.sh"

usage() {
  cat >&2 <<'EOF'
usage: prewarm.sh [--force] [--only <profile>[,<profile>...]] [--keep-up]
                  [--sut <url>[#<branch or tag>]]...
  --force    run every sample's check.sh, even when its sample hasn't changed
  --only     limit the devbox, sample and offline stages to these profiles
  --keep-up  leave the VM running at the end
  --sut      clone this SUT in the VM, fetch its build's dependencies and the
             images its CI names, then build it offline. Give it more than once
             for more than one SUT. It takes a URL or github.com/owner/repo.
The full log goes to vm/state/prewarm.log, each check.sh's output to
~/.framer/prewarm/logs/ in the VM.
EOF
  exit 2
}

force='' only='' keep_up=false suts=()
# add_sut <spec>: a remote URL for the VM to clone, since it can't see a
# path on the host.
add_sut() {
  local url ref=''
  [[ $1 == *#* ]] && ref=#${1#*#}
  if ! url=$(normalize_sut "${1%%#*}") || [[ $url == /* ]]; then
    echo "prewarm.sh: --sut takes a git URL or github.com/owner/repo, not $1" >&2
    exit 2
  fi
  suts+=("$url$ref")
}
while (($#)); do
  case $1 in
    --force) force=1 ;;
    --only)
      [[ $# -ge 2 ]] || usage
      only=$2
      shift
      ;;
    --only=*) only=${1#--only=} ;;
    --keep-up) keep_up=true ;;
    --sut)
      [[ $# -ge 2 ]] || usage
      add_sut "$2"
      shift
      ;;
    --sut=*) add_sut "${1#--sut=}" ;;
    *) usage ;;
  esac
  shift
done

log=${PREWARM_LOG:-$FRAMER_HOME/vm/state/prewarm.log}
mkdir -p "$(dirname "$log")"
: >"$log"
say() { echo "$*" | tee -a "$log"; }

# Remote-SSH needs a VS Code server in the VM that matches the host's VS Code
# commit, so a VS Code update on the host means running this again.
vscode_commit=${PREWARM_VSCODE_COMMIT:-$(code --version 2>/dev/null | sed -n 2p || true)}
[[ $vscode_commit =~ ^[0-9a-f]{40}$ ]] || vscode_commit=''

t0=$SECONDS
vm_up 2>&1 | tee -a "$log"
sut_env=$(printf %q "${suts[*]}")
for stage in login images devbox sut samples vscode offline report; do
  say "== $stage"
  ts=$SECONDS
  vm_run "PREWARM_FORCE=$force PREWARM_ONLY=$(printf %q "$only") PREWARM_SUT=$sut_env PREWARM_VSCODE_COMMIT=$vscode_commit bash $VM_RIG/lib/prewarm.sh $stage" \
    </dev/null 2>&1 | tee -a "$log" || say "GAP: the $stage stage failed in the VM"
  say "== $stage took $((SECONDS - ts)) s"
done

if $keep_up; then
  say "prewarm: left the VM up. Shut it down with: framer down"
else
  vm_down 2>&1 | tee -a "$log"
  say "VM disk image: $(du -h "$(vm_state)/framer.qcow2" | cut -f 1) on the host"
fi
say "prewarm: done in $((SECONDS - t0)) s, log in $log"

gaps=$(sed -n 's/^GAP: /  /p' "$log")
if [[ -n $gaps ]]; then
  echo "Gaps:"
  echo "$gaps"
  exit 1
fi
echo "No gaps."

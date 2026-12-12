#!/usr/bin/env bash
# VM control for the framer wrapper. Sourced, not run. Needs FRAMER_HOME.
# FRAMER_VM_SSH, when set, stands in for ssh to the VM: a command that takes
# the remote command as its one argument. Tests use it to skip the VM.

VM_USER=framer
VM_SSH_PORT=2222
# The rig's copy in the VM, relative to the VM user's home.
VM_RIG=testFramer
# vm/flake.nix forwards each guest port to this much higher on the host. Every
# command in the VM gets it as FRAMER_PORT_OFFSET, so URLs the rig prints for
# Frank's browser carry the host port.
VM_PORT_OFFSET=10000

vm_state() { printf '%s\n' "$FRAMER_HOME/vm/state"; }

# Fill VM_SSH_OPTS. -F none skips ~/.ssh/config, so a ForwardAgent line there
# can't hand the VM a GitHub key. Each fresh disk has a new host key, and the
# port binds 127.0.0.1 only, so host keys aren't recorded.
vm_ssh_opts() {
  VM_SSH_OPTS=(-F none -a -x -i "$FRAMER_HOME/vm/.ssh/id_ed25519" -p "$VM_SSH_PORT"
    -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
    "$VM_USER@127.0.0.1")
}

# Run a shell command in the VM. -t gives it a terminal.
vm_run() {
  local tty=() cmd
  if [[ $1 == -t ]]; then
    tty=(-t)
    shift
  fi
  cmd="export FRAMER_PORT_OFFSET=$VM_PORT_OFFSET; $1"
  # A docs port picked on the host holds in the VM too.
  if [[ -n ${FRAMER_DOCS_PORT:-} ]]; then cmd="export FRAMER_DOCS_PORT=$(printf %q "$FRAMER_DOCS_PORT"); $cmd"; fi
  if [[ -n ${FRAMER_VM_SSH:-} ]]; then
    # Tests see whether a terminal was asked for.
    FRAMER_VM_TTY=${#tty[@]} "$FRAMER_VM_SSH" "$cmd"
    return
  fi
  vm_ssh_opts
  env -u SSH_AUTH_SOCK ssh "${tty[@]}" "${VM_SSH_OPTS[@]}" "$cmd"
}


vm_alive() { vm_run true 2>/dev/null; }

# Print the launcher's pid when it's running.
vm_pid() {
  local f
  f="$(vm_state)/vm.pid"
  [[ -f $f ]] && kill -0 "$(cat "$f")" 2>/dev/null && cat "$f"
}

# Print a host path relative to the VM user's home, or fail when it isn't
# under the host home. The VM keeps the same layout under its home.
vm_path() {
  local p=$1 home
  [[ $p == /* ]] || p=$PWD/$p
  p=$(realpath -m "$p")
  home=$(realpath -m "$HOME")
  [[ $p == "$home"/?* ]] || return 1
  printf '%s\n' "${p#"$home"/}"
}

# Boot the VM in the background and wait for SSH.
vm_boot() {
  local state launcher="$FRAMER_HOME/vm/result-launcher" t0=$SECONDS i
  state=$(vm_state)
  if [[ ! -f $FRAMER_HOME/vm/.ssh/id_ed25519 ]]; then
    echo "framer: vm/.ssh/id_ed25519 is missing. It pairs with the public key in vm/flake.nix." >&2
    return 1
  fi
  if [[ -z $(vm_pid) ]]; then
    echo "framer: building the VM" >&2
    nix build "$FRAMER_HOME/vm#default" --out-link "$launcher" || return 1
    mkdir -p "$state"
    echo "framer: booting the VM, console in $state/console.log" >&2
    setsid "$launcher/bin/framer-vm" "$state" </dev/null >"$state/console.log" 2>&1 &
    echo $! > "$state/vm.pid"
  fi
  for ((i = 0; i < 180; i++)); do
    if vm_alive; then
      echo "framer: VM up after $((SECONDS - t0))s" >&2
      return 0
    fi
    if [[ -z $(vm_pid) ]]; then
      echo "framer: the VM exited during boot. End of $state/console.log:" >&2
      tail -20 "$state/console.log" >&2
      return 1
    fi
    sleep 1
  done
  echo "framer: no SSH from the VM after 180s, see $state/console.log" >&2
  return 1
}

vm_down() {
  local pid i
  pid=$(vm_pid) || true
  if [[ -z $pid ]]; then
    echo "framer: the VM isn't running" >&2
    return 0
  fi
  vm_run 'sudo systemctl poweroff' >/dev/null 2>&1 || true
  for ((i = 0; i < 60; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if kill -0 "$pid" 2>/dev/null; then
    echo "framer: the VM didn't power off in 60s, killing it" >&2
    kill "$pid"
  fi
  rm -f "$(vm_state)/vm.pid"
  echo "framer: VM down" >&2
}

# Files on the host disk that git tracks or would track, committed or not.
# Ignored files, such as vm/state and the SSH key, stay behind.
rig_files() {
  local f
  git -C "$FRAMER_HOME" ls-files -co --exclude-standard -z |
    while IFS= read -r -d '' f; do
      if [[ -e $FRAMER_HOME/$f ]]; then printf '%s\0' "$f"; fi
    done
  printf '.git\0'
}

# Replace the rig's copy in the VM with the host's files and .git. A copy
# rather than a clone carries uncommitted edits, and the VM has no GitHub key.
#
# The rig is live while it's copied. A git command, a bd export or another
# agent can change or remove a file mid-read. GNU tar copies what it read and
# exits 1 for that, so only 2 and up fail the copy.
vm_sync_rig() {
  local new=".$VM_RIG.new"
  rig_files |
    { tar -C "$FRAMER_HOME" --null -T - --ignore-failed-read -cf - || (($? == 1)); } |
    vm_run "rm -rf $new && mkdir $new && tar -xf - -C $new && rm -rf $VM_RIG && mv $new $VM_RIG"
}

# Commits in the VM carry the host's git identity.
vm_git_identity() {
  local name email
  name=$(git config --global user.name) || return 0
  email=$(git config --global user.email) || return 0
  vm_run "git config --global user.name $(printf %q "$name") && git config --global user.email $(printf %q "$email")"
}

# Install the plugins enabled on the host so skills behave the same in both
# places. Installing needs no Claude login. Runs again only when the host's
# list changes, so a plugin that fails to install is reported once.
vm_plugins() {
  local settings=$HOME/.claude/settings.json known=$HOME/.claude/plugins/known_marketplaces.json
  local adds want
  [[ -f $settings && -f $known ]] || return 0
  if ! command -v jq >/dev/null; then
    echo "framer: no jq on the host, so plugins aren't copied to the VM" >&2
    return 0
  fi
  adds=$(jq -rn --slurpfile s "$settings" --slurpfile k "$known" '
    ($s[0].enabledPlugins // {}) | to_entries | map(select(.value) | .key) | sort | .[]
    | . as $p | ($k[0][$p | split("@")[1]].source // {}) as $src
    | if $src.source == "github" then "add \($src.repo | @sh) \($p | @sh)"
      elif $src.source == "git" then "add \($src.url | @sh) \($p | @sh)"
      else "echo \("framer: skipped plugin \($p), its marketplace is not on GitHub or git" | @sh) >&2"
      end')
  [[ -n $adds ]] || return 0
  want=$(printf '%s' "$adds" | sha256sum | cut -c1-16)
  vm_run "[[ \$(cat .framer-plugins 2>/dev/null) == $want ]] && exit 0
    add() {
      claude plugin marketplace add \"\$1\" >/dev/null 2>&1
      claude plugin install \"\$2\" >/dev/null 2>&1 || echo \"framer: plugin \$2 failed to install in the VM\" >&2
    }
    $adds
    echo $want > .framer-plugins"
}

# Set the VM's clock to the host's, before a new run records a time. A
# laptop's sleep stops the VM's clock, which has no time sync, and a run
# measures its build, its stop and every --until on it. Only a new run's
# setup calls this, never framer up: a run paused by the sleep keeps its
# clock, so it resumes at the minute it stopped [the user 2026-12-11]. On
# 2026-12-11 the VM woke 50 minutes behind the host.
vm_clock() {
  vm_run "sudo -n date -u -s @$(date +%s) > /dev/null 2>&1 || echo 'framer: the VM clock could not be set, sudo needs a password' >&2"
}

# Bring the VM up and make it match the host: rig, git identity, plugins.
vm_up() {
  local t0=$SECONDS
  vm_alive || vm_boot
  vm_sync_rig
  vm_git_identity
  vm_plugins
  echo "framer: VM ready, provisioned in $((SECONDS - t0))s" >&2
}

# Copy a local SUT repo into the VM and print its path there, relative to
# the VM user's home. Every branch and tag comes along, as a clone sees them.
vm_push_sut() {
  local src=$1 name branch dest
  name=$(basename "$src")
  if ! branch=$(git -C "$src" symbolic-ref -q --short HEAD); then
    echo "framer: $src has a detached HEAD, check out a branch first" >&2
    return 1
  fi
  dest=.framer/suts/$name
  git -C "$src" bundle create -q - --all |
    vm_run "set -e
      rm -rf $(printf %q "$dest") && mkdir -p $(printf %q "$dest") && cd $(printf %q "$dest")
      cat > ../push.bundle
      git init -q -b $(printf %q "$branch")
      git fetch -q --update-head-ok ../push.bundle '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
      rm ../push.bundle"
  printf '%s\n' "$dest"
}

# Mark a working dir trusted for Claude in the VM, given its path relative to
# the VM user's home. vm/trust.sh does the write. It runs in the VM only,
# since on the host other Claude sessions rewrite ~/.claude.json. It fails,
# leaving the file as it was, when the file isn't valid JSON.
vm_trust() {
  vm_run "$VM_RIG/vm/trust.sh ~/$(printf %q "$1")"
}

vm_ports() {
  echo "guest port -> host address"
  echo "ssh -> 127.0.0.1:$VM_SSH_PORT"
  local p
  while read -r p; do
    if [[ -n $p ]]; then echo "$p -> 127.0.0.1:$((p + VM_PORT_OFFSET))"; fi
  done < "$FRAMER_HOME/vm/ports"
}

# The fds the Nix store share's virtiofsd holds, against its limit
# (testFramer-own.213). At the limit, ssh and every program in the VM fail.
# The guest's framer-virtiofs-trim timer keeps it low. VM_PROC moves /proc,
# for tests.
vm_store_fds() {
  local proc=${VM_PROC:-/proc} state p n lim
  state=$(vm_state)
  for p in "$proc"/[0-9]*; do
    [[ -r $p/cmdline ]] || continue
    if tr '\0' ' ' < "$p/cmdline" 2>/dev/null | grep -q "virtiofsd .*--socket-path=$state/"; then
      n=$(find "$p/fd" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)
      lim=$(awk '/^Max open files/ { print $4 }' "$p/limits" 2>/dev/null)
      if [[ -n $lim && $lim =~ ^[0-9]+$ ]] && ((n * 2 >= lim)); then
        echo "store share: $n of $lim fds, WARNING over half. Restart the VM if it reaches the limit"
      else
        echo "store share: $n of ${lim:-unknown} fds"
      fi
      return 0
    fi
  done
}

vm_status() {
  if ! vm_alive; then
    echo "VM: down"
    return 0
  fi
  echo "VM: up, pid $(vm_pid || echo unknown)"
  vm_store_fds
  # shellcheck disable=SC2016 # expands in the VM
  vm_run 'echo "Claude: $(claude auth status --text 2>&1 | head -1)"
    free -m | awk "/^Mem:/ {print \"memory: \" \$3 \" of \" \$2 \" MB used\"}"
    df -h / | awk "NR == 2 {print \"disk: \" \$3 \" used, \" \$4 \" free\"}"'
}

# The Host alias VS Code's Remote-SSH connects to, and the file that defines
# it. ssh -F none in vm_ssh_opts keeps ~/.ssh/config out of the rig's own
# calls, but Remote-SSH reads ~/.ssh/config, so the alias goes there through
# one Include line.
VM_SSH_HOST=framer-vm
vm_ssh_config_file() { printf '%s\n' "$HOME/.ssh/framer_config"; }

# Write the alias with the same settings as vm_ssh_opts. The first value ssh
# finds for an option wins, so an Include at the top of ~/.ssh/config beats a
# later "Host *" that forwards the agent.
vm_write_ssh_config() {
  local f
  f=$(vm_ssh_config_file)
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  (
    umask 077
    cat > "$f.new" <<EOF
# Written by framer code from $FRAMER_HOME. framer rewrites it each run.
# The VM's disk gets a new host key with each fresh image, and the port binds
# 127.0.0.1 only, so host keys aren't recorded.
Host $VM_SSH_HOST
  HostName 127.0.0.1
  Port $VM_SSH_PORT
  User $VM_USER
  IdentityFile $FRAMER_HOME/vm/.ssh/id_ed25519
  IdentitiesOnly yes
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  ForwardAgent no
  ForwardX11 no
  LogLevel ERROR
EOF
  )
  mv "$f.new" "$f"
}

# Make ~/.ssh/config include the alias file. A missing file is created with
# only that line. An existing one is never edited: this fails and prints the
# line to add, unless the line is already there.
vm_ssh_include() {
  local cfg=$HOME/.ssh/config line='Include ~/.ssh/framer_config'
  if [[ ! -e $cfg ]]; then
    (umask 077 && printf '%s\n' "$line" > "$cfg")
    echo "framer: created ~/.ssh/config with one line: $line" >&2
    return 0
  fi
  grep -qE '^[[:space:]]*Include[[:space:]]+(~/\.ssh/|'"$HOME"'/\.ssh/)?framer_config[[:space:]]*$' "$cfg" && return 0
  echo "framer: ~/.ssh/config exists, so framer won't edit it. Add this line at its top," >&2
  echo "before any Host or Match line, then run framer code again:" >&2
  echo "  $line" >&2
  return 1
}

# Open a working dir in VS Code over Remote-SSH, or the VM user's home when
# none is given. The editor's server and extensions run in the VM. Nothing
# from the VM's disk is mounted on the host. FRAMER_CODE stands in for the
# code binary in tests.
vm_code() {
  local code=${FRAMER_CODE:-code} rel='' path=/home/$VM_USER commit
  if ! command -v "$code" >/dev/null; then
    echo "framer: no VS Code ('$code') on the host. Install VS Code and the Remote-SSH extension (ms-vscode-remote.remote-ssh)." >&2
    return 1
  fi
  if [[ -n ${1:-} ]]; then
    rel=$(vm_path "$1") || { echo "framer: $1 isn't under your home" >&2; return 1; }
    path=$path/$rel
  fi
  vm_write_ssh_config
  vm_ssh_include || return 1
  vm_alive || vm_boot || return 1
  if [[ -n $rel ]] && ! vm_run "test -d $(printf %q "$rel")"; then
    echo "framer: ~/$rel doesn't exist in the VM" >&2
    return 1
  fi
  # Remote-SSH fetches a server matching the host's VS Code when the VM
  # lacks one. That needs the network, which pre-warm makes unneeded.
  commit=$("$code" --version 2>/dev/null | sed -n 2p)
  if [[ $commit =~ ^[0-9a-f]{40}$ ]] &&
    ! vm_run "test -x .vscode-server/code-$commit -a -x .vscode-server/cli/servers/Stable-$commit/server/bin/code-server"; then
    echo "framer: the VM has no VS Code server for this VS Code ($commit). Remote-SSH will download it, which needs the network. Run ./prewarm.sh to put it there." >&2
  fi
  "$code" --remote "ssh-remote+$VM_SSH_HOST" "$path"
}

# Open a login shell in the VM, in the working dir if one is given.
vm_shell() {
  # shellcheck disable=SC2016 # expands in the VM
  local cmd='exec "$SHELL" -l' rel
  if [[ -n ${1:-} ]]; then
    rel=$(vm_path "$1") || { echo "framer: $1 isn't under your home" >&2; return 1; }
    cmd="cd $(printf %q "$rel") && $cmd"
  fi
  vm_run -t "$cmd"
}

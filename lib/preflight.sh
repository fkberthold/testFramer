#!/usr/bin/env bash
# Preflight checks for the rig. Sourced, not run.
#
# Each check prints one line: status, name, then the number or the reason.
# Status is pass, warn or fail. Any fail makes run_preflight return 1. Low RAM
# only warns, since nobody knows yet how much a run needs.
#
# The checks run in parallel and every probe has a timeout, so a hung daemon
# or a dead network costs PREFLIGHT_TIMEOUT seconds once, not once per check.
#
# Settings, all optional. Tests use them to point checks at fakes:
#   PREFLIGHT_TIMEOUT       seconds one probe may take (5)
#   PREFLIGHT_MIN_RAM_MB    warn below this much available RAM (4096)
#   PREFLIGHT_MIN_DISK_GB   fail below this much free disk (10)
#   PREFLIGHT_WARN_DISK_GB  warn below this much free disk (twice the floor)
#   PREFLIGHT_DU_TIMEOUT    seconds to size old working repos when disk is low (30)
#   PREFLIGHT_MEMINFO       meminfo file to read (/proc/meminfo)
#   PREFLIGHT_ENDPOINTS     lines of name|url|fail-or-warn, replacing the defaults
#   PREFLIGHT_DOCKER, PREFLIGHT_CLAUDE, PREFLIGHT_DEVBOX, PREFLIGHT_BD,
#   PREFLIGHT_GIT           command to run in place of the real one

# The endpoints to reach, one name|url|severity per line. A warn endpoint
# only matters to some SUTs, so losing it doesn't fail the run.
preflight_endpoints() {
  if [[ -n ${PREFLIGHT_ENDPOINTS:-} ]]; then
    printf '%s\n' "$PREFLIGHT_ENDPOINTS"
    return
  fi
  printf '%s\n' \
    'github|https://github.com|fail' \
    'docker hub|https://registry-1.docker.io/v2/|fail' \
    'anthropic|https://api.anthropic.com|fail'
  [[ $1 == fast ]] && return 0
  printf '%s\n' \
    'nix cache|https://cache.nixos.org/nix-cache-info|warn' \
    'pypi|https://pypi.org/simple/|warn' \
    'npm|https://registry.npmjs.org/|warn' \
    'maven|https://repo1.maven.org/maven2/|warn' \
    'nuget|https://api.nuget.org/v3/index.json|warn'
}

pf_line() {
  printf '%-4s  %-16s  %s\n' "$1" "$2" "$3"
}

pf_have() {
  command -v "$1" >/dev/null 2>&1
}

# Run a command with a timeout and no stdin, so nothing can wait on a prompt.
# Leaves its output in PF_OUT and returns its status. A timeout reads
# "no answer in N s".
pf_run() {
  local secs=$1 rc=0
  shift
  PF_OUT=$(timeout "$secs" "$@" </dev/null 2>&1) || rc=$?
  ((rc == 124)) && PF_OUT="no answer in $secs s"
  return "$rc"
}

# The first non-blank line of PF_OUT.
pf_first_line() {
  local out=${PF_OUT#"${PF_OUT%%[![:space:]]*}"}
  printf '%s\n' "${out%%$'\n'*}"
}

# The first version number in PF_OUT, or its first line if there's none.
pf_version() {
  if [[ $PF_OUT =~ [0-9]+\.[0-9]+(\.[0-9]+)? ]]; then
    printf '%s\n' "${BASH_REMATCH[0]}"
  else
    pf_first_line
  fi
}

pf_ram() {
  local min=${PREFLIGHT_MIN_RAM_MB:-4096} file=${PREFLIGHT_MEMINFO:-/proc/meminfo} kb mb
  kb=$(awk '$1 == "MemAvailable:" { print $2 }' "$file" 2>/dev/null) || kb=
  if [[ ! $kb =~ ^[0-9]+$ ]]; then
    pf_line warn ram "can't read MemAvailable from $file"
    return
  fi
  mb=$((kb / 1024))
  if ((mb < min)); then
    pf_line warn ram "$mb MB available, under $min MB"
  else
    pf_line pass ram "$mb MB available"
  fi
}

# The three biggest working repos beside the new one, as "name 1.2 GB",
# for a disk line (testFramer-own.211). du is slow on a full VM, so each
# folder is sized in parallel under PREFLIGHT_DU_TIMEOUT.
pf_old_repos() {
  local target=$1 parent d kb name out=()
  parent=$(dirname "$target")
  [[ -d $parent ]] || return 0
  while read -r kb d; do
    name=${d##*/}
    if ((kb >= 1048576)); then
      out+=("$name $(awk -v k="$kb" 'BEGIN { printf "%.1f GB", k / 1048576 }')")
    elif ((kb >= 1024)); then
      out+=("$name $(awk -v k="$kb" 'BEGIN { printf "%.1f MB", k / 1024 }')")
    else
      out+=("$name $kb KB")
    fi
    ((${#out[@]} < 3)) || break
  done < <(for d in "$parent"/*/; do
      d=${d%/}
      [[ -f $d/.framer/sut.env && $d != "${target%/}" ]] && printf '%s\0' "$d"
    done | timeout "${PREFLIGHT_DU_TIMEOUT:-30}" xargs -0 -r -P 4 -n 1 du -sk 2>/dev/null | sort -rn)
  ((${#out[@]})) || return 0
  local joined
  joined=$(printf '%s, ' "${out[@]}")
  printf '. Biggest old working repos: %s. framer clean lists and removes them' "${joined%, }"
}

# Free space where the working dir lives, or will once setup creates it.
# Under the floor fails, under the warning threshold warns.
pf_disk() {
  local dir=$1 target=$1 min=${PREFLIGHT_MIN_DISK_GB:-10} warn kb gb
  warn=${PREFLIGHT_WARN_DISK_GB:-$((min * 2))}
  while [[ ! -d $dir ]]; do dir=$(dirname "$dir"); done
  dir=$(cd "$dir" && pwd)
  kb=$(df -Pk "$dir" 2>/dev/null | awk 'NR == 2 { print $4 }') || kb=
  if [[ ! $kb =~ ^[0-9]+$ ]]; then
    pf_line fail disk "can't read free space at $dir"
    return
  fi
  gb=$((kb / 1024 / 1024))
  if ((gb < min)); then
    pf_line fail disk "$gb GB free at $dir, under $min GB$(pf_old_repos "$target")"
  elif ((gb < warn)); then
    pf_line warn disk "$gb GB free at $dir, under $warn GB$(pf_old_repos "$target")"
  else
    pf_line pass disk "$gb GB free at $dir"
  fi
}

pf_docker() {
  local docker=${PREFLIGHT_DOCKER:-docker}
  if ! pf_have "$docker"; then
    pf_line fail docker "$docker not found"
  elif pf_run "${PREFLIGHT_TIMEOUT:-5}" "$docker" info --format '{{.ServerVersion}}'; then
    pf_line pass docker "daemon $(pf_first_line)"
  else
    pf_line fail docker "daemon unreachable: $(pf_first_line)"
  fi
}

# Full mode only. Proves a pull from Docker Hub and a container start, which
# a reachable daemon alone doesn't (a full disk breaks both). The daemon has
# its own DNS and proxy settings, so curl reaching Docker Hub isn't proof.
# Pulling every time checks the registry even when the image is cached.
pf_docker_run() {
  local docker=${PREFLIGHT_DOCKER:-docker} start=$SECONDS
  if ! pf_have "$docker"; then
    pf_line fail "docker run" "$docker not found"
  elif pf_run 120 "$docker" run --rm --pull always hello-world; then
    pf_line pass "docker run" "pulled and ran hello-world in $((SECONDS - start)) s"
  else
    pf_line fail "docker run" "hello-world: $(pf_first_line)"
  fi
}

# curl exit codes that mean the network is down, as words.
pf_curl_reason() {
  case $1 in
    6) echo "can't resolve the host name" ;;
    7) echo "can't connect" ;;
    28) echo "no answer in ${PREFLIGHT_TIMEOUT:-5} s" ;;
    35|60) echo "TLS failed, maybe a captive portal or proxy" ;;
    *) echo "curl exit $1" ;;
  esac
}

# Any HTTP answer counts as reachable. Docker Hub's registry answers 401 to
# anyone who hasn't logged in.
pf_endpoint() {
  local name="net $1" url=$2 severity=$3 secs=${PREFLIGHT_TIMEOUT:-5} out rc=0
  local host=${url#*://}
  host=${host%%/*}
  if ! pf_have curl; then
    pf_line "$severity" "$name" "curl not found"
    return
  fi
  out=$(curl -sI -o /dev/null --connect-timeout "$secs" --max-time "$secs" \
    -w '%{http_code} %{time_total}' "$url" 2>/dev/null) || rc=$?
  if ((rc != 0)); then
    pf_line "$severity" "$name" "${host:-$url}: $(pf_curl_reason "$rc")"
    return
  fi
  local took=""
  # curl prints seconds to six places. Keep milliseconds.
  [[ $out =~ \ ([0-9]+)[.,]([0-9]{3}) ]] &&
    took=" in $((10#${BASH_REMATCH[1]} * 1000 + 10#${BASH_REMATCH[2]})) ms"
  pf_line pass "$name" "${host:-$url} answered HTTP ${out%% *}$took"
}

pf_claude() {
  local claude=${PREFLIGHT_CLAUDE:-claude}
  if ! pf_have "$claude"; then
    pf_line fail claude "$claude not found"
  elif pf_run "${PREFLIGHT_TIMEOUT:-5}" "$claude" --version; then
    pf_line pass claude "$(pf_version)"
  else
    pf_line fail claude "claude --version failed: $(pf_first_line)"
  fi
}

# claude auth status reads local state only. It spends no tokens and answers
# offline, so it can't tell when the server has revoked a stored login.
pf_claude_login() {
  local claude=${PREFLIGHT_CLAUDE:-claude} rc=0 method expires
  if ! pf_have "$claude"; then
    pf_line fail "claude login" "can't check, $claude not found"
    return
  fi
  pf_run "${PREFLIGHT_TIMEOUT:-5}" "$claude" auth status --json || rc=$?
  if ((rc == 124)); then
    pf_line fail "claude login" "$PF_OUT"
  elif ((rc != 0)) || [[ $PF_OUT != *'"loggedIn": true'* ]]; then
    pf_line fail "claude login" "not logged in, run claude auth login"
  else
    method=$(sed -n 's/.*"authMethod": *"\([^"]*\)".*/\1/p' <<<"$PF_OUT")
    expires=$(sed -n 's/.*"loginExpiresAt": *"\([^"T]*\).*/\1/p' <<<"$PF_OUT")
    pf_line pass "claude login" "logged in via ${method:-unknown}${expires:+, login expires $expires}"
  fi
}

# A real prompt, which spends a few tokens. Unlike auth status, it shows the
# server takes the login and isn't rate limiting it.
pf_claude_call() {
  local claude=${PREFLIGHT_CLAUDE:-claude}
  if ! pf_have "$claude"; then
    pf_line fail "claude call" "can't check, $claude not found"
  elif pf_run "${PREFLIGHT_CALL_TIMEOUT:-90}" "$claude" -p 'Reply with the single word ok.' && [[ -n $PF_OUT ]]; then
    pf_line pass "claude call" "answered: $(grep -v '^[[:space:]]*$' <<<"$PF_OUT" | tail -n 1 | cut -c1-60)"
  else
    pf_line fail "claude call" "no answer: $(pf_first_line)"
  fi
}

# The history lane fetches issues and PRs on this machine with gh. Without a
# login it skips GitHub and reads only the git log, so a miss only warns.
pf_gh() {
  local gh=${PREFLIGHT_GH:-gh} account
  if ! pf_have "$gh"; then
    pf_line warn "gh login" "$gh not found, so history reads only the git log"
  elif pf_run "${PREFLIGHT_TIMEOUT:-5}" "$gh" auth status; then
    account=$(sed -n 's/.*account \([^ ]*\).*/\1/p' <<<"$PF_OUT" | head -n 1)
    pf_line pass "gh login" "logged in${account:+ as $account}"
  else
    pf_line warn "gh login" "not logged in, run gh auth login, or history reads only the git log"
  fi
}

# The VM is up, Claude is signed in there, and its disk has room.
pf_vm() {
  local home framer disk
  home=${FRAMER_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
  framer=${PREFLIGHT_FRAMER:-$home/framer}
  pf_run "${PREFLIGHT_VM_TIMEOUT:-30}" "$framer" status || true
  disk=$(sed -n 's/^disk: //p' <<<"$PF_OUT" | head -n 1)
  if [[ $PF_OUT != *"VM: up"* ]]; then
    pf_line fail vm "the VM is down, run ./framer up"
  elif [[ $PF_OUT != *"Claude: Login method"* ]]; then
    pf_line fail vm "Claude isn't signed in inside the VM, run ./framer login"
  else
    pf_line pass vm "up, Claude signed in${disk:+, disk $disk}"
  fi
}

# The last prewarm's log lists what a run would still fetch as GAP lines.
pf_prewarm() {
  local home log gaps n
  home=${FRAMER_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
  log=${PREWARM_LOG:-$home/vm/state/prewarm.log}
  if [[ ! -f $log ]]; then
    pf_line fail prewarm "no prewarm log, run ./prewarm.sh --only python,js,java --keep-up"
    return
  fi
  # VS Code's server only matters for Remote-SSH, never for a run.
  gaps=$(sed -n 's/^GAP: //p' "$log" | grep -v 'VS Code' || true)
  if [[ -n $gaps ]]; then
    n=$(wc -l <<<"$gaps")
    pf_line fail prewarm "$n gap(s) in the last prewarm, first: $(head -n 1 <<<"$gaps")"
  else
    pf_line pass prewarm "no gaps in the last prewarm, $(date -r "$log" '+%Y-%m-%d %H:%M')"
  fi
}

# A tool that only has to be installed and answer for its version.
pf_tool() {
  local name=$1 cmd=$2
  shift 2
  if ! pf_have "$cmd"; then
    pf_line fail "$name" "$cmd not found"
  elif pf_run "${PREFLIGHT_TIMEOUT:-5}" "$cmd" "$@"; then
    pf_line pass "$name" "$(pf_version)"
  else
    pf_line fail "$name" "$cmd $* failed: $(pf_first_line)"
  fi
}

# Run every check for the mode (fast or full) and print one line each, then a
# summary. dir is where the working repo will live. Returns 1 if any check
# failed. The body is a subshell, so its EXIT trap can't replace the caller's.
run_preflight() (
  set -uo pipefail
  mode=$1
  dir=${2:-$HOME}
  out=$(mktemp -d)
  trap 'rm -rf "$out"' EXIT
  started=$EPOCHREALTIME
  n=0

  pf_start() {
    "$@" >"$out/$n" 2>/dev/null &
    n=$((n + 1))
  }

  pf_start pf_ram
  pf_start pf_disk "$dir"
  pf_start pf_docker
  [[ $mode == fast ]] || pf_start pf_docker_run
  while IFS='|' read -r name url severity; do
    [[ -n $name ]] && pf_start pf_endpoint "$name" "$url" "${severity:-fail}"
  done < <(preflight_endpoints "$mode")
  pf_start pf_claude
  pf_start pf_claude_login
  pf_start pf_tool devbox "${PREFLIGHT_DEVBOX:-devbox}" version
  pf_start pf_tool bd "${PREFLIGHT_BD:-bd}" version
  pf_start pf_tool git "${PREFLIGHT_GIT:-git}" --version
  if [[ $mode == event ]]; then
    pf_start pf_claude_call
    pf_start pf_gh
    pf_start pf_vm
    pf_start pf_prewarm
  fi
  wait

  passed=0 warned=0 failed=0
  for ((i = 0; i < n; i++)); do
    line=$(<"$out/$i")
    [[ -n $line ]] || line=$(pf_line fail "check $i" "printed nothing, a bug in lib/preflight.sh")
    printf '%s\n' "$line"
    case $line in
      pass*) passed=$((passed + 1)) ;;
      warn*) warned=$((warned + 1)) ;;
      *) failed=$((failed + 1)) ;;
    esac
  done

  # EPOCHREALTIME's decimal point follows the locale, so strip any non-digit.
  elapsed=$(( (${EPOCHREALTIME//[!0-9]/} - ${started//[!0-9]/}) / 1000 ))
  warnings="warnings"
  ((warned == 1)) && warnings="warning"
  echo "preflight $mode: $passed passed, $warned $warnings, $failed failed in $elapsed ms"
  ((failed == 0))
)

#!/usr/bin/env bash
# Pre-warm stages that run inside the VM. prewarm.sh on the host runs
#   bash testFramer/lib/prewarm.sh <stage>
# for each stage in turn. A line that starts with "GAP: " names something
# the day would still have to fetch or do by hand, and prewarm.sh lists them.
#
# PREWARM_RIG    the rig root, by default the directory above this file
# PREWARM_STATE  stamps, logs and devbox projects, by default ~/.framer/prewarm
# PREWARM_ONLY   a comma list of profiles to limit the stages to
# PREWARM_FORCE  1 runs each check.sh even when its sample hasn't changed
# PREWARM_VSCODE_COMMIT  the host VS Code's commit, from code --version
# PREWARM_VSCODE_DIR     where Remote-SSH keeps its server, ~/.vscode-server
# PREWARM_SUT      SUTs to fetch for, git URLs or repo paths split by spaces,
#                  each with an optional #<branch or tag>
# PREWARM_SUT_DIR  where their clones go, by default $PREWARM_STATE/suts
set -uo pipefail

PREWARM_RIG=${PREWARM_RIG:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
PREWARM_STATE=${PREWARM_STATE:-$HOME/.framer/prewarm}
PREWARM_ONLY=${PREWARM_ONLY:-}
PREWARM_FORCE=${PREWARM_FORCE:-}
# The longest one check.sh may run. Java's took 11 minutes on the host.
PREWARM_CHECK_TIMEOUT=${PREWARM_CHECK_TIMEOUT:-3600}
OFFLINE_TABLE=framer_offline
PREWARM_VSCODE_COMMIT=${PREWARM_VSCODE_COMMIT:-}
PREWARM_VSCODE_DIR=${PREWARM_VSCODE_DIR:-$HOME/.vscode-server}
PREWARM_VSCODE_URL=${PREWARM_VSCODE_URL:-https://update.code.visualstudio.com}
# Seconds the offline check waits for the VS Code server to answer.
PREWARM_VSCODE_WAIT=${PREWARM_VSCODE_WAIT:-20}
# The python3 that builds the outline venv, and where the venv goes. outline.py
# reads FRAMER_OUTLINE_VENV too, by default ~/.framer/outline.
PREWARM_PYTHON=${PREWARM_PYTHON:-python3}
FRAMER_OUTLINE_VENV=${FRAMER_OUTLINE_VENV:-$HOME/.framer/outline}
PREWARM_SUT=${PREWARM_SUT:-}
PREWARM_SUT_DIR=${PREWARM_SUT_DIR:-$PREWARM_STATE/suts}

# Build servers that outlive a run, as name:pattern for pgrep -f. Gradle,
# Mill and sbt each held 1 to 1.5 GB on the host after a check.
DAEMONS=(
  "gradle:org[.]gradle[.]launcher[.]daemon[.]bootstrap[.]GradleDaemon"
  "kotlin:KotlinCompileDaemon"
  "mill:mill[.](daemon|runner)[.]"
  "sbt:xsbt[.]boot[.]Boot|sbt-launch"
  "dotnet:VBCSCompiler|/nodemode:|rzc[.]dll"
)

# Package caches the profiles fill, relative to home.
CACHES=(
  .cache/uv .cache/pip .cache/pypoetry .npm .local/share/pnpm .cache/yarn
  .yarn/berry .cache/node/corepack .m2 .gradle .nuget/packages .dotnet/tools
  .sbt .ivy2 .cache/coursier .cache/mill .cache/ms-playwright go/pkg/mod
  .cache/go-build .cache/nix
)

gap() { echo "GAP: $*"; }

now_ms() { echo $((${EPOCHREALTIME//[!0-9]/} / 1000)); }

# Seconds since a now_ms reading, to one decimal place.
since() {
  local ds=$((($(now_ms) - $1) / 100))
  echo "$((ds / 10)).$((ds % 10))"
}

# Profile names from profiles/*.md, cut to PREWARM_ONLY when it's set.
profiles() {
  local f p
  for f in "$PREWARM_RIG"/profiles/*.md; do
    p=$(basename "$f" .md)
    [[ $p == SCHEMA ]] && continue
    if [[ -n $PREWARM_ONLY && ,$PREWARM_ONLY, != *",$p,"* ]]; then continue; fi
    echo "$p"
  done
}

# specs <profile.md>: the devbox list from the front matter, one per line.
specs() {
  awk 'NR == 1 { if ($0 != "---") exit; next }
    $0 == "---" { exit }
    /^devbox:/ {
      sub(/^devbox:[ \t]*\[/, ""); sub(/\].*$/, "")
      n = split($0, a, ",")
      for (i = 1; i <= n; i++) { gsub(/^[ \t]+|[ \t]+$/, "", a[i]); if (a[i] != "") print a[i] }
    }' "$1"
}

# Last line of some output that isn't blank, cut to 160 characters.
last_line() { grep -v '^[[:space:]]*$' | tail -n 1 | cut -c 1-160; }

stage_login() {
  local out rc=0
  out=$(claude auth status --text 2>&1) || rc=$?
  echo "Claude login: $(head -n 1 <<<"$out")"
  if ((rc)); then
    gap "Claude isn't signed in inside the VM. Run framer login, which needs a browser on the host."
  fi
}

stage_images() {
  local img t out
  while read -r -u 3 img; do
    t=$(now_ms)
    if out=$(docker pull "$img" 2>&1); then
      echo "pulled $img ($(since "$t") s)"
    else
      gap "docker pull $img failed: $(last_line <<<"$out")"
    fi
  done 3< <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$PREWARM_RIG/vm/images")
}

# One devbox project per profile, from its front matter, so the packages a
# working repo adds on the day resolve to store paths already on disk. Each
# run starts the project over, so an @latest that moved fetches the new one.
stage_devbox() {
  local p dir log t
  local -a s
  mkdir -p "$PREWARM_STATE/logs"
  for p in $(profiles); do
    mapfile -t s < <(specs "$PREWARM_RIG/profiles/$p.md")
    if ((${#s[@]} == 0)); then
      echo "devbox $p: no packages in front matter"
      continue
    fi
    dir=$PREWARM_STATE/devbox/$p log=$PREWARM_STATE/logs/devbox-$p.log
    rm -rf "$dir" && mkdir -p "$dir"
    t=$(now_ms)
    if (cd "$dir" && devbox init && devbox add "${s[@]}" && devbox install) >"$log" 2>&1 </dev/null; then
      echo "devbox $p: ${s[*]} ($(since "$t") s)"
    else
      gap "devbox $p: couldn't install ${s[*]}: $(last_line <"$log")"
    fi
  done
  # The packages every new working repo starts with.
  dir=$PREWARM_STATE/devbox/template log=$PREWARM_STATE/logs/devbox-template.log
  rm -rf "$dir" && mkdir -p "$dir"
  cp "$PREWARM_RIG/templates/devbox/devbox.json" "$PREWARM_RIG/templates/devbox/devbox.lock" "$dir/"
  t=$(now_ms)
  if (cd "$dir" && devbox install) >"$log" 2>&1 </dev/null; then
    echo "devbox template: installed ($(since "$t") s)"
  else
    gap "devbox template: couldn't install: $(last_line <"$log")"
  fi
  outline_venv
}

# A venv with the tree-sitter wheels skills/framer-run/tree/outline.py pins,
# at the path outline.py looks for first. It's built with the VM's own
# python3, so it serves every working repo whatever uv the repo has. The
# uv cache route of testFramer-own.157 never took. It ran through the python
# devbox project, whose poetry init hook fails with no pyproject.toml.
outline_venv() {
  local tree=$PREWARM_RIG/skills/framer-run/tree venv=$FRAMER_OUTLINE_VENV
  local log=$PREWARM_STATE/logs/outline-venv.log t sample out
  local -a pins
  mapfile -t pins < <(cd "$tree" 2>/dev/null && python3 -c 'import outline; print("\n".join(outline.pins()))')
  ((${#pins[@]})) || { gap "outline venv: couldn't read the pins from $tree/outline.py"; return; }
  mkdir -p "$PREWARM_STATE/logs" "$(dirname "$venv")"
  t=$(now_ms)
  if ! { "$PREWARM_PYTHON" -m venv --clear "$venv" &&
    "$venv/bin/python3" -m pip install --quiet --disable-pip-version-check "${pins[@]}"; } >"$log" 2>&1 </dev/null; then
    gap "outline venv: couldn't build it, so Explore's branch trees fall back to line markers: $(last_line <"$log")"
    return
  fi
  sample=$(mktemp "${TMPDIR:-/tmp}/prewarm-outline.XXXXXX.py")
  printf 'def f(x):\n    if x:\n        return 1\n    return 2\n' >"$sample"
  out=$("$venv/bin/python3" "$tree/outline.py" "$sample" 2>>"$log" </dev/null)
  rm -f "$sample"
  if [[ $out == *'"name":"f"'* ]]; then
    echo "outline venv: ${pins[*]} at $venv ($(since "$t") s)"
  else
    gap "outline venv: built, but outline.py gave no outline, see $log"
  fi
}

# A hash of the files git tracks or would track in a sample, so a check.sh
# runs again only when its sample changed.
sample_hash() {
  local dir=$PREWARM_RIG/profiles/samples/$1
  git -C "$dir" ls-files -co --exclude-standard -z . |
    (cd "$dir" && xargs -0 -r sha256sum 2>/dev/null) | sha256sum | cut -c 1-16
}

stop_daemons() {
  local d name pat pids before stopped=()
  before=$(free -m | awk '/^Mem:/ {print $3}')
  for d in "${DAEMONS[@]}"; do
    name=${d%%:*} pat=${d#*:}
    pids=$(pgrep -u "$(id -u)" -f -- "$pat") || continue
    pkill -u "$(id -u)" -f -- "$pat"
    stopped+=("$name $(wc -w <<<"$pids")")
  done
  ((${#stopped[@]})) || return 0
  sleep 5
  for d in "${DAEMONS[@]}"; do pkill -9 -u "$(id -u)" -f -- "${d#*:}"; done
  echo "stopped build servers (${stopped[*]}), memory used $before MB before, $(free -m | awk '/^Mem:/ {print $3}') MB after"
}

stage_samples() {
  local p check hash stamp log t last h when n
  mkdir -p "$PREWARM_STATE/stamps" "$PREWARM_STATE/logs"
  for p in $(profiles); do
    check=$PREWARM_RIG/profiles/samples/$p/check.sh
    [[ -f $check ]] || continue
    hash=$(sample_hash "$p") stamp=$PREWARM_STATE/stamps/$p log=$PREWARM_STATE/logs/$p.log
    if [[ -z $PREWARM_FORCE && -f $stamp ]] && read -r h when n <"$stamp" && [[ $h == "$hash" ]]; then
      echo "check $p: unchanged since $when, $n unexpected then, skipped"
      continue
    fi
    echo "check $p: running profiles/samples/$p/check.sh"
    t=$(now_ms)
    timeout "$PREWARM_CHECK_TIMEOUT" bash "$check" </dev/null 2>&1 | tee "$log" |
      grep --line-buffered -E '^== |UNEXPECTED' | sed -u 's/^/  /'
    last=$(tail -n 1 "$log")
    if [[ $last =~ ^==\ ([0-9]+)\ unexpected$ ]]; then
      n=${BASH_REMATCH[1]}
      echo "$hash $(date +%F) $n" >"$stamp"
      if ((n)); then
        echo "check $p: $n unexpected, see $log ($(since "$t") s)"
      else
        echo "check $p: 0 unexpected ($(since "$t") s)"
      fi
    else
      rm -f "$stamp"
      gap "check.sh for $p stopped before its last line, see $log"
    fi
    stop_daemons
  done
}

# sut_steps <dir>: what a SUT's build tools fetch, from the files at its
# root, one step per line as
#   label|profile|extras|fetch command|offline command
# profile names the devbox project the step runs in. extras is a folder
# under vm/sut-extras copied into the SUT first, or "-". It holds the build
# plugins the rig adds on the day. scoverage's compiler plugin is built per
# exact Scala version, so the SUT's own version has to be fetched. Only the
# sbt steps have run against a SUT (testFramer-own.201). The rest mirror
# offline_cmds.
sut_steps() {
  local d=$1 gradle=gradle
  if [[ -f $d/build.sbt ]]; then
    echo 'sbt|scala|-|sbt --batch update Test/compile|COURSIER_MODE=offline sbt --batch Test/compile'
    echo 'sbt rig plugins|scala|sbt|sbt --batch coverage update|COURSIER_MODE=offline sbt --batch coverage update'
  fi
  if [[ -f $d/pom.xml ]]; then
    echo 'maven|java|-|mvn -B -q dependency:go-offline test-compile|mvn -B -o -q test-compile'
  fi
  if [[ -f $d/build.gradle || -f $d/build.gradle.kts ]]; then
    [[ -f $d/gradlew ]] && gradle=./gradlew
    echo "gradle|java|-|$gradle --console=plain testClasses|$gradle --offline --console=plain testClasses"
  fi
  if [[ -f $d/uv.lock ]]; then
    echo 'uv|python|-|uv sync -q --locked --all-groups|uv sync -q --locked --offline --all-groups'
  elif [[ -f $d/pyproject.toml || -f $d/setup.py ]]; then
    # A Python project with no lock, like one built by setup.py with a C
    # extension. Installing it fills uv's cache, build deps included, so a
    # fresh copy installs offline. Riskfolio-Lib got nothing before this.
    # The venv takes the profile's python3 by path: uv reads -p python3 as
    # any Python 3 and picked its own 3.15, which the 3.13 wheels don't fit.
    # The $(...) expands later, in the profile's environment.
    # shellcheck disable=SC2016
    echo 'pip|python|-|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q -p .venv -e . pytest pytest-cov|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q --offline -p .venv -e . pytest pytest-cov'
  elif [[ -f $d/requirements.txt ]]; then
    # shellcheck disable=SC2016
    echo 'pip|python|-|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q -p .venv -r requirements.txt pytest pytest-cov|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q --offline -p .venv -r requirements.txt pytest pytest-cov'
  fi
  if [[ -f $d/package-lock.json ]]; then
    echo 'npm|js|-|npm ci|npm ci --offline'
  fi
  if [[ -f $d/go.mod ]]; then
    echo 'go|go|-|go mod download|GOPROXY=off go build ./...'
  fi
  # Nix's plain bash has no compgen, so test the glob's first match.
  local f
  for f in "$d"/*.sln "$d"/*.csproj; do
    if [[ -f $f ]]; then
      echo 'dotnet|csharp|-|dotnet restore|dotnet restore --source ~/.nuget/packages'
      break
    fi
  done
  return 0
}

# sut_images <dir>: the images the SUT's CI and compose files name, one per
# line, as written. A value with a $ in it needs a variable the rig can't
# know, so the stage reports it as a gap. A Dockerfile's FROM lines build
# the SUT's own image, which tests rarely need, so they're left out.
sut_images() {
  local d=$1 f
  local -a files=()
  for f in "$d"/.github/workflows/*.yml "$d"/.github/workflows/*.yaml "$d"/.gitlab-ci.yml \
    "$d"/.circleci/config.yml "$d"/docker-compose*.yml "$d"/docker-compose*.yaml \
    "$d"/compose*.yml "$d"/compose*.yaml; do
    [[ -f $f ]] && files+=("$f")
  done
  ((${#files[@]})) || return 0
  sed -n -E "s/^[[:space:]]*(-[[:space:]]+)?(image|container):[[:space:]]*[\"']?([^\"'[:space:]#]+).*/\\3/p" \
    "${files[@]}" | sort -u
}

# The clone's folder name, from the last part of a URL or path.
sut_name() {
  local n=${1%/}
  n=${n%.git}
  echo "${n##*[/:]}"
}

# Kilobytes in the package caches that exist, to show what a fetch cost.
cache_kb() {
  local c
  local -a have=()
  for c in "${CACHES[@]}"; do [[ -e $HOME/$c ]] && have+=("$HOME/$c"); done
  if ((${#have[@]})); then
    du -sck "${have[@]}" 2>/dev/null | tail -n 1 | cut -f 1
  else
    echo 0
  fi
}

# An image's size as docker reports it, in MB.
image_mb() {
  local b
  b=$(docker image inspect --format '{{.Size}}' "$1" 2>/dev/null </dev/null) || b=
  [[ $b =~ ^[0-9]+$ ]] && echo "$((b / 1048576)) MB" || echo "size unknown"
}

# sut_run <clone> <profile> <extras> <log> <command>: run a command at the
# root of a fresh copy of the clone, in the profile's devbox project. The
# copy keeps .git, since some builds read it (sbt-git does), and it goes
# away after, so the build output costs no disk.
sut_run() {
  local src=$1 proj=$PREWARM_STATE/devbox/$2 extras=$3 log=$4 cmd=$5 copy rc=0
  if [[ ! -d $proj ]]; then
    echo "no devbox project for the $2 profile, so run the devbox stage with it" >"$log"
    return 1
  fi
  copy=$(mktemp -d "${TMPDIR:-/tmp}/prewarm-sut.XXXXXX")
  git clone -q "$src" "$copy/sut" >"$log" 2>&1 </dev/null || rc=1
  if ((rc == 0)) && [[ $extras != - ]]; then
    cp -R "$PREWARM_RIG/vm/sut-extras/$extras/." "$copy/sut/" >>"$log" 2>&1 || rc=1
  fi
  if ((rc == 0)); then
    # The profile's environment through shellenv, not devbox run. devbox's
    # Python plugin hook fails devbox run in a project with no venv, and
    # Riskfolio-Lib's install exited 1 with no output that way.
    (eval "$(devbox shellenv -c "$proj")" && cd "$copy/sut" && bash -c "$cmd") >>"$log" 2>&1 </dev/null || rc=1
  fi
  rm -rf "$copy"
  return "$rc"
}

# sut_spec <spec>: sets SUT_URL, SUT_REF, SUT_NAME and SUT_SRC from
# <url or path>[#<ref>].
sut_spec() {
  SUT_URL=${1%%#*} SUT_REF=''
  [[ $1 == *#* ]] && SUT_REF=${1#*#}
  SUT_NAME=$(sut_name "$SUT_URL")
  SUT_SRC=$PREWARM_SUT_DIR/$SUT_NAME
}

# Fetch what one SUT needs: a shallow clone, each build tool's dependency
# step in a copy of it, and the images its CI names. The clone is made new
# each run, so a branch that moved is followed.
sut_fetch() {
  local from log t before after line label profile extras fetch off img out
  local -a steps opts=(-q --depth 1)
  sut_spec "$1"
  log=$PREWARM_STATE/logs/sut-$SUT_NAME.log
  from=$SUT_URL
  [[ $from == /* ]] && from=file://$from
  [[ -n $SUT_REF ]] && opts+=(--branch "$SUT_REF")
  t=$(now_ms)
  rm -rf "$SUT_SRC"
  if ! git clone "${opts[@]}" "$from" "$SUT_SRC" >"$log" 2>&1 </dev/null; then
    gap "sut $SUT_NAME: couldn't clone $SUT_URL: $(last_line <"$log")"
    return
  fi
  echo "sut $SUT_NAME: cloned at $(git -C "$SUT_SRC" rev-parse --short=12 HEAD) ($(since "$t") s)"
  mapfile -t steps < <(sut_steps "$SUT_SRC")
  if ((${#steps[@]} == 0)); then
    gap "sut $SUT_NAME: no build file the rig knows at its root, so no dependencies were fetched"
  fi
  for line in "${steps[@]}"; do
    IFS='|' read -r label profile extras fetch off <<<"$line"
    log=$PREWARM_STATE/logs/sut-$SUT_NAME-${label// /-}.log
    before=$(cache_kb) t=$(now_ms)
    if sut_run "$SUT_SRC" "$profile" "$extras" "$log" "$fetch"; then
      after=$(cache_kb)
      echo "sut $SUT_NAME: $label: $fetch ($(since "$t") s, caches grew $(((after - before) / 1024)) MB)"
    else
      gap "sut $SUT_NAME: $label: $fetch failed, see $log: $(last_line <"$log")"
    fi
  done
  stop_daemons
  while read -r -u 3 img; do
    if [[ $img == *'$'* ]]; then
      gap "sut $SUT_NAME: CI names an image through a variable, $img, so pull it by hand"
      continue
    fi
    t=$(now_ms)
    if out=$(docker pull "$img" 2>&1 </dev/null); then
      echo "sut $SUT_NAME: pulled $img, $(image_mb "$img") ($(since "$t") s)"
    else
      gap "sut $SUT_NAME: docker pull $img failed: $(last_line <<<"$out")"
    fi
  done 3< <(sut_images "$SUT_SRC")
}

stage_sut() {
  local spec
  if [[ -z $PREWARM_SUT ]]; then
    echo "sut: none named"
    return
  fi
  mkdir -p "$PREWARM_SUT_DIR" "$PREWARM_STATE/logs"
  for spec in $PREWARM_SUT; do sut_fetch "$spec"; done
  df -h / | awk 'NR == 2 {print "sut: VM disk " $4 " free"}'
}

# With the network off, each step's offline command in a fresh copy of the
# clone, and each CI image in docker's store.
sut_offline() {
  local label profile extras fetch off log t img ok=true
  sut_spec "$1"
  if [[ ! -d $SUT_SRC/.git ]]; then
    gap "offline sut $SUT_NAME: no clone at $SUT_SRC, so run the sut stage first"
    return
  fi
  while IFS='|' read -r -u 3 label profile extras fetch off; do
    log=$PREWARM_STATE/logs/sut-$SUT_NAME-offline-${label// /-}.log t=$(now_ms)
    if sut_run "$SUT_SRC" "$profile" "$extras" "$log" "$off"; then
      echo "  $label: $off ($(since "$t") s)"
    else
      gap "offline sut $SUT_NAME: $off failed, see $log: $(last_line <"$log")"
      ok=false
    fi
  done 3< <(sut_steps "$SUT_SRC")
  stop_daemons
  while read -r -u 3 img; do
    [[ $img == *'$'* ]] && continue
    if ! docker image inspect "$img" >/dev/null 2>&1 </dev/null; then
      gap "offline sut $SUT_NAME: image $img isn't in the VM"
      ok=false
    fi
  done 3< <(sut_images "$SUT_SRC")
  if $ok; then echo "offline sut $SUT_NAME: ok"; fi
}

# Where Remote-SSH 0.124 looks for the CLI it bootstraps with and the server
# that CLI starts, for one VS Code commit. Its installer script names the
# first, and the CLI's own log names the second.
vscode_cli() { echo "$PREWARM_VSCODE_DIR/code-$1"; }
vscode_server() { echo "$PREWARM_VSCODE_DIR/cli/servers/Stable-$1/server"; }

# vscode_fetch <artifact> <name in archive> <dest>: download one tarball from
# the VS Code update service and move what it holds to dest. Nothing lands at
# dest unless the download and unpack both worked.
vscode_fetch() {
  local tmp ok=0
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/prewarm-vscode.XXXXXX")
  if curl -fsSL -o "$tmp/a.tgz" "$PREWARM_VSCODE_URL/commit:$PREWARM_VSCODE_COMMIT/$1/stable" </dev/null &&
    tar -xzf "$tmp/a.tgz" -C "$tmp" "$2"; then
    mkdir -p "$(dirname "$3")" && rm -rf "$3" && mv "$tmp/$2" "$3" || ok=1
  else
    ok=1
  fi
  rm -rf "$tmp"
  return $ok
}

# The VS Code server for the host's VS Code, so Remote-SSH finds it in the VM
# and fetches nothing on the day, plus the extensions in vm/vscode-extensions.
# A host VS Code update changes the commit, so pre-warm has to run again.
stage_vscode() {
  local c=$PREWARM_VSCODE_COMMIT cli server t ext ok=true log
  if [[ -z $c ]]; then
    gap "no VS Code on the host, so the VM has no VS Code server for Remote-SSH"
    return
  fi
  cli=$(vscode_cli "$c") server=$(vscode_server "$c")
  mkdir -p "$PREWARM_STATE/logs"
  if [[ ! -x $cli ]]; then
    t=$(now_ms)
    if vscode_fetch cli-alpine-x64 code "$cli"; then
      echo "VS Code CLI $c: downloaded ($(since "$t") s)"
    else
      gap "VS Code CLI $c: download failed"
      ok=false
    fi
  fi
  if [[ ! -x $server/bin/code-server ]]; then
    t=$(now_ms)
    if vscode_fetch server-linux-x64 vscode-server-linux-x64 "$server"; then
      echo "VS Code server $c: downloaded ($(since "$t") s)"
    else
      gap "VS Code server $c: download failed"
      ok=false
    fi
  fi
  $ok || return 0
  # The server's node needs nix-ld, so its own --version proves it runs.
  if [[ $("$cli" --version 2>&1) != *"$c"* ]]; then
    gap "VS Code CLI $c doesn't run: $("$cli" --version 2>&1 | last_line)"
    return
  fi
  if [[ $("$server/bin/code-server" --version 2>&1 | sed -n 2p) != "$c" ]]; then
    gap "VS Code server $c doesn't run: $("$server/bin/code-server" --version 2>&1 | last_line)"
    return
  fi
  while read -r -u 3 ext; do
    log=$PREWARM_STATE/logs/vscode-$ext.log t=$(now_ms)
    if "$server/bin/code-server" --extensions-dir "$PREWARM_VSCODE_DIR/extensions" \
      --install-extension "$ext" >"$log" 2>&1 </dev/null; then
      echo "VS Code extension $ext: installed ($(since "$t") s)"
    else
      gap "VS Code extension $ext: install failed: $(last_line <"$log")"
    fi
  done 3< <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$PREWARM_RIG/vm/vscode-extensions" 2>/dev/null)
  echo "VS Code server $c: ready"
}

# Start the VS Code server on a socket with the network off and ask for its
# version. The server's node, its native modules and nix-ld all have to work.
offline_vscode() {
  local c=$PREWARM_VSCODE_COMMIT server sock out='' t i
  [[ -n $c ]] || return 0
  server=$(vscode_server "$c")
  if [[ ! -x $server/bin/code-server ]]; then
    gap "offline vscode: no server for $c in the VM"
    return
  fi
  sock=$(mktemp -u "${TMPDIR:-/tmp}/prewarm-vscode.XXXXXX")
  t=$(now_ms)
  "$server/bin/code-server" --socket-path "$sock" --without-connection-token \
    --accept-server-license-terms >"$PREWARM_STATE/logs/vscode-offline.log" 2>&1 </dev/null &
  for ((i = 0; i < PREWARM_VSCODE_WAIT * 5; i++)); do
    out=$(curl -s -m 2 --unix-socket "$sock" http://localhost/version 2>/dev/null) && [[ -n $out ]] && break
    sleep 0.2
  done
  # code-server is a script that starts node, so stop the whole tree.
  pkill -f -- "--socket-path $sock" 2>/dev/null
  rm -f "$sock"
  if [[ $out == "$c" ]]; then
    echo "offline vscode: server started and answered ($(since "$t") s)"
  else
    gap "offline vscode: the server didn't answer, see $PREWARM_STATE/logs/vscode-offline.log"
  fi
}

# offline-rules <dev>: nftables rules that reject new outbound connections
# on the uplink, from the VM and from its containers. SSH in still works,
# because its packets belong to a connection that came in.
offline_rules() {
  cat <<EOF
table inet $OFFLINE_TABLE {
  chain block_out {
    type filter hook output priority filter; policy accept;
    oifname "$1" ct state new reject
  }
  chain block_fwd {
    type filter hook forward priority filter; policy accept;
    oifname "$1" ct state new reject
  }
}
EOF
}

offline_off() { sudo nft delete table inet "$OFFLINE_TABLE" </dev/null >/dev/null 2>&1 || true; }

offline_on() {
  local dev
  dev=$(ip route show default | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
  [[ -n $dev ]] || return 1
  offline_rules "$dev" | sudo nft -f -
}

net_answers() {
  curl -sS -m 5 -o /dev/null https://cache.nixos.org/nix-cache-info >/dev/null 2>&1 ||
    getent hosts github.com >/dev/null 2>&1
}

# The install-from-cache commands from each profile's Pre-warm section,
# plus a test run, as typed at the SUT root inside devbox.
offline_cmds() {
  case $1 in
    api) echo 'uvx --offline schemathesis@4.34.2 --version && hurl --version' ;;
    browser)
      echo 'cd py && uv sync -q --locked --offline && uv run --offline pytest -q'
      echo 'cd java && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 mvn -B -o -q test'
      echo 'cd dotnet && dotnet restore --source ~/.nuget/packages && dotnet test --no-restore'
      ;;
    chaos) echo 'toxiproxy-server -version && docker run --rm --pull never postgres:15-alpine postgres --version' ;;
    csharp) echo 'dotnet restore --source ~/.nuget/packages && dotnet test --no-restore' ;;
    data) echo 'postgres --version && sqlite3 --version && docker run --rm --pull never postgres:15-alpine postgres --version' ;;
    java)
      echo 'mvn -B -o test'
      echo 'gradle --offline test --console=plain'
      ;;
    js) echo 'npm ci --offline && npx vitest run' ;;
    llm) echo 'uv sync -q --locked --offline --all-groups && uv run --offline pytest -q' ;;
    python) echo 'uv sync -q --locked --offline && uv run --offline pytest -q' ;;
    scala)
      echo 'COURSIER_MODE=offline sbt --batch test'
      echo 'COURSIER_MODE=offline mill test'
      ;;
  esac
}

# offline_try <profile> <dir> <label> <command...>: run one check and report
# a failure as a gap. Prints nothing on success.
offline_try() {
  local p=$1 dir=$2 label=$3 out t
  shift 3
  t=$(now_ms)
  if out=$(cd "$dir" && "$@" 2>&1 </dev/null); then
    echo "  $label ($(since "$t") s)"
    return 0
  fi
  gap "offline $p: $label failed: $(last_line <<<"$out")"
  return 1
}

# project_copy <dir> <name>: devbox.json and devbox.lock alone in an empty
# directory, so devbox's own state can't vouch for paths the store lacks.
project_copy() {
  local dest
  dest=$(mktemp -d "${TMPDIR:-/tmp}/prewarm-$2-devbox.XXXXXX")
  cp "$1/devbox.json" "$dest/" 2>/dev/null
  cp "$1/devbox.lock" "$dest/" 2>/dev/null
  echo "$dest"
}

# A copy of a sample with only the files git tracks or would track, as a
# new working repo on the day would have.
fresh_copy() {
  local src=$PREWARM_RIG/profiles/samples/$1 dest
  dest=$(mktemp -d "${TMPDIR:-/tmp}/prewarm-$1.XXXXXX")
  git -C "$src" ls-files -co --exclude-standard -z . |
    (cd "$src" && tar --null -T - -cf - 2>/dev/null) | tar -C "$dest" -xf -
  echo "$dest"
}

OFFLINE_COPIES=()

stage_offline() {
  local p dir copy cmd ok
  trap 'offline_off; rm -rf "${OFFLINE_COPIES[@]}"' EXIT
  offline_off
  if ! offline_on; then
    gap "couldn't load the network block, so the offline checks were skipped"
    return
  fi
  if net_answers; then
    gap "the network block didn't hold, so the offline checks were skipped"
    return
  fi
  echo "network off: cache.nixos.org and DNS don't answer"
  mkdir -p "$PREWARM_STATE/logs"
  offline_vscode
  # devbox install, not devbox run, for the profile projects. Their init
  # hooks can fail with no project files, as poetry's does without a
  # pyproject.toml.
  if [[ -d $PREWARM_STATE/devbox/template ]]; then
    copy=$(project_copy "$PREWARM_STATE/devbox/template" template)
    OFFLINE_COPIES+=("$copy")
    offline_try template "$copy" "devbox install" devbox install && echo "offline template: ok"
  fi
  for p in $(profiles); do
    ok=true
    dir=$PREWARM_STATE/devbox/$p
    if [[ -d $dir ]]; then
      copy=$(project_copy "$dir" "$p")
      OFFLINE_COPIES+=("$copy")
      offline_try "$p" "$copy" "devbox install" devbox install || ok=false
    fi
    if [[ -d $PREWARM_RIG/profiles/samples/$p ]]; then
      copy=$(fresh_copy "$p")
      OFFLINE_COPIES+=("$copy")
      offline_try "$p" "$copy" "devbox install" devbox install || ok=false
      while read -r -u 3 cmd; do
        offline_try "$p" "$copy" "$cmd" devbox run -- "cd sut && $cmd" || ok=false
      done 3< <(offline_cmds "$p")
      stop_daemons
    fi
    if $ok; then echo "offline $p: ok"; fi
  done
  for p in $PREWARM_SUT; do sut_offline "$p"; done
}

stage_report() {
  local c f h when n
  echo "Cached in the VM:"
  for c in "${CACHES[@]}"; do
    [[ -e $HOME/$c ]] && printf '  ~/%-22s %s\n' "$c" "$(du -sh "$HOME/$c" 2>/dev/null | cut -f 1)"
  done
  if [[ -d /nix/.rw-store/upper ]]; then
    printf '  %-24s %s\n' "Nix store, VM layer" "$(sudo du -sh /nix/.rw-store/upper 2>/dev/null | cut -f 1)"
  fi
  echo "Docker:"
  docker system df 2>&1 | sed 's/^/  /'
  echo "Images: $(docker image ls -q 2>/dev/null | sort -u | wc -l)"
  echo "Sample checks:"
  for f in "$PREWARM_STATE"/stamps/*; do
    [[ -f $f ]] || continue
    read -r h when n <"$f"
    echo "  $(basename "$f"): ran $when, $n unexpected"
  done
  df -h / | awk 'NR == 2 {print "VM disk: " $3 " used, " $4 " free"}'
}

case ${1:-} in
  specs) specs "$2" ;;
  offline-rules) offline_rules "$2" ;;
  sut-steps) sut_steps "$2" ;;
  sut-images) sut_images "$2" ;;
  login | images | devbox | sut | samples | vscode | offline | report) "stage_$1" ;;
  *)
    echo "usage: lib/prewarm.sh login|images|devbox|sut|samples|vscode|offline|report" >&2
    echo "       lib/prewarm.sh specs <profile.md> | offline-rules <dev>" >&2
    echo "       lib/prewarm.sh sut-steps <dir> | sut-images <dir>" >&2
    exit 2
    ;;
esac

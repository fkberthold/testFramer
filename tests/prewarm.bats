#!/usr/bin/env bats
# Pre-warm. The stages in lib/prewarm.sh run against a small fixture rig with
# stub devbox, docker, claude and network tools, so nothing is downloaded and
# the VM isn't booted. prewarm.sh, the host side, talks to a stand-in VM
# through FRAMER_VM_SSH.

bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  PW="$ROOT/lib/prewarm.sh"
  load helpers
  isolate_home
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export PREWARM_RIG="$BATS_TEST_TMPDIR/rig" PREWARM_STATE="$BATS_TEST_TMPDIR/state"
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log" CHECK_LOG="$BATS_TEST_TMPDIR/check.log"
  make_rig
  make_stubs
}

# A rig with two profiles. python has a sample with a check.sh, go has none.
make_rig() {
  local r=$PREWARM_RIG
  mkdir -p "$r/profiles/samples/python/sut" "$r/vm" "$r/templates/devbox"
  cat > "$r/profiles/python.md" <<'EOF'
---
profile: python
kind: language
devbox: [python@3.13, uv@latest]
---
# Python profile

A line in the body that looks like front matter is ignored:
devbox: [nope@1]
EOF
  printf -- '---\nprofile: go\ndevbox: [go@1.26]   # a comment\n---\n# Go\n' > "$r/profiles/go.md"
  printf '# Profile schema\n' > "$r/profiles/SCHEMA.md"
  cat > "$r/profiles/samples/python/check.sh" <<'EOF'
#!/usr/bin/env bash
echo "ran python" >> "$CHECK_LOG"
echo "== uv project"
echo "uv run pytest -q"
echo "  exit 1, 5 ms: 1 failed  UNEXPECTED, wanted exit 0"
[[ -n ${CHECK_DIES:-} ]] && exit 3
echo "== ${CHECK_UNEXPECTED:-0} unexpected"
((${CHECK_UNEXPECTED:-0} == 0))
EOF
  echo '{"packages": ["python@3.13"]}' > "$r/profiles/samples/python/devbox.json"
  echo 'print(1)' > "$r/profiles/samples/python/sut/app.py"
  printf '.venv/\n' > "$r/profiles/samples/python/.gitignore"
  printf '# images\n\nbusybox:1.37\nexample/broken:1\n' > "$r/vm/images"
  echo '{"packages": ["jq@latest"]}' > "$r/templates/devbox/devbox.json"
  echo '{}' > "$r/templates/devbox/devbox.lock"
  git init -q "$r" && git -C "$r" add -A && git -C "$r" commit -qm rig
}

# Stubs log each call to STUB_LOG as "<name> <args>" with the working dir.
make_stubs() {
  local s=$BATS_TEST_TMPDIR/bin name
  mkdir -p "$s"
  for name in devbox docker claude nft curl getent; do
    cat > "$s/$name" <<EOF
#!/usr/bin/env bash
echo "$name \$* @ \$PWD" >> "\$STUB_LOG"
[[ $name == nft ]] && sed 's/^/  nft< /' >> "\$STUB_LOG"
case "$name \$1 \${2:-}" in
  "docker pull example/broken:1") exit 1 ;;
  "docker system df") echo "Images 2 1.5GB" ;;
  "claude auth status") echo "\${CLAUDE_STATUS:-Not logged in. Run claude auth login to authenticate.}"; [[ -n \${CLAUDE_STATUS:-} ]] ;;
  "curl "*|"getent "*) [[ -n \${NET_UP:-} ]] ;;
  "devbox run"*) [[ \${DEVBOX_FAIL:-} != run ]] ;;
  "devbox install"*) [[ \${DEVBOX_FAIL:-} != install ]] ;;
esac
EOF
    chmod +x "$s/$name"
  done
  # sudo runs its command, so sudo nft reaches the nft stub.
  printf '#!/usr/bin/env bash\nexec "$@"\n' > "$s/sudo"
  printf '#!/usr/bin/env bash\necho "default via 10.0.2.2 dev eth0"\n' > "$s/ip"
  chmod +x "$s/sudo" "$s/ip"
  export PATH="$s:$PATH"
}

@test "specs: reads the devbox list from front matter only" {
  run bash "$PW" specs "$PREWARM_RIG/profiles/python.md"
  [ "$status" -eq 0 ]
  [ "$output" = $'python@3.13\nuv@latest' ]
  run bash "$PW" specs "$PREWARM_RIG/profiles/go.md"
  [ "$output" = "go@1.26" ]
}

@test "images: pulls each listed image and names a failed pull as a gap" {
  run bash "$PW" images
  grep -q '^docker pull busybox:1.37 ' "$STUB_LOG"
  [ "$(grep -c '^docker pull' "$STUB_LOG")" -eq 2 ]
  [[ $output == *"pulled busybox:1.37"* ]]
  [[ $output == *"GAP: docker pull example/broken:1 failed"* ]]
}

@test "devbox: one project per profile from its front matter, plus the template" {
  run bash "$PW" devbox
  [ "$status" -eq 0 ]
  grep -q "^devbox add python@3.13 uv@latest @ $PREWARM_STATE/devbox/python$" "$STUB_LOG"
  grep -q "^devbox add go@1.26 @ $PREWARM_STATE/devbox/go$" "$STUB_LOG"
  grep -q "^devbox install @ $PREWARM_STATE/devbox/template$" "$STUB_LOG"
  [ -f "$PREWARM_STATE/devbox/template/devbox.lock" ]
  ! grep -q 'nope@1' "$STUB_LOG"
}

# A stand-in python for the outline venv. -m venv makes a venv whose python3
# logs its calls, and prints an outline of f when it runs outline.py.
outline_python() {
  local s=$BATS_TEST_TMPDIR/bin/pw-python
  cat > "$s" <<'SH'
#!/usr/bin/env bash
echo "pw-python $*" >> "$STUB_LOG"
[[ $1 == -m && $2 == venv ]] || exit 1
v=${!#}
mkdir -p "$v/bin"
cat > "$v/bin/python3" <<'IN'
#!/usr/bin/env bash
echo "venv-python $*" >> "$STUB_LOG"
[[ $* == *outline.py* ]] && echo '{"by":"tree-sitter 0.25.2","files":{"s.py":{"lang":"python","functions":[{"name":"f"}]}}}'
[[ ${PIP_FAIL:-} && $* == *"pip install"* ]] && { echo "no network" >&2; exit 1; }
exit 0
IN
chmod +x "$v/bin/python3"
SH
  chmod +x "$s"
  export PREWARM_PYTHON=$s FRAMER_OUTLINE_VENV=$BATS_TEST_TMPDIR/outline
  mkdir -p "$PREWARM_RIG/skills/framer-run/tree"
  cp "$ROOT"/skills/framer-run/tree/*.py "$PREWARM_RIG/skills/framer-run/tree/"
}

@test "devbox: builds the outline venv with the pinned tree-sitter wheels, and proves an outline runs (testFramer-own.164)" {
  outline_python
  pins=$(cd "$ROOT/skills/framer-run/tree" && python3 -c 'import outline; print(" ".join(outline.pins()))')
  run bash "$PW" devbox
  [ "$status" -eq 0 ]
  echo "$output"
  grep -qxF "pw-python -m venv --clear $FRAMER_OUTLINE_VENV" "$STUB_LOG"
  grep -qF "venv-python -m pip install --quiet --disable-pip-version-check $pins" "$STUB_LOG"
  grep -qE "^venv-python $PREWARM_RIG/skills/framer-run/tree/outline.py .*[.]py$" "$STUB_LOG"
  [[ $output == *"outline venv: tree-sitter==0.25.2"*"at $FRAMER_OUTLINE_VENV"* ]]
  # It needs no devbox project and no uv, so a go-only pre-warm builds it too.
  ! grep -q 'uv run' "$STUB_LOG"
  : > "$STUB_LOG"
  PREWARM_ONLY=go run bash "$PW" devbox
  grep -q "venv-python -m pip install" "$STUB_LOG"
}

@test "devbox: a failed outline venv is a gap that names the log" {
  outline_python
  PIP_FAIL=1 run bash "$PW" devbox
  [ "$status" -eq 0 ]
  [[ $output == *"GAP: outline venv: couldn't build it, so Explore's branch trees fall back to line markers: no network"* ]]
  ! grep -q "outline.py" "$STUB_LOG"
}

@test "samples: runs check.sh once, then skips it until a tracked file changes" {
  run bash "$PW" samples
  [ "$status" -eq 0 ]
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 1 ]
  [[ $output == *"== uv project"* ]]
  [[ $output == *"UNEXPECTED"* ]]
  [[ $output == *"check python: 0 unexpected"* ]]
  [ -f "$PREWARM_STATE/logs/python.log" ]

  run bash "$PW" samples
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 1 ]
  [[ $output == *"check python: unchanged"* ]]

  # Ignored output doesn't count as a change.
  mkdir -p "$PREWARM_RIG/profiles/samples/python/.venv" && touch "$PREWARM_RIG/profiles/samples/python/.venv/x"
  bash "$PW" samples
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 1 ]

  echo 'print(2)' > "$PREWARM_RIG/profiles/samples/python/sut/app.py"
  bash "$PW" samples
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 2 ]

  PREWARM_FORCE=1 bash "$PW" samples
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 3 ]
}

@test "samples: unexpected results are counted, and the run still counts as done" {
  CHECK_UNEXPECTED=2 run bash "$PW" samples
  [ "$status" -eq 0 ]
  [[ $output == *"check python: 2 unexpected, see $PREWARM_STATE/logs/python.log"* ]]
  [[ $output != *GAP* ]]
  run bash "$PW" samples
  [[ $output == *"check python: unchanged"*"2 unexpected"* ]]
}

@test "samples: a check.sh that stops before its last line is a gap and runs again" {
  CHECK_DIES=1 run bash "$PW" samples
  [[ $output == *"GAP: check.sh for python stopped before its last line"* ]]
  bash "$PW" samples
  [ "$(grep -c 'ran python' "$CHECK_LOG")" -eq 2 ]
}

@test "PREWARM_ONLY limits the stages to the named profiles" {
  PREWARM_ONLY=go bash "$PW" devbox
  PREWARM_ONLY=go bash "$PW" samples
  ! grep -q 'python@3.13' "$STUB_LOG"
  [ ! -f "$CHECK_LOG" ]
}

@test "login: reports a missing login as a gap and never tries to sign in" {
  run bash "$PW" login
  [ "$status" -eq 0 ]
  [[ $output == *"Claude login: Not logged in"* ]]
  [[ $output == *"GAP: Claude isn't signed in inside the VM"*"framer login"* ]]
  grep -q '^claude auth status' "$STUB_LOG"
  ! grep -q 'auth login' "$STUB_LOG"
}

@test "login: a signed-in VM is no gap" {
  CLAUDE_STATUS="Login method: Claude Max account" run bash "$PW" login
  [[ $output == *"Claude login: Login method: Claude Max account"* ]]
  [[ $output != *GAP* ]]
}

@test "offline-rules: new outbound connections on the uplink are rejected" {
  run bash "$PW" offline-rules eth0
  [ "$status" -eq 0 ]
  [[ $output == *"table inet framer_offline"* ]]
  grep -A3 'hook output' <<<"$output" | grep -q 'oifname "eth0" ct state new reject'
  grep -A3 'hook forward' <<<"$output" | grep -q 'oifname "eth0" ct state new reject'
  ! grep -q 'oifname "lo"' <<<"$output"
}

@test "offline: stops before any check when the network still answers" {
  NET_UP=1 run bash "$PW" offline
  [[ $output == *"GAP: the network block didn't hold"* ]]
  ! grep -q '^devbox ' "$STUB_LOG"
  grep -q 'delete table inet framer_offline' "$STUB_LOG"
}

@test "offline: checks each project and a fresh sample copy, then lifts the block" {
  bash "$PW" devbox
  : > "$STUB_LOG"
  mkdir -p "$PREWARM_RIG/profiles/samples/python/.venv"
  run bash "$PW" offline
  [ "$status" -eq 0 ]
  grep -q 'oifname "eth0" ct state new reject' "$STUB_LOG"
  # Each project installs again in an empty directory, so devbox's own state
  # can't vouch for paths the store lacks.
  grep -q "^devbox install @ .*/prewarm-go-devbox[.]" "$STUB_LOG"
  grep -q "^devbox install @ .*/prewarm-python-devbox[.]" "$STUB_LOG"
  ! grep -q "^devbox install @ $PREWARM_STATE/devbox/go$" "$STUB_LOG"
  grep -q '^devbox run -- cd sut && uv sync -q --locked --offline && uv run --offline pytest -q @ ' "$STUB_LOG"
  [[ $output == *"offline python: ok"* ]]
  [[ $output != *GAP* ]]
  tail -n 2 "$STUB_LOG" | grep -q 'delete table inet framer_offline'
}

@test "offline: a command that fails with the network off is a gap" {
  bash "$PW" devbox
  DEVBOX_FAIL=run run bash "$PW" offline
  [[ $output == *"GAP: offline python: uv sync -q --locked --offline"* ]]
  [[ $output != *"GAP: offline go"* ]]
  DEVBOX_FAIL=install run bash "$PW" offline
  [[ $output == *"GAP: offline go: devbox install failed"* ]]
}

@test "report: lists the caches that exist with their sizes" {
  mkdir -p "$HOME/.m2/repository" "$HOME/.cache/uv"
  head -c 2048 /dev/zero > "$HOME/.m2/repository/a.jar"
  run bash "$PW" report
  [ "$status" -eq 0 ]
  [[ $output == *"~/.m2"* ]]
  [[ $output == *"~/.cache/uv"* ]]
  [[ $output != *"~/.nuget/packages"* ]]
  [[ $output == *"Images 2 1.5GB"* ]]
}

@test "prewarm.sh: an unknown option prints usage and exits 2" {
  run "$ROOT/prewarm.sh" --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"usage: prewarm.sh"* ]]
}

@test "prewarm.sh: runs each stage in the VM in order, then lists the gaps" {
  export SSH_LOG="$BATS_TEST_TMPDIR/ssh.log" PREWARM_LOG="$BATS_TEST_TMPDIR/prewarm.log"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  cat > "$FRAMER_VM_SSH" <<'SH'
#!/usr/bin/env bash
echo "$1" >> "$SSH_LOG"
case $1 in
  *"tar -xf"*) cat > /dev/null ;;
  *"prewarm.sh login"*) echo "Claude login: Not logged in"; echo "GAP: Claude isn't signed in" ;;
  *"prewarm.sh images"*) echo "pulled busybox:1.37" ;;
esac
SH
  chmod +x "$FRAMER_VM_SSH"
  run "$ROOT/prewarm.sh" --keep-up --only python
  [ "$status" -eq 1 ]
  stages=$(grep -o 'prewarm.sh [a-z]*' "$SSH_LOG" | cut -d' ' -f2 | tr '\n' ' ')
  [ "$stages" = "login images devbox sut samples vscode offline report " ]
  grep 'prewarm.sh samples' "$SSH_LOG" | grep -q 'PREWARM_ONLY=python'
  [[ $output == *"Gaps:"*"Claude isn't signed in"* ]]
  [[ $output == *"left the VM up"* ]]
}

# A stand-in for update.code.visualstudio.com. curl -o <file> <url> copies a
# fake CLI or server tarball, built here, and logs the URL. A curl with
# --unix-socket answers the server's /version with VSCODE_ANSWER.
make_vscode_stubs() {
  local s=$BATS_TEST_TMPDIR/bin d=$BATS_TEST_TMPDIR/vsdl
  export VSCODE_COMMIT=8b640eef5a6c6089c029249d48efa5c99adf7d51 VSCODE_LOG=$BATS_TEST_TMPDIR/vscode.log
  mkdir -p "$d/cli" "$d/srv/vscode-server-linux-x64/bin"
  printf '#!/usr/bin/env bash\necho "code 1.119.0 (commit %s)"\n' "$VSCODE_COMMIT" > "$d/cli/code"
  cat > "$d/srv/vscode-server-linux-x64/bin/code-server" <<SH
#!/usr/bin/env bash
case \$1 in
  --version) printf '1.119.0\n%s\nx64\n' "$VSCODE_COMMIT" ;;
  --extensions-dir) echo "install \$4 into \$2" >> "$VSCODE_LOG" ;;
  *) echo "start \$*" >> "$VSCODE_LOG" ;;
esac
SH
  chmod +x "$d/cli/code" "$d/srv/vscode-server-linux-x64/bin/code-server"
  tar -czf "$d/cli.tgz" -C "$d/cli" code
  tar -czf "$d/srv.tgz" -C "$d/srv" vscode-server-linux-x64
  cat > "$s/curl" <<SH
#!/usr/bin/env bash
out='' url='' sock=''
while ((\$#)); do
  case \$1 in
    -o) out=\$2; shift ;;
    --unix-socket) sock=\$2; shift ;;
    -*) ;;
    *) url=\$1 ;;
  esac
  shift
done
echo "curl \$url" >> "$VSCODE_LOG"
if [[ -n \$sock ]]; then [[ -n \${VSCODE_ANSWER:-} ]] && echo "\$VSCODE_ANSWER"; exit 0; fi
[[ -n \${VSCODE_DL_FAIL:-} ]] && exit 22
case \$url in
  */cli-alpine-x64/stable) cp "$d/cli.tgz" "\$out" ;;
  */server-linux-x64/stable) cp "$d/srv.tgz" "\$out" ;;
  *) exit 22 ;;
esac
SH
  chmod +x "$s/curl"
  printf '# extensions\n\nms-python.python\n' > "$PREWARM_RIG/vm/vscode-extensions"
  export PREWARM_VSCODE_DIR=$BATS_TEST_TMPDIR/vscode-server
}

@test "vscode: no VS Code commit from the host is a gap" {
  run bash "$PW" vscode
  [ "$status" -eq 0 ]
  [[ $output == *"GAP: no VS Code on the host"* ]]
}

@test "vscode: puts the CLI and server for the host's commit where Remote-SSH looks" {
  make_vscode_stubs
  PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT run bash "$PW" vscode
  [ "$status" -eq 0 ]
  [[ $output != *GAP* ]]
  grep -qx "curl https://update.code.visualstudio.com/commit:$VSCODE_COMMIT/cli-alpine-x64/stable" "$VSCODE_LOG"
  grep -qx "curl https://update.code.visualstudio.com/commit:$VSCODE_COMMIT/server-linux-x64/stable" "$VSCODE_LOG"
  [ -x "$PREWARM_VSCODE_DIR/code-$VSCODE_COMMIT" ]
  [ -x "$PREWARM_VSCODE_DIR/cli/servers/Stable-$VSCODE_COMMIT/server/bin/code-server" ]
  grep -qx "install ms-python.python into $PREWARM_VSCODE_DIR/extensions" "$VSCODE_LOG"
  [[ $output == *"VS Code server $VSCODE_COMMIT: ready"* ]]
}

@test "vscode: a second run downloads nothing" {
  make_vscode_stubs
  PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT bash "$PW" vscode
  : > "$VSCODE_LOG"
  PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT run bash "$PW" vscode
  [[ $output != *GAP* ]]
  ! grep -q '^curl' "$VSCODE_LOG"
}

@test "vscode: a failed download is a gap and leaves nothing half installed" {
  make_vscode_stubs
  VSCODE_DL_FAIL=1 PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT run bash "$PW" vscode
  [[ $output == *"GAP: VS Code CLI $VSCODE_COMMIT: download failed"* ]]
  [[ $output == *"GAP: VS Code server $VSCODE_COMMIT: download failed"* ]]
  [ ! -e "$PREWARM_VSCODE_DIR/code-$VSCODE_COMMIT" ]
  [ ! -e "$PREWARM_VSCODE_DIR/cli/servers/Stable-$VSCODE_COMMIT" ]
}

@test "offline: the VS Code server must start and answer with the network off" {
  make_vscode_stubs
  PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT bash "$PW" vscode
  VSCODE_ANSWER=$VSCODE_COMMIT PREWARM_ONLY=none PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT run bash "$PW" offline
  [[ $output == *"offline vscode: server started and answered"* ]]
  [[ $output != *GAP* ]]
  grep -q '^start --socket-path ' "$VSCODE_LOG"
  PREWARM_ONLY=none PREWARM_VSCODE_COMMIT=$VSCODE_COMMIT PREWARM_VSCODE_WAIT=1 run bash "$PW" offline
  [[ $output == *"GAP: offline vscode: the server didn't answer"* ]]
}

@test "offline: no VS Code server in the VM is a gap when the host has VS Code" {
  PREWARM_ONLY=none PREWARM_VSCODE_DIR=$BATS_TEST_TMPDIR/none PREWARM_VSCODE_COMMIT=8b640eef5a6c6089c029249d48efa5c99adf7d51 run bash "$PW" offline
  [[ $output == *"GAP: offline vscode: no server"* ]]
}

@test "prewarm.sh: passes the host's VS Code commit to the VM" {
  export SSH_LOG="$BATS_TEST_TMPDIR/ssh.log" PREWARM_LOG="$BATS_TEST_TMPDIR/prewarm.log"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  printf '#!/usr/bin/env bash\necho "$1" >> "$SSH_LOG"\n[[ $1 == *"tar -xf"* ]] && cat > /dev/null\nexit 0\n' > "$FRAMER_VM_SSH"
  cat > "$BATS_TEST_TMPDIR/bin/code" <<'SH'
#!/usr/bin/env bash
printf '1.119.0\n8b640eef5a6c6089c029249d48efa5c99adf7d51\nx64\n'
SH
  chmod +x "$FRAMER_VM_SSH" "$BATS_TEST_TMPDIR/bin/code"
  run "$ROOT/prewarm.sh" --keep-up
  echo "$output"
  grep 'prewarm.sh vscode' "$SSH_LOG" | grep -q 'PREWARM_VSCODE_COMMIT=8b640eef5a6c6089c029249d48efa5c99adf7d51'
}

# A small sbt SUT in a git repo, with a CI file and a compose file that name
# images. The CI's matrix image can't be known without running CI.
make_sut() {
  SUT_REPO=$BATS_TEST_TMPDIR/src/demo-api
  mkdir -p "$SUT_REPO/project" "$SUT_REPO/.github/workflows"
  echo 'ThisBuild / scalaVersion := "3.3.8"' > "$SUT_REPO/build.sbt"
  echo 'sbt.version=1.13.1' > "$SUT_REPO/project/build.properties"
  cat > "$SUT_REPO/.github/workflows/ci.yml" <<'YML'
jobs:
  test:
    container: eclipse-temurin:17-jdk
    services:
      postgis:
        image: postgis/postgis:17-3.5   # the CI database
      other:
        image: "${{ matrix.db }}"
  lint:
    container:
      image: 'node:24-alpine'
YML
  printf 'services:\n  cache:\n    image: redis:7-alpine\n' > "$SUT_REPO/docker-compose.yml"
  git init -q -b main "$SUT_REPO" && git -C "$SUT_REPO" add -A && git -C "$SUT_REPO" commit -qm sut
  git -C "$SUT_REPO" checkout -qb rel && echo 'next' > "$SUT_REPO/NEXT"
  git -C "$SUT_REPO" add -A && git -C "$SUT_REPO" commit -qm rel && git -C "$SUT_REPO" checkout -q main
  mkdir -p "$PREWARM_RIG/vm/sut-extras" "$PREWARM_STATE/devbox/scala"
  cp -R "$ROOT/vm/sut-extras/sbt" "$PREWARM_RIG/vm/sut-extras/"
}

# devbox run -c runs its command, and shellenv gives an empty environment,
# so the sbt stub sees the SUT copy. sbt
# logs its args, folder, project files and COURSIER_MODE. docker image
# inspect knows every image but DOCKER_MISSING.
sut_stubs() {
  local s=$BATS_TEST_TMPDIR/bin
  mv "$s/devbox" "$s/devbox-base"
  mv "$s/docker" "$s/docker-base"
  cat > "$s/devbox" <<'SH'
#!/usr/bin/env bash
if [[ $1 == run && $2 == -q && $3 == -c ]]; then
  echo "devbox run -c $4 -- ${!#}" >> "$STUB_LOG"
  exec bash -c "${!#}"
fi
# The SUT steps take the profile's environment from shellenv. The stub's is
# empty, so the step runs with the test's PATH and its sbt stub.
if [[ $1 == shellenv && $2 == -c ]]; then
  echo "devbox shellenv -c $3" >> "$STUB_LOG"
  exit 0
fi
exec devbox-base "$@"
SH
  cat > "$s/sbt" <<'SH'
#!/usr/bin/env bash
echo "sbt $* @ $PWD [$(ls project | tr '\n' ' ')] mode=${COURSIER_MODE:-}" >> "$STUB_LOG"
[[ -z ${SBT_FAIL:-} || $* != *"$SBT_FAIL"* ]] || { echo "Error downloading scala3-compiler_3:3.3.8"; exit 1; }
SH
  cat > "$s/docker" <<'SH'
#!/usr/bin/env bash
if [[ $1 == image && $2 == inspect ]]; then
  echo "docker $* @ $PWD" >> "$STUB_LOG"
  [[ -n ${DOCKER_MISSING:-} && $* == *"$DOCKER_MISSING"* ]] && exit 1
  [[ $3 == --format ]] && echo 52428800
  exit 0
fi
exec docker-base "$@"
SH
  chmod +x "$s/devbox" "$s/docker" "$s/sbt"
  export PREWARM_SUT_DIR=$BATS_TEST_TMPDIR/suts TMPDIR=$BATS_TEST_TMPDIR/tmp
  mkdir -p "$TMPDIR"
}

@test "sut-steps: names each build tool's fetch and offline commands from the files at the root (testFramer-own.201)" {
  d=$BATS_TEST_TMPDIR/s
  mkdir -p "$d"
  run bash "$PW" sut-steps "$d"
  echo "$output"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  touch "$d/build.sbt"
  run bash "$PW" sut-steps "$d"
  [ "$output" = $'sbt|scala|-|sbt --batch update Test/compile|COURSIER_MODE=offline sbt --batch Test/compile\nsbt rig plugins|scala|sbt|sbt --batch coverage update|COURSIER_MODE=offline sbt --batch coverage update' ]
  rm "$d/build.sbt"
  touch "$d/build.gradle.kts" "$d/gradlew" "$d/uv.lock" "$d/App.csproj"
  run bash "$PW" sut-steps "$d"
  [[ $output == *'gradle|java|-|./gradlew --console=plain testClasses|./gradlew --offline --console=plain testClasses'* ]]
  [[ $output == *'uv|python|-|uv sync -q --locked --all-groups|'* ]]
  [[ $output == *'dotnet|csharp|-|dotnet restore|'* ]]
  [ "$(wc -l <<<"$output")" -eq 3 ]
  # A Python project with no lock installs itself, then a bare requirements
  # file. A uv.lock still wins.
  rm "$d/uv.lock"
  touch "$d/setup.py" "$d/requirements.txt"
  run bash "$PW" sut-steps "$d"
  [[ $output == *'pip|python|-|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q -p .venv -e . pytest pytest-cov|uv venv -q -p "$(command -v python3)" .venv && uv pip install -q --offline -p .venv -e . pytest pytest-cov'* ]]
  rm "$d/setup.py"
  run bash "$PW" sut-steps "$d"
  [[ $output == *'uv pip install -q -p .venv -r requirements.txt pytest pytest-cov|'* ]]
}

@test "sut-images: lists the images CI and compose files name, as written" {
  make_sut
  run bash "$PW" sut-images "$SUT_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = $'${{\neclipse-temurin:17-jdk\nnode:24-alpine\npostgis/postgis:17-3.5\nredis:7-alpine' ]
}

@test "sut: none named does nothing" {
  run bash "$PW" sut
  [ "$status" -eq 0 ]
  [ "$output" = "sut: none named" ]
}

@test "sut: clones the SUT, fetches its build's dependencies in a copy, and pulls its CI images" {
  make_sut
  sut_stubs
  PREWARM_SUT=$SUT_REPO run bash "$PW" sut
  echo "$output"
  [ "$status" -eq 0 ]
  [ -f "$PREWARM_SUT_DIR/demo-api/build.sbt" ]
  [[ $output == *"sut demo-api: cloned at "* ]]
  # The SUT's own step runs without the rig's plugins, the second with them,
  # each in a copy that keeps .git and goes away after.
  grep -q "^devbox shellenv -c $PREWARM_STATE/devbox/scala$" "$STUB_LOG"
  grep -q "^sbt --batch update Test/compile @ $TMPDIR/prewarm-sut[.].*/sut \[build.properties \] mode=$" "$STUB_LOG"
  grep -q "^sbt --batch coverage update @ .*/sut \[build.properties framer-prewarm.sbt \] mode=$" "$STUB_LOG"
  [ -z "$(ls "$TMPDIR")" ]
  [[ $output == *"sut demo-api: sbt: sbt --batch update Test/compile ("*" s, caches grew 0 MB)"* ]]
  grep -q '^docker pull postgis/postgis:17-3.5 ' "$STUB_LOG"
  grep -q '^docker pull eclipse-temurin:17-jdk ' "$STUB_LOG"
  grep -q '^docker pull redis:7-alpine ' "$STUB_LOG"
  [[ $output == *"sut demo-api: pulled postgis/postgis:17-3.5, 50 MB"* ]]
  [[ $output == *'GAP: sut demo-api: CI names an image through a variable, ${{, so pull it by hand'* ]]
  [ "$(grep -c '^GAP' <<<"$output")" -eq 1 ]
  [[ $output == *"sut: VM disk "*" free"* ]]
}

@test "sut: a #branch picks what gets cloned, and a second run clones it again" {
  make_sut
  sut_stubs
  PREWARM_SUT="$SUT_REPO#rel" run bash "$PW" sut
  [ -f "$PREWARM_SUT_DIR/demo-api/NEXT" ]
  PREWARM_SUT=$SUT_REPO run bash "$PW" sut
  [ ! -e "$PREWARM_SUT_DIR/demo-api/NEXT" ]
}

@test "sut: a failed fetch, a missing profile project and an unknown build are gaps" {
  make_sut
  sut_stubs
  SBT_FAIL=Test/compile PREWARM_SUT=$SUT_REPO run bash "$PW" sut
  [[ $output == *"GAP: sut demo-api: sbt: sbt --batch update Test/compile failed, see $PREWARM_STATE/logs/sut-demo-api-sbt.log: Error downloading scala3-compiler_3:3.3.8"* ]]
  [[ $output == *"sut demo-api: sbt rig plugins: sbt --batch coverage update ("* ]]
  rmdir "$PREWARM_STATE/devbox/scala"
  PREWARM_SUT=$SUT_REPO run bash "$PW" sut
  [[ $output == *"GAP: sut demo-api: sbt: sbt --batch update Test/compile failed, see "*": no devbox project for the scala profile"* ]]
  git -C "$SUT_REPO" rm -q build.sbt && git -C "$SUT_REPO" commit -qm 'no build'
  PREWARM_SUT=$SUT_REPO run bash "$PW" sut
  [[ $output == *"GAP: sut demo-api: no build file the rig knows at its root"* ]]
  PREWARM_SUT=$BATS_TEST_TMPDIR/src/nope run bash "$PW" sut
  [[ $output == *"GAP: sut nope: couldn't clone "* ]]
}

@test "offline: builds each named SUT from the caches in a fresh copy and finds its images" {
  make_sut
  sut_stubs
  PREWARM_SUT=$SUT_REPO bash "$PW" sut
  : > "$STUB_LOG"
  PREWARM_ONLY=none PREWARM_SUT=$SUT_REPO run bash "$PW" offline
  echo "$output"
  [ "$status" -eq 0 ]
  grep -q "^sbt --batch Test/compile @ $TMPDIR/prewarm-sut[.].*/sut \[build.properties \] mode=offline$" "$STUB_LOG"
  grep -q "^sbt --batch coverage update @ .*/sut \[build.properties framer-prewarm.sbt \] mode=offline$" "$STUB_LOG"
  grep -q '^docker image inspect postgis/postgis:17-3.5 ' "$STUB_LOG"
  ! grep -q '^docker pull' "$STUB_LOG"
  [[ $output == *"offline sut demo-api: ok"* ]]
  [[ $output != *GAP* ]]
  DOCKER_MISSING=postgis PREWARM_ONLY=none PREWARM_SUT=$SUT_REPO run bash "$PW" offline
  [[ $output == *"GAP: offline sut demo-api: image postgis/postgis:17-3.5 isn't in the VM"* ]]
  [[ $output != *"offline sut demo-api: ok"* ]]
  PREWARM_ONLY=none PREWARM_SUT=$BATS_TEST_TMPDIR/src/other run bash "$PW" offline
  [[ $output == *"GAP: offline sut other: no clone at $PREWARM_SUT_DIR/other, so run the sut stage first"* ]]
}

@test "prewarm.sh: --sut passes the SUT to the sut and offline stages, and refuses a host path" {
  export SSH_LOG="$BATS_TEST_TMPDIR/ssh.log" PREWARM_LOG="$BATS_TEST_TMPDIR/prewarm.log"
  export FRAMER_VM_SSH="$BATS_TEST_TMPDIR/fake-ssh"
  printf '#!/usr/bin/env bash\necho "$1" >> "$SSH_LOG"\n[[ $1 == *"tar -xf"* ]] && cat > /dev/null\nexit 0\n' > "$FRAMER_VM_SSH"
  chmod +x "$FRAMER_VM_SSH"
  run "$ROOT/prewarm.sh" --keep-up --sut github.com/o/demo-api --sut 'https://example.com/x/y#v1.2'
  [ "$status" -eq 0 ]
  grep 'prewarm.sh sut$' "$SSH_LOG" | grep -qF 'PREWARM_SUT=https://github.com/o/demo-api.git\ https://example.com/x/y.git#v1.2 '
  grep 'prewarm.sh offline$' "$SSH_LOG" | grep -qF 'PREWARM_SUT=https://github.com/o/demo-api.git\ '
  mkdir -p "$BATS_TEST_TMPDIR/local/.git"
  run "$ROOT/prewarm.sh" --sut "$BATS_TEST_TMPDIR/local"
  [ "$status" -eq 2 ]
  [[ $output == *"--sut takes a git URL"* ]]
}

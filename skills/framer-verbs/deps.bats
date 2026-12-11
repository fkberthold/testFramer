#!/usr/bin/env bats
# install-deps' npm and python bodies (testFramer-2fw.4). Installing the
# harness's test packages was improvised in every run with a property
# layer, with 3 pinning recipes, and broke cc-smoke-1's mutation copy.
# bp-pc2's e2e runner pip-installed into the shared .venv on every run
# (handoffs/evidence-2026-12-11/inv-b, rows 15 and 16).
#
# Everything installs offline: npm from local folders, as js-deps.bats does,
# and pip from a wheel this file builds. The SUT is a fixture made here.

setup() {
  V="$BATS_TEST_DIRNAME"
  D="$BATS_TEST_TMPDIR"
  R="$D/run"
  SD="$R/.framer/scripts"
  L="$R/.framer/logs/verbs/install-deps"
  unset ROOT VERB_SCRIPT HARNESS_JUNIT HARNESS_DIR HARNESS_RUN_ID NODE_OPTIONS NODE_PATH FRAMER_JS_DEPS \
    FRAMER_NPM FRAMER_UV PYTHONPATH VIRTUAL_ENV UV_PROJECT_ENVIRONMENT
  # The run's wrappers take the bodies from this checkout.
  export FRAMER_VERBS="$V"
  # npm installs from local folders only: no registry, no user config, its own cache.
  export npm_config_offline=true npm_config_cache="$D/npm-cache" npm_config_userconfig=/dev/null \
    npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
  mkdir -p "$R/sut" "$R/harness/unit" "$D/pkgs/fakeprop" "$D/pkgs/other" "$D/bin"
  printf '{"name": "fakeprop", "version": "1.0.0", "main": "index.js"}\n' > "$D/pkgs/fakeprop/package.json"
  printf 'module.exports = "held";\n' > "$D/pkgs/fakeprop/index.js"
  printf '{"name": "other", "version": "1.0.0", "main": "index.js"}\n' > "$D/pkgs/other/package.json"
  printf 'module.exports = 2;\n' > "$D/pkgs/other/index.js"
}

need_npm() { command -v node > /dev/null && command -v npm > /dev/null || skip "needs node and npm"; }

ship() { bash "$V/verbs.sh" ship install-deps "$1" "$SD" > /dev/null; }

# A package.json at $1 whose dependencies are the local packages named.
pkg() {
  local dir=$1 deps='' p
  shift
  for p in "$@"; do deps+="${deps:+, }\"$p\": \"file:$D/pkgs/$p\""; done
  mkdir -p "$dir"
  printf '{"name": "%s", "version": "1.0.0", "private": true, "dependencies": {%s}}\n' "$(basename "$dir")" "$deps" > "$dir/package.json"
}

# A pure-Python wheel of package $1 at version $2 in $D/wheels, built here.
wheel() {
  mkdir -p "$D/wheels"
  python3 - "$D/wheels" "$1" "$2" <<'PY'
import base64, hashlib, sys, zipfile
out, name, ver = sys.argv[1:4]
files = {f"{name}/__init__.py": f"VALUE = 'held {ver}'\n",
         f"{name}-{ver}.dist-info/METADATA": f"Metadata-Version: 2.1\nName: {name}\nVersion: {ver}\n",
         f"{name}-{ver}.dist-info/WHEEL": "Wheel-Version: 1.0\nGenerator: t\nRoot-Is-Purelib: true\nTag: py3-none-any\n"}
rec = f"{name}-{ver}.dist-info/RECORD"
with zipfile.ZipFile(f"{out}/{name}-{ver}-py3-none-any.whl", "w") as z:
    lines = []
    for p, t in files.items():
        b = t.encode()
        z.writestr(zipfile.ZipInfo(p, (2026, 1, 1, 0, 0, 0)), b)
        lines.append(f"{p},sha256={base64.urlsafe_b64encode(hashlib.sha256(b).digest()).rstrip(b'=').decode()},{len(b)}")
    z.writestr(zipfile.ZipInfo(rec, (2026, 1, 1, 0, 0, 0)), "\n".join(lines + [f"{rec},,"]) + "\n")
PY
}

# A requirements file at $1 that installs the packages named from $D/wheels.
reqs() {
  local f=$1 p
  shift
  printf -- '--no-index\n--find-links %s\n' "$D/wheels" > "$f"
  for p in "$@"; do echo "$p" >> "$f"; done
}

# tools.tsv's field $2 for tool $1.
tool() { awk -F'\t' -v t="$1" -v f="$2" '$1 == t { print $f }' "${3:-$L/tools.tsv}"; }

# Every file under sut/ with its size and time, to show nothing changed there.
sut_state() { find "$R/sut" -printf '%p %s %T@\n' | sort; }

@test "npm: with no lock npm install puts the SUT's packages in sut/, and tools.tsv lists npm and node with path, version and inside-root" {
  need_npm
  ship npm
  pkg "$R/sut" fakeprop
  run "$SD/install-deps" "$R"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$output" = "install-deps: ok, 2 tools in .framer/logs/verbs/install-deps/tools.tsv" ]
  [ -e "$R/sut/node_modules/fakeprop/index.js" ]
  # npm install wrote no lock into the SUT.
  [ ! -e "$R/sut/package-lock.json" ]
  grep -q '^install-deps: npm install in sut$' "$L/install.log"
  [ "$(cut -f1 "$L/tools.tsv")" = "$(printf 'npm\nnode')" ]
  [ "$(tool npm 2)" = "$(command -v npm)" ]
  [ "$(tool npm 3)" = "$(npm --version)" ]
  [ "$(tool node 3)" = "$(node --version | tr -d v)" ]
  # The host's tools aren't under the working repo.
  [ "$(tool node 4)" = no ]
  [ "$(awk -F'\t' '{ print NF }' "$L/tools.tsv" | sort -u)" = 4 ]
}

@test "npm: with a lock npm ci installs, and a lock out of step with package.json is not measured as a stale lock" {
  need_npm
  ship npm
  pkg "$R/sut" fakeprop
  (cd "$R/sut" && npm install --package-lock-only > /dev/null 2>&1)
  [ -f "$R/sut/package-lock.json" ]
  run "$SD/install-deps" "$R"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  grep -q '^install-deps: npm ci in sut$' "$L/install.log"
  [ -e "$R/sut/node_modules/fakeprop" ]
  pkg "$R/sut" fakeprop other
  run "$SD/install-deps" "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: stale lock: sut/package-lock.json disagrees with its package.json (Missing: other@1.0.0 from lock file)" ]
  grep -q '^not measured: stale lock' "$L/install.log"
}

@test "npm: a yarn lock with no npm lock, or no package.json, is not measured, and a copy's SUT is at its root" {
  need_npm
  ship npm
  run "$SD/install-deps" "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no package.json in sut" ]
  pkg "$R/sut" fakeprop
  : > "$R/sut/yarn.lock"
  run "$SD/install-deps" "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: sut/yarn.lock locks the SUT's packages and npm doesn't read it" ]
  [ ! -e "$R/sut/node_modules" ]
  # A copy, as mutinc.sh's inc/work: the SUT at its root.
  C="$D/copy"
  pkg "$C" fakeprop
  run "$SD/install-deps" "$C" --out "$D/out"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$D/out/install.log"; false; }
  [ -e "$C/node_modules/fakeprop" ]
  [ -s "$D/out/tools.tsv" ]
}

@test "npm --harness: the harness's packages go to harness/results/deps through js-deps.sh, never the SUT's or the harness's node_modules" {
  need_npm
  ship npm
  pkg "$R/sut"
  pkg "$R/harness" fakeprop
  pkg "$R/harness/unit" other
  before=$(sut_state)
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ -e "$R/harness/results/deps/node_modules/fakeprop" ]
  [ -e "$R/harness/results/deps/unit/node_modules/other" ]
  [ -s "$R/harness/results/deps/.js-deps.sha" ]
  [ ! -e "$R/harness/node_modules" ]
  [ ! -e "$R/harness/unit/node_modules" ]
  [ "$(sut_state)" = "$before" ]
  grep -q "js-deps: installed harness/package.json into $R/harness/results/deps with npm install" "$L/install.log"
  # Unchanged, it installs nothing again.
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ]
  ! grep -q 'js-deps: installed' "$L/install.log"
}

@test "npm --harness: a layer's lock out of step with its package.json is not measured as a stale lock" {
  need_npm
  ship npm
  pkg "$R/harness/unit" fakeprop
  (cd "$R/harness/unit" && npm install --package-lock-only > /dev/null 2>&1)
  pkg "$R/harness/unit" fakeprop other
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 2 ]
  # js-deps.sh copies the lock beside the deps folder, where this fixture's
  # relative file: links miss too, so npm may name either package first.
  [[ $output == "not measured: stale lock: harness/unit/package-lock.json disagrees with its package.json (Missing: "*"@1.0.0 from lock file)" ]]
}

@test "--system: a tool at the version named is a row, inside-root under the working repo, and one missing or at another version is not measured before anything installs" {
  need_npm
  ship npm
  pkg "$R/sut" fakeprop
  mkdir -p "$R/.devbox/bin"
  printf '#!/usr/bin/env bash\necho "faketool v3.2.1 (build 7)"\n' > "$R/.devbox/bin/faketool"
  chmod +x "$R/.devbox/bin/faketool"
  major=$(node --version | sed 's/^v\([0-9]*\).*/\1/')
  PATH="$R/.devbox/bin:$PATH" run "$SD/install-deps" "$R" --system faketool@3 --system "node@$major"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(grep -P '^faketool\t' "$L/tools.tsv")" = "$(printf 'faketool\t%s\t3.2.1\tyes' "$R/.devbox/bin/faketool")" ]
  [ "$(tool node 3 | cut -d. -f1)" = "$major" ]
  PATH="$R/.devbox/bin:$PATH" run "$SD/install-deps" "$R" --system faketool@3.2.1
  [ "$status" -eq 0 ]
  mv "$R/sut/node_modules" "$D/nm-before"
  PATH="$R/.devbox/bin:$PATH" run "$SD/install-deps" "$R" --system faketool@3.3
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: faketool@3.3 isn't on PATH: faketool there is 3.2.1 at $R/.devbox/bin/faketool" ]
  run "$SD/install-deps" "$R" --system nosuchtool@1
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: nosuchtool@1 isn't on PATH" ]
  [ ! -e "$R/sut/node_modules" ]
}

@test "--extra runs each command in the SUT's folder after the install, and one that fails exits 1" {
  need_npm
  ship npm
  pkg "$R/sut" fakeprop
  run "$SD/install-deps" "$R" --extra "pwd > $D/where" --extra "ls node_modules > $D/after"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cat "$D/where")" = "$R/sut" ]
  [ "$(cat "$D/after")" = fakeprop ]
  grep -qF "install-deps: extra in sut: pwd > $D/where" "$L/install.log"
  run "$SD/install-deps" "$R" --extra 'echo extra said this; exit 3'
  [ "$status" -eq 1 ]
  [ "$output" = "install-deps: failed: --extra exited 3: echo extra said this; exit 3, see .framer/logs/verbs/install-deps/install.log" ]
  grep -q '^extra said this$' "$L/install.log"
}

@test "the working repo's devbox env loads first, under the caller's PYTHONPATH, so its tools are the ones used and recorded" {
  ship python
  echo '{}' > "$R/devbox.json"
  mkdir -p "$R/.devbox/bin"
  printf '#!/usr/bin/env bash\necho "faketool 1.4.0"\n' > "$R/.devbox/bin/faketool"
  chmod +x "$R/.devbox/bin/faketool"
  # A devbox whose env puts its bin first and sets PYTHONPATH outright.
  printf '#!/usr/bin/env bash\n[[ $1 == shellenv ]] || exit 1\necho "export PATH=\\"%s:\\$PATH\\"; export PYTHONPATH=/devbox/pp"\n' "$R/.devbox/bin" > "$D/bin/devbox"
  chmod +x "$D/bin/devbox"
  printf 'PY_DEPS=true\n' > "$SD/install-deps.env"
  PATH="$D/bin:$PATH" PYTHONPATH=/caller run "$SD/install-deps" "$R" --harness --system faketool@1 --extra "echo \$PYTHONPATH > $D/pp"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(tool faketool 2)" = "$R/.devbox/bin/faketool" ]
  [ "$(tool faketool 4)" = yes ]
  [ "$(cat "$D/pp")" = /caller:/devbox/pp ]
}

@test "install-deps.env carries the repo's settings, and the proof passes on a call that installs" {
  need_npm
  ship npm
  pkg "$R/sut" fakeprop
  printf '#!/usr/bin/env bash\necho "$*" >> %q\nexec npm "$@"\n' "$D/npm-calls" > "$D/bin/npm-log"
  chmod +x "$D/bin/npm-log"
  printf 'NPM=%q\nNPM_ARGS="--ignore-scripts --loglevel=warn"\n' "$D/bin/npm-log" > "$SD/install-deps.env"
  printf '%s\n' "$R" --out "$D/proof" > "$SD/install-deps.proof"
  run "$SD/install-deps" --self-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "proof: pass 2 tool rows" ]
  [ "$(grep -v -- --version "$D/npm-calls")" = "install --include=dev --no-audit --no-fund --no-package-lock --ignore-scripts --loglevel=warn" ]
  [ "$(tool npm 2 "$D/proof/tools.tsv")" = "$D/bin/npm-log" ]
}

@test "python: with no uv.lock it makes TREE/.venv and installs the SUT's requirements with its pip" {
  ship python
  wheel fakehyp 1.0
  reqs "$R/sut/requirements.txt" fakehyp==1.0
  echo 'UV=no-such-uv' > "$SD/install-deps.env"
  run "$SD/install-deps" "$R"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  ls "$R"/.venv/lib/python*/site-packages/fakehyp/__init__.py
  grep -q '^install-deps: install -r requirements.txt in sut$' "$L/install.log"
  [ "$(cut -f1 "$L/tools.tsv")" = "$(printf 'python\npip')" ]
  [ "$(tool python 2)" = "$R/.venv/bin/python" ]
  [ "$(tool python 4)" = yes ]
  [[ $(tool pip 2) == "$R"/.venv/lib/python*/site-packages/pip ]]
  [ "$(tool pip 4)" = yes ]
  # --extra runs with the venv active.
  run "$SD/install-deps" "$R" --extra "python -c 'import fakehyp, sys; print(fakehyp.VALUE, sys.prefix)' > $D/extra"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(cat "$D/extra")" = "held 1.0 $R/.venv" ]
  # A poetry lock is not measured.
  : > "$R/sut/poetry.lock"
  run "$SD/install-deps" "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: sut/poetry.lock locks the SUT's packages and this body reads only uv.lock" ]
}

# Smoke run py-smoke-2 (humanize): a SUT versioned by hatch-vcs found no
# git root in the proof copy, and install-deps was written missing.
@test "python: a SUT folder with no .git builds with a pretend version, unless the repo's settings give one" {
  ship python
  wheel fakehyp 1.0
  reqs "$R/sut/requirements.txt" fakehyp==1.0
  echo 'UV=no-such-uv' > "$SD/install-deps.env"
  run "$SD/install-deps" "$R" --extra "printenv SETUPTOOLS_SCM_PRETEND_VERSION > $D/scm"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(cat "$D/scm")" = "0+framer" ]
  printf 'UV=no-such-uv\nSETUPTOOLS_SCM_PRETEND_VERSION=4.2\n' > "$SD/install-deps.env"
  run "$SD/install-deps" "$R" --extra "printenv SETUPTOOLS_SCM_PRETEND_VERSION > $D/scm"
  [ "$(cat "$D/scm")" = "4.2" ]
}

@test "python: with a uv.lock it runs uv sync --locked into TREE/.venv, and a lock uv refuses is not measured as a stale lock" {
  ship python
  : > "$R/sut/uv.lock"
  printf '[project]\nname = "s"\nversion = "1"\n' > "$R/sut/pyproject.toml"
  cat > "$D/bin/uv" <<'SH'
#!/usr/bin/env bash
[[ $1 == --version ]] && { echo "uv 0.9.9 (abc 2026-12-01)"; exit 0; }
echo "$* | $UV_PROJECT_ENVIRONMENT | $PWD" >> "$UV_CALLS"
if [[ -n ${UV_STALE:-} ]]; then
  echo 'error: The lockfile at `uv.lock` needs to be updated, but `--locked` was provided. To update the lockfile, run `uv lock`.' >&2
  exit 2
fi
mkdir -p "$UV_PROJECT_ENVIRONMENT/bin"
printf '#!/usr/bin/env bash\necho "Python 3.99.1"\n' > "$UV_PROJECT_ENVIRONMENT/bin/python"
chmod +x "$UV_PROJECT_ENVIRONMENT/bin/python"
SH
  chmod +x "$D/bin/uv"
  export UV_CALLS="$D/uv-calls"
  printf 'UV=%q\nUV_SYNC_ARGS=--all-extras\n' "$D/bin/uv" > "$SD/install-deps.env"
  run "$SD/install-deps" "$R"
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(cat "$UV_CALLS")" = "sync --locked --all-extras | $R/.venv | $R/sut" ]
  [ "$(printf '%s %s\n' "$(tool uv 3)" "$(tool python 3)")" = "0.9.9 3.99.1" ]
  UV_STALE=1 run "$SD/install-deps" "$R"
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: stale lock: sut/uv.lock disagrees with its pyproject.toml" ]
}

@test "python --harness: each harness requirements file goes with --target into harness/results/deps/py, never the venv, and again only when one changed" {
  ship python
  wheel fakehyp 1.0
  wheel fakehyp 2.0
  wheel fakeprop2 1.0
  python3 -m venv "$R/.venv"
  reqs "$R/harness/requirements.txt" fakehyp==1.0
  reqs "$R/harness/unit/requirements-test.txt" fakeprop2
  echo 'UV=no-such-uv' > "$SD/install-deps.env"
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  P="$R/harness/results/deps/py"
  [ "$(cat "$P/fakehyp/__init__.py")" = "VALUE = 'held 1.0'" ]
  [ -f "$P/fakeprop2/__init__.py" ]
  ! ls "$R"/.venv/lib/python*/site-packages/fakehyp
  grep -q "^install-deps: harness/unit/requirements-test.txt into harness/results/deps/py with pip$" "$L/install.log"
  [ "$(tool python 2)" = "$R/.venv/bin/python" ]
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ]
  grep -q 'unchanged since the last install' "$L/install.log"
  # A pin that changed replaces what's there.
  reqs "$R/harness/requirements.txt" fakehyp==2.0
  run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(cat "$P/fakehyp/__init__.py")" = "VALUE = 'held 2.0'" ]
}

@test "python --harness: uv installs for the venv's python, PY_DEPS wins over both, and with neither nor pip it is not measured" {
  ship python
  reqs "$R/harness/requirements.txt" fakehyp
  mkdir -p "$R/.venv/bin"
  # A venv python with no pip, as run 11's copy had (testFramer-own.204).
  printf '#!/usr/bin/env bash\n[[ $1 == --version ]] && { echo "Python 3.99.1"; exit 0; }\n[[ $1 == -c ]] && { echo 3.99; exit 0; }\necho "No module named pip" >&2; exit 1\n' > "$R/.venv/bin/python"
  chmod +x "$R/.venv/bin/python"
  printf '#!/usr/bin/env bash\n[[ $1 == --version ]] && { echo uv 0.9.9; exit 0; }\necho "$*" >> %q\n' "$D/uv-calls" > "$D/bin/uv"
  chmod +x "$D/bin/uv"
  FRAMER_UV="$D/bin/uv" run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; cat "$L/install.log"; false; }
  [ "$(cat "$D/uv-calls")" = "pip install --python $R/.venv/bin/python --target $R/harness/results/deps/py -r $R/harness/requirements.txt" ]
  rm "$R/harness/results/deps/py/.deps.sha"
  # PY_DEPS gets the deps folder and the file, as mutinc.sh's INC_DEPS.
  printf '#!/usr/bin/env bash\necho "$*" >> %q\n' "$D/pydeps" > "$D/bin/pydeps"
  chmod +x "$D/bin/pydeps"
  printf 'PY_DEPS=%q\n' "$D/bin/pydeps" > "$SD/install-deps.env"
  FRAMER_UV="$D/bin/uv" run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cat "$D/pydeps")" = "$R/harness/results/deps/py $R/harness/requirements.txt" ]
  [ "$(grep -c . "$D/uv-calls")" -eq 1 ]
  rm "$R/harness/results/deps/py/.deps.sha" "$SD/install-deps.env"
  PYTHON=no-such-python FRAMER_UV=no-such-uv run "$SD/install-deps" "$R" --harness
  [ "$status" -eq 2 ]
  [ "$output" = "not measured: no-such-uv isn't on PATH and no pip for python 3.99 ($R/.venv/bin/python)" ]
}

@test "each shipped body's header names its verb and tool, a proof, and only the settings it reads" {
  for b in "$V"/install-deps/*.sh "$V"/run-layer/*.sh; do
    verb=$(basename "$(dirname "$b")") tool=$(basename "$b" .sh)
    [ "$(sed -n 2p "$b")" = "# framer verb body: $verb on $tool" ]
    grep -q '^# proof: ' "$b"
    keys=$(sed -n 's/^# env: \([A-Z_]*\)=.*/\1/p' "$b")
    [ -n "$keys" ]
    for k in $keys; do
      grep -v '^#' "$b" | grep -qE "\\\$\\{?$k\\b" || { echo "$b reads no $k"; false; }
    done
  done
}

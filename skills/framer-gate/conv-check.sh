#!/usr/bin/env bash
# Run a bead's files the way the SUT's own repo would (testFramer-6w8.15).
# usage: conv-check.sh ROOT ID
#
# People will want the harness's tests merged into their repo. So each new
# file must pass their linter and their format check, and each new test must
# pass through their runner, from the path it will have there. In a scratch
# copy of the working repo at main, with the bead's changes on top, this
# lays every harness file at the home .framer/conventions.md maps it to
# (conventions.py lay). Then it runs the Lint and Format commands on the
# bead's files, and the Narrow command on the bead's test files, from the
# copy's sut/. With no Narrow line it takes a known form for the Framework.
#
# Each step prints `conv: <step> ok|fail|skip ...` with its command, and a
# failing step's output follows. Its whole output stays in
# .framer/logs/conv/<ID>.<step>.log. The last line sums it up.
# Exit 0 pass, 1 fail, 2 can't run: no conventions file, a file not done,
# no branch, no file at a mapped path, or no way to run only the new files.
# The gate goes on after a 2.
#
# Commands run under devbox when the root has a devbox.json, with
# .framer/test.env and each harness/support/*/env.sh sourced, as harness/run
# does. A Python SUT's import root in the copy goes first on PYTHONPATH, and
# UV_NO_SYNC keeps `uv run` from installing the copy into the shared venv.
set -uo pipefail

[[ $# -eq 2 ]] || { sed -n '3p' "$0" >&2; exit 2; }
ROOT=${1%/} ID=$2
[[ $ROOT == /* ]] || { echo "conv-check: ROOT must be an absolute path, got '$ROOT'" >&2; exit 2; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CV=$here/../framer-recon/conventions.py
JSDEPS=$(cd "$(dirname "${BASH_SOURCE[0]}")/../framer-recon" && pwd)/js-deps.sh
BR=bead/$ID
LG=$ROOT/.framer/logs

cant() { echo "conv: can't run, $1"; exit 2; }

[[ -f $ROOT/.framer/conventions.md ]] || cant "no .framer/conventions.md"
st=$(python3 "$CV" get "$ROOT" STATUS 2>/dev/null)
[[ ${st%% *} == "done" ]] || cant ".framer/conventions.md says STATUS: ${st:-nothing}"
git -C "$ROOT" rev-parse -q --verify "$BR" >/dev/null || cant "no branch $BR"

mkdir -p "$LG/conv"
S=$(mktemp -d "$LG/conv-$ID.XXXXXX") || cant "no scratch directory under $LG"
trap 'rm -rf "$S"' EXIT

# main's sut/ and harness/, then the bead's changes over them.
paths=(sut)
[[ -n $(git -C "$ROOT" ls-tree main -- harness) ]] && paths+=(harness)
git -C "$ROOT" archive main -- "${paths[@]}" | tar -x -C "$S" || cant "git archive of main failed"
bead=()
while IFS=$'\t' read -r how f; do
  [[ -n $f ]] || continue
  case $f in harness/* | sut/*) ;; *) continue ;; esac
  if [[ $how == D ]]; then
    rm -f "$S/$f"
    continue
  fi
  mkdir -p "$(dirname "$S/$f")"
  git -C "$ROOT" show "$BR:$f" > "$S/$f"
  [[ $(git -C "$ROOT" ls-tree "$BR" -- "$f" | cut -c1-6) == 100755 ]] && chmod +x "$S/$f"
  bead+=("$f")
done < <(git -C "$ROOT" diff --name-status --no-renames "main...$BR")
# Their deps live in the main checkout's sut/, such as node_modules.
for d in node_modules .venv; do
  [[ -e $ROOT/sut/$d && ! -e $S/sut/$d ]] && ln -s "$ROOT/sut/$d" "$S/sut/$d"
done

args=()
for f in "${bead[@]+"${bead[@]}"}"; do args+=(--bead "$f"); done
python3 "$CV" lay "$ROOT" "$S" "${args[@]+"${args[@]}"}" > "$S/lay.out" 2>&1
lay_rc=$?
grep -v '^main: ' "$S/lay.out"

files=()
while IFS= read -r t; do files+=("$t"); done < <(sed -n 's/^bead: .* -> //p' "$S/lay.out")
failed=()
[[ $lay_rc -eq 0 ]] || failed+=(collides)
if [[ ${#files[@]} -eq 0 ]]; then
  [[ ${#failed[@]} -eq 0 ]] || { echo "conv: fail ${failed[*]}"; exit 1; }
  grep -q '^unmapped: ' "$S/lay.out" && cant "no file at a mapped path"
  echo "conv: pass, nothing to check, every file stays in harness/"
  exit 0
fi

# The bead's test files, by the Test glob.
globs=$(python3 "$CV" get "$ROOT" "Test glob" 2>/dev/null | tr ',' ' ')
tests=()
for t in "${files[@]}"; do
  b=${t##*/} hit=''
  if [[ -n $globs ]]; then
    for g in $globs; do
      # shellcheck disable=SC2053 # g is a glob on purpose
      [[ $b == $g ]] && hit=1
    done
  elif [[ $b =~ ^test_.*\.py$|_test\.(py|go)$|\.(test|spec)\.[cm]?[jt]sx?$|Tests?\.(java|kt|scala|cs)$|Spec\.(scala|kt|groovy)$ ]]; then
    hit=1
  fi
  [[ -n $hit ]] && tests+=("$t")
done

# A command with {files} in place of the paths, or the paths at its end.
# {files,} joins them with commas, {classes} and {classes,} give each file's
# class name, as a JVM runner takes it. A JVM test file inside -Dtest= is a
# class name too, as Surefire wants: java-smoke-1's Narrow line,
# -Dtest={files,}, got paths, and Maven read each as a lifecycle phase
# (testFramer-2fw).
fill() {
  local cmd=$1 q='' c='' cl='' cc='' f b
  shift
  for f in "$@"; do
    b=${f##*/}
    b=${b%.*}
    printf -v f '%q' "$f"
    q+="${q:+ }$f" c+="${c:+,}$f" cl+="${cl:+ }$b" cc+="${cc:+,}$b"
  done
  if [[ $cmd == *'-Dtest={files,}'* || $cmd == *'-Dtest={files}'* ]]; then
    cmd=${cmd//-Dtest=\{files,\}/-Dtest=\{classes,\}}
    cmd=${cmd//-Dtest=\{files\}/-Dtest=\{classes,\}}
  fi
  # Any other -Dname={files} is one property, so its files join with commas.
  # java-smoke-2's Lint line, -Dcheckstyle.includes={files}, joined them
  # with spaces, and Maven read the second path as a goal.
  while [[ $cmd =~ (-D[A-Za-z0-9_.-]+=)\{files\} ]]; do
    cmd=${cmd/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}{files,}"}
  done
  if [[ $cmd == *'{files'* || $cmd == *'{classes'* ]]; then
    cmd=${cmd//\{files,\}/$c}
    cmd=${cmd//\{files\}/$q}
    cmd=${cmd//\{classes,\}/$cc}
    echo "${cmd//\{classes\}/$cl}"
  else
    echo "$cmd $q"
  fi
}

# Known forms for a runner, for a conventions file with no Narrow line.
narrow_for() {
  case ${1,,} in
    *vitest*) echo 'npx --no-install vitest run {files}' ;;
    *jest*) echo 'npx --no-install jest {files}' ;;
    *mocha*) echo 'npx --no-install mocha {files}' ;;
    *node:test* | *node\ --test* | node-test*) echo 'node --test {files}' ;;
    *pytest*) echo 'python3 -m pytest {files}' ;;
    *) return 1 ;;
  esac
}

# Run one step's command from the copy's sut/, as harness/run sets a layer up.
step() {
  local name=$1 cmd=$2 log=$LG/conv/$ID.$1.log rc
  cat > "$S/step.sh" <<EOF
export FRAMER_ROOT=$(printf '%q' "$ROOT") FRAMER_TREE=$(printf '%q' "$ROOT") FRAMER_SUT=$(printf '%q' "$S/sut")
export FRAMER_BEAD=$(printf '%q' "$ID") HARNESS_RUN_ID=$(printf '%q' "$ID-conv-$$")
export HARNESS_TREE=$(printf '%q' "$S") HARNESS_DIR=$(printf '%q' "$S/harness") HARNESS_RESULTS=$(printf '%q' "$S/harness/results")
export PYTHONDONTWRITEBYTECODE=1 UV_NO_SYNC=1
set +u
for f in "\$FRAMER_ROOT/.framer/test.env" "\$HARNESS_DIR"/support/*/env.sh; do [ -f "\$f" ] && . "\$f"; done
if [ -f "\$FRAMER_SUT/pyproject.toml" ] || [ -f "\$FRAMER_SUT/setup.py" ] || [ -f "\$FRAMER_SUT/setup.cfg" ]; then
  r=\$FRAMER_SUT
  for f in "\$FRAMER_SUT"/src/*/__init__.py "\$FRAMER_SUT"/src/*.py; do [ -f "\$f" ] && { r=\$FRAMER_SUT/src; break; }; done
  export PYTHONPATH="\$r\${PYTHONPATH:+:\$PYTHONPATH}"
fi
# The harness's own packages, such as a property tool their package.json
# lacks and the hand-back adds as a dev dependency (smoke run cc-smoke-2).
if [ -f "\$FRAMER_SUT/package.json" ] && { [ -f "\$HARNESS_DIR/package.json" ] || compgen -G "\$HARNESS_DIR/*/package.json" >/dev/null; }; then
  . $(printf '%q' "$JSDEPS") "\$HARNESS_DIR" $(printf '%q' "$LG/conv/deps") "\$FRAMER_SUT" "\$FRAMER_ROOT/sut" >&2 || echo "conv: some harness packages didn't install" >&2
fi
cd "\$FRAMER_SUT" || exit 2
$cmd
EOF
  mkdir -p "$S/harness/results"
  local run=(bash "$S/step.sh")
  if [[ -f $ROOT/devbox.json ]] && command -v devbox >/dev/null && [[ ${CONV_DEVBOX:-1} != 0 ]]; then
    run=(devbox run -q -c "$ROOT" -- bash "$S/step.sh")
  fi
  timeout -k 10 "${CONV_TIMEOUT:-300}" "${run[@]}" > "$log" 2>&1 < /dev/null
  rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "conv: $name ok: $cmd"
    # The runner's count, so the gate log shows what ran.
    [[ $name != run ]] || grep -E '[0-9]+ (passed|failed|passing|failing)|^# (tests|pass|fail) [0-9]+|^Tests:' "$log" | tail -n 3 | sed 's/^/  /'
  else
    echo "conv: $name fail exit $rc: $cmd"
    tail -n "${CONV_TAIL:-40}" "$log" | sed 's/^/  /'
    failed+=("$name")
  fi
}

# Lint and Format take source files only. A build or package file, such
# as a harness layer's pom.xml or package.json, isn't the linter's: in
# java-smoke-2 checkstyle got harness/component/pom.xml and failed.
srcs=()
for t in "${files[@]}"; do
  [[ ${t##*/} =~ \.(py|pyi|js|mjs|cjs|jsx|ts|mts|cts|tsx|java|kt|scala|groovy|go|rs|rb|cs|php|swift|c|h|cc|cpp|hpp)$ ]] && srcs+=("$t")
done
for s in lint format; do
  key=Lint
  [[ $s == format ]] && key=Format
  c=$(python3 "$CV" get "$ROOT" "$key" 2>/dev/null)
  case ${c,,} in
    '' | none | unknown) echo "conv: $s skip, ${c:-no $key line}" ;;
    *) if ((${#srcs[@]})); then step "$s" "$(fill "$c" "${srcs[@]}")"; else echo "conv: $s skip, no source file among the bead's files"; fi ;;
  esac
done

cant_run=''
if [[ ${#tests[@]} -eq 0 ]]; then
  echo "conv: run skip, no test files among the bead's files"
else
  n=$(python3 "$CV" get "$ROOT" Narrow 2>/dev/null)
  case ${n,,} in '' | none | unknown) n='' ;; esac
  if [[ -z $n ]]; then
    fw=$(python3 "$CV" get "$ROOT" Framework 2>/dev/null)
    n=$(narrow_for "${fw:-none}") || n=''
    [[ -n $n ]] || {
      echo "conv: run can't: no Narrow command, and ${fw%% *} has no known form"
      cant_run=1
    }
  fi
  [[ -z $n ]] || step run "$(fill "$n" "${tests[@]}")"
fi

if [[ ${#failed[@]} -gt 0 ]]; then
  echo "conv: fail ${failed[*]}"
  exit 1
fi
[[ -z $cant_run ]] || cant "no way to run only the new files"
echo "conv: pass"

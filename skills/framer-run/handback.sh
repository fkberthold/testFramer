#!/usr/bin/env bash
# Hand the run's tests back in the project's own layout (testFramer-6w8.16).
# usage: handback.sh ROOT
#
# People want the tests a run wrote merged into their own repo. In a fresh
# clone of the SUT at the tested commit (.framer/sut.env's SUT_COMMIT, from
# .framer/sut-src), this:
# 1. lays every harness file on main at its home, with conventions.py lay,
#    as the gate's conv-check does. home-<layer> picks beat Map lines.
#    Files merged under sut/ since the sut-import tag come along too.
# 2. turns rig plumbing into the project's own with handback.py rewrite:
#    each provenance block becomes one Source comment, FRAMER_SUT a path
#    from the test file, and a pinned bug a strict xfail citing its source.
# 3. adds the dev dependencies the tests need through agents/framer-handback.md,
#    run headless in a folder holding only the manifest, each at the version
#    the harness pins (testFramer-6w8.28). It keeps the edit only when
#    nothing but the new packages changed. Then the project's own package
#    manager installs them in the clone: npm, pnpm or yarn by the lock it
#    finds, which it updates, and for Python uv or pip into a folder the
#    entry point gets on PYTHONPATH. A failed install fails the hand-back.
# 4. commits that, with the updated lock, as one commit on
#    framer/tests-<date>, then runs the project's Entry point from the
#    clone, and Narrow on the new tests. It passes when their tests fail
#    only where recon's baseline (.framer/recon/tests.md) says they failed,
#    and every new test passes or fails as its strict marker expects. A
#    file the commit adds can't fail as a regression, since recon never ran it.
# 5. writes .framer/handback/: tests.patch (git format-patch of the commit),
#    tests.bundle (the branch, with the tested commit as its base),
#    SUMMARY.md, result, install.log, entry.log and new.log. A failed check
#    still writes them, with FAILED at the top of SUMMARY.md, and ./framer
#    pr refuses it.
#
# It logs a handback event either way. Exit 0 passed, 1 failed, 2 can't run.
# FRAMER_HANDBACK_CLAUDE stands in for claude. HANDBACK_TIMEOUT caps the
# entry point (default 1800 s), and HANDBACK_DEVBOX=0 skips devbox.
set -uo pipefail

[[ $# -eq 1 && -n $1 ]] || { sed -n '3p' "$0" >&2; exit 2; }
ROOT=$(cd "$1" 2>/dev/null && pwd) || { echo "handback: no directory $1" >&2; exit 2; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CV=$here/../framer-recon/conventions.py
HP=$here/handback.py
FR=$ROOT/.framer
OUT=$FR/handback
[[ -d $FR ]] || { echo "handback: $ROOT has no .framer, so it isn't a working repo" >&2; exit 2; }

mkdir -p "$FR/logs" "$OUT"
S=$(mktemp -d "$FR/logs/handback.XXXXXX") || { echo "handback: no scratch directory under $FR/logs" >&2; exit 2; }
# The agent works outside the working repo, so no CLAUDE.md or setting of
# the run's reaches it.
A=$(mktemp -d "${TMPDIR:-/tmp}/framer-handback.XXXXXX") || { echo "handback: no scratch directory for the agent" >&2; exit 2; }
trap 'rm -rf "$S" "$A"' EXIT
for f in tests.patch tests.bundle SUMMARY.md result install.log entry.log new.log generated.txt; do rm -f "$OUT/$f"; done
: > "$S/moved.tsv"
: > "$S/tests.tsv"

# Write SUMMARY.md and result, log the event, and exit: 2 when it couldn't
# run, else summary's 0 or 1.
finish() {
  local line rc
  line=$(python3 "$HP" summary "$ROOT" "$S" "$OUT")
  rc=$?
  echo "$line"
  (cd "$ROOT" && bash "$here/framer.sh" event handback "$line" > /dev/null 2>&1) || true
  [[ ${1:-} == cant ]] && exit 2
  exit "$rc"
}

cant() {
  printf '%s\n' "$1" > "$S/cant"
  echo "handback: can't run, $1"
  finish cant
}

# git in the clone, with the run's identity or a stand-in, as setup's import does.
cgit() {
  local name email
  name=$(git -C "$ROOT" config user.name 2> /dev/null) || name=testFramer
  email=$(git -C "$ROOT" config user.email 2> /dev/null) || email=framer@localhost
  git -C "$C" -c user.name="$name" -c user.email="$email" "$@"
}

[[ -f $FR/conventions.md ]] || cant "no .framer/conventions.md"
st=$(python3 "$CV" get "$ROOT" STATUS 2> /dev/null)
[[ ${st%% *} == "done" ]] || cant ".framer/conventions.md says STATUS: ${st:-nothing}"
entry=$(python3 "$CV" get "$ROOT" "Entry point" 2> /dev/null)
case ${entry,,} in '' | none | unknown) cant "no Entry point in .framer/conventions.md" ;; esac
narrow=$(python3 "$CV" get "$ROOT" Narrow 2> /dev/null)
case ${narrow,,} in '' | none | unknown) narrow='' ;; esac
[[ -f $FR/sut.env ]] || cant "no .framer/sut.env"
commit=$(sed -n 's/^SUT_COMMIT=//p' "$FR/sut.env" | tail -n 1)
url=$(sed -n 's/^SUT_URL=//p' "$FR/sut.env" | tail -n 1)
[[ -n $commit ]] || cant "no SUT_COMMIT in .framer/sut.env"
[[ -d $FR/sut-src ]] || cant "no .framer/sut-src, the SUT's history"
git -C "$ROOT" rev-parse -q --verify main > /dev/null || cant "no main branch"

branch=framer/tests-$(date +%Y-%m-%d)
C=$S/repo
workdir=$ROOT
# shellcheck disable=SC2088 # a path for the user to type on the host
[[ $ROOT == "$HOME"/* ]] && workdir="~/${ROOT#"$HOME"/}"
cat > "$S/info.env" <<EOF
CLONE=$C
COMMIT=$commit
URL=$url
BRANCH=$branch
ENTRY=$entry
NARROW=$narrow
TIMEOUT=${HANDBACK_TIMEOUT:-1800}
WORKDIR=$workdir
EOF

# A plain local clone copies the objects sut-src holds. Its filter left out
# old file contents, but the tested commit's files were checked out once,
# so they're all there and nothing is fetched.
git clone -q --no-checkout "$FR/sut-src" "$C" > "$S/clone.log" 2>&1 ||
  cant "git clone of .framer/sut-src failed: $(tail -n 1 "$S/clone.log")"
git -C "$C" checkout -q -b "$branch" "$commit" >> "$S/clone.log" 2>&1 ||
  cant "no commit $commit in .framer/sut-src: $(tail -n 1 "$S/clone.log")"

# 1. main's harness files at their homes, laid into the clone.
T=$S/tree
mkdir -p "$T"
[[ -n $(git -C "$ROOT" ls-tree main -- harness) ]] || cant "main has no harness/"
git -C "$ROOT" archive main -- harness | tar -x -C "$T" || cant "git archive of main's harness/ failed"
ln -s "$C" "$T/sut"
args=()
while IFS= read -r -d '' f; do args+=(--bead "$f"); done < <(cd "$T" && find harness -type f ! -path '*/__pycache__/*' -print0 | sort -z)
python3 "$CV" lay "$ROOT" "$T" "${args[@]+"${args[@]}"}" > "$S/lay.out" 2>&1
sed -n 's/^bead: \(harness\/.*\) -> \(.*\)$/\1\t\2/p' "$S/lay.out" >> "$S/moved.tsv"
if git -C "$ROOT" rev-parse -q --verify refs/tags/sut-import > /dev/null; then
  while IFS=$'\t' read -r how f; do
    [[ $how == A || $how == M ]] && [[ $f == sut/* ]] || continue
    mkdir -p "$(dirname "$C/${f#sut/}")"
    git -C "$ROOT" show "main:$f" > "$C/${f#sut/}"
    printf '%s\t%s\n' "$f" "${f#sut/}" >> "$S/moved.tsv"
  done < <(git -C "$ROOT" diff --name-status --no-renames sut-import main -- sut)
fi
[[ -s $S/moved.tsv ]] || cant "no harness file has a home in their repo, see the Map in .framer/conventions.md"

# 2. The rig's plumbing out, each test's source in.
python3 "$HP" rewrite "$ROOT" "$C" "$S/moved.tsv" "$S/tests.tsv" > "$S/rewrite.out" 2>&1
sed -n 's/^left: //p' "$S/rewrite.out" > "$S/notes.txt"
grep -v '^left: ' "$S/rewrite.out" | sed 's/^/handback: /' >&2

# The new test files, by the Test glob or the usual names, as conv-check finds them.
globs=$(python3 "$CV" get "$ROOT" "Test glob" 2> /dev/null | tr ',' ' ')
while IFS=$'\t' read -r _ t; do
  b=${t##*/} hit=''
  if [[ -n $globs ]]; then
    for g in $globs; do
      # shellcheck disable=SC2053 # g is a glob on purpose
      [[ $b == $g ]] && hit=1
    done
  elif [[ $b =~ ^test_.*\.py$|_test\.(py|go)$|\.(test|spec)\.[cm]?[jt]sx?$|Tests?\.(java|kt|scala|cs)$|Spec\.(scala|kt|groovy)$ ]]; then
    hit=1
  fi
  [[ -n $hit ]] && echo "$t"
done < "$S/moved.tsv" > "$S/new-tests.txt"

# 3. Dev dependencies, one agent call per manifest, each at the harness's version.
add_deps() {
  local m=$1 base=${1##*/} dir claude=${FRAMER_HANDBACK_CLAUDE:-claude} sys prompt why p
  shift
  dir=$A/$(printf '%s' "$m" | tr '/' '_')
  mkdir -p "$dir"
  cp "$C/$m" "$dir/$base"
  if ! command -v "$claude" > /dev/null; then
    echo "Not added: no claude here to run the agent. Add to $m by hand: $*"
    return
  fi
  sys=$(awk 'NR == 1 && /^---$/ { f = 1; next } f && /^---$/ { f = 0; next } !f' "$here/../../agents/framer-handback.md" 2> /dev/null)
  prompt="Add these packages as dev dependencies in $base, in its own format and in its dev or test group if it has one, each at the version written after its name: $*. Change nothing else. Don't run any command."
  (cd "$dir" && timeout -k 10 "${HANDBACK_AGENT_SECONDS:-300}" env -u CLAUDECODE "$claude" -p --model sonnet \
    --tools Read,Edit --allowedTools Read,Edit --permission-mode dontAsk --setting-sources user --strict-mcp-config \
    --no-session-persistence --max-budget-usd 1.00 --append-system-prompt "$sys" "$prompt") \
    > "$S/agent-${base}.log" 2>&1 < /dev/null
  if why=$(python3 "$HP" depcheck "$C/$m" "$dir/$base" "$@"); then
    if cmp -s "$C/$m" "$dir/$base"; then
      echo "Not added: the agent changed nothing. Add to $m by hand: $*"
    else
      cp "$dir/$base" "$C/$m"
      for p in "$@"; do printf '%s\t%s\n' "$m" "$p"; done >> "$S/pkgs.tsv"
      echo "Added to $m: $*"
    fi
  else
    echo "Not added: $why. Add to $m by hand: $*"
  fi
}
python3 "$HP" deps "$C" "$T" "$S/moved.tsv" > "$S/deps.tsv" 2> "$S/deps.err"
# A third column says why a package can't be added.
awk -F'\t' '$3 != "" { printf "Not added: %s, %s. Add it by hand.\n", $2, $3 }' "$S/deps.tsv" > "$S/deps.txt"
: > "$S/pkgs.tsv"
while IFS= read -r m; do
  mapfile -t pk < <(awk -F'\t' -v m="$m" '$1 == m && $3 == "" { print $2 }' "$S/deps.tsv")
  add_deps "$m" "${pk[@]}" >> "$S/deps.txt"
done < <(awk -F'\t' '$1 != "" && $3 == "" && !seen[$1]++ { print $1 }' "$S/deps.tsv")
js_new=$(awk -F'\t' '$1 == "package.json"' "$S/pkgs.tsv")
mapfile -t py_new < <(awk -F'\t' '$1 != "package.json" { print $2 }' "$S/pkgs.tsv")

# Their deps were installed once, in the run's sut/ or root, as conv-check
# finds them. An install below changes node_modules, so then the clone gets
# a copy of the run's, never a link to it.
for d in node_modules .venv; do
  for from in "$ROOT/sut/$d" "$ROOT/$d"; do
    [[ -e $from && ! -e $C/$d ]] || continue
    if [[ $d == node_modules && -n $js_new ]]; then
      { mkdir -p "$C/$d" && cp -R "$from/." "$C/$d/"; } 2>> "$S/copy.log" || true
    else
      ln -s "$from" "$C/$d"
    fi
  done
done

# Source files the SUT's install generates and git ignores, as the
# _version.py hatch-vcs writes, exist in the run's sut/ and in any checkout a
# developer installed, but not in a fresh clone. Each one goes to the same
# path in the clone. In smoke run py-smoke-2 (humanize) the clone had no
# humanize/_version.py, so their own tests failed to import (testFramer-2fw).
git -C "$ROOT/sut" ls-files --others --ignored --exclude-standard -z 2>> "$S/copy.log" |
  while IFS= read -r -d '' g; do
    case /$g in
      */.venv/* | */venv/* | */node_modules/* | */__pycache__/* | */build/* | */dist/* | */.tox/* | */.pytest_cache/* | */.mypy_cache/*) continue ;;
    esac
    case $g in *.py | *.pyi) ;; *) continue ;; esac
    [[ -e $C/$g || ! -d $C/$(dirname "$g") ]] && continue
    cp "$ROOT/sut/$g" "$C/$g" && echo "generated: $g" >> "$OUT/generated.txt"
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

# Run one command from the clone's root with the run's test.env, as their
# own checkout would run it, under devbox when the root has one.
in_clone() {
  local name=$1 cmd=$2 log=$3 rc
  cat > "$S/$name.sh" <<EOF
export FRAMER_ROOT=$(printf '%q' "$ROOT") FRAMER_TREE=$(printf '%q' "$ROOT")
export PYTHONDONTWRITEBYTECODE=1 UV_NO_SYNC=1
set +u
[ -f "\$FRAMER_ROOT/.framer/test.env" ] && . "\$FRAMER_ROOT/.framer/test.env"
C=$(printf '%q' "$C") PD=$(printf '%q' "$S/pydeps")
[ -d "\$PD" ] && export PYTHONPATH="\$PD\${PYTHONPATH:+:\$PYTHONPATH}"
if [ -f "\$C/pyproject.toml" ] || [ -f "\$C/setup.py" ] || [ -f "\$C/setup.cfg" ]; then
  r=\$C
  for f in "\$C"/src/*/__init__.py "\$C"/src/*.py; do [ -f "\$f" ] && { r=\$C/src; break; }; done
  export PYTHONPATH="\$r\${PYTHONPATH:+:\$PYTHONPATH}"
fi
cd "\$C" || exit 2
$cmd
EOF
  local run=(bash "$S/$name.sh")
  if [[ -f $ROOT/devbox.json ]] && command -v devbox > /dev/null && [[ ${HANDBACK_DEVBOX:-1} != 0 ]]; then
    run=(devbox run -q -c "$ROOT" -- bash "$S/$name.sh")
  fi
  timeout -k 10 "${HANDBACK_TIMEOUT:-1800}" "${run[@]}" > "$log" 2>&1 < /dev/null
  rc=$?
  echo "$rc" > "$S/$name.rc"
}

# Their package manager installs what step 3 added, before the commit, so
# the commit holds the lock it updates. In smoke run cc-smoke-2 npm test ran
# with fast-check in package.json and not installed, and every test that
# imported it failed.
cmds=() shows=() lock='' pm=''
if [[ -n $js_new ]]; then
  if [[ -f $C/pnpm-lock.yaml ]]; then
    pm=pnpm lock=pnpm-lock.yaml show="pnpm install --no-frozen-lockfile" cmd=$show
  elif [[ -f $C/yarn.lock ]]; then
    pm=yarn lock=yarn.lock show="yarn install" cmd="YARN_ENABLE_IMMUTABLE_INSTALLS=false yarn install"
  else
    pm=npm show="npm install --no-audit --no-fund --prefer-offline"
    for f in npm-shrinkwrap.json package-lock.json; do [[ -f $C/$f ]] && { lock=$f; break; }; done
    # With no lock in their repo, npm writes none either.
    [[ -n $lock ]] || show+=" --no-package-lock"
    cmd=$show
  fi
  cmds+=("{ $cmd; }") shows+=("$show")
fi
if [[ ${#py_new[@]} -gt 0 ]]; then
  q=''
  for p in "${py_new[@]}"; do printf -v p '%q' "$p"; q+=" $p"; done
  pd=$(printf '%q' "$S/pydeps")
  # The interpreter their venv holds, else the one the entry point's PATH gives.
  cmds+=("{ py=\$(command -v python3); [ -x .venv/bin/python ] && py=\$PWD/.venv/bin/python; if command -v uv > /dev/null; then uv pip install --python \"\$py\" --target $pd$q; else \"\$py\" -m pip install --disable-pip-version-check --target $pd$q; fi; }")
  shows+=("pip install --target <a folder on the entry point's PYTHONPATH>$q")
fi
if [[ ${#cmds[@]} -gt 0 ]]; then
  show=${shows[0]} cmd=${cmds[0]}
  for ((i = 1; i < ${#cmds[@]}; i++)); do show+=" and ${shows[i]}" cmd+=" && ${cmds[i]}"; done
  printf 'SHOW=%s\n' "$show" > "$S/install.env"
  echo "handback: installing what step 3 added, $show"
  in_clone install "$cmd" "$OUT/install.log"
fi

# 4. One commit, with the lock the install updated, then their entry point on it.
cut -f2 "$S/moved.tsv" > "$S/add.list"
cgit add -u
# Forced, since their .gitignore may skip a path the Map gives.
cgit add -f --pathspec-from-file="$S/add.list"
if [[ -n $lock && -f $C/$lock ]]; then
  cgit add -- "$lock"
  cgit diff --cached --quiet -- "$lock" || printf 'LOCK=%s\nLOCK_BY=%s install\n' "$lock" "$pm" >> "$S/install.env"
fi
n=$(grep -c . "$S/new-tests.txt")
cgit commit -q -m "Add $n test files from a testFramer run" \
  -m "$(printf '%s\n' "Each test names its source in a comment above it: the doc, docstring," \
    "commit or issue its expected value comes from. Bugs the run found stay" \
    "as strict expected failures, so each one fails once the bug is fixed.")" \
  > "$S/commit.log" 2>&1 || cant "the commit failed: $(tail -n 1 "$S/commit.log")"
git -C "$C" diff --name-only --diff-filter=A "$commit" "$branch" > "$S/added.txt" 2> /dev/null

irc=$(cat "$S/install.rc" 2> /dev/null || echo 0)
if [[ $irc == 0 ]]; then
  echo "handback: $n test files on $branch, running $entry"
  in_clone entry "$entry" "$OUT/entry.log"
  if [[ -n $narrow && $n -gt 0 ]]; then
    mapfile -t nt < "$S/new-tests.txt"
    in_clone new "$(fill "$narrow" "${nt[@]}")" "$OUT/new.log"
  fi
else
  echo "handback: the install exited $irc, so $entry didn't run"
fi

# 5. The patch and the bundle, whatever the run said.
git -C "$C" format-patch -1 --stdout "$branch" > "$OUT/tests.patch" 2> "$S/patch.log" ||
  cant "git format-patch failed: $(tail -n 1 "$S/patch.log")"
git -C "$C" bundle create "$OUT/tests.bundle" "$branch" "^$commit" > "$S/bundle.log" 2>&1 ||
  cant "git bundle failed: $(tail -n 1 "$S/bundle.log")"
finish

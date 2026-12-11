# Suite-wide setup and teardown, which bats runs once around every test file.

# The rig repo's untracked files when the run starts. A mutinc.sh job with a
# relative ROOT wrote a .framer tree under ./5 in the rig repo, and nothing
# noticed (testFramer-own.177). teardown_suite fails a run that adds one.
# Only untracked files count. Agents edit tracked files while a suite runs.
# They also add source files, so a new source file outside a dot folder
# (such as .framer) gets a note, not a failure. A test's leftovers are logs,
# locks, TSV and JSON, or sit under .framer, so those fail.
rig_untracked() {
  git -C "$(dirname "${BASH_SOURCE[0]}")/.." status --porcelain --untracked-files=all 2>/dev/null |
    sed -n 's/^?? //p' | sort
}

# git 2.54 repacks a small repo in the background after a commit. A file's
# setup_file commit raced each test's "cp -a $BASE", and the copy failed on
# a vanished object (testFramer-own.176). A test that sets its own
# GIT_CONFIG_COUNT, as sut-env.sh does, replaces these.
setup_suite() {
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=maintenance.auto GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=gc.auto GIT_CONFIG_VALUE_1=0
  [[ -n ${BATS_RUN_TMPDIR:-} && -d $BATS_RUN_TMPDIR ]] || return 0
  rig_untracked > "$BATS_RUN_TMPDIR/rig-untracked.before"
}

# A test that starts the doc viewer, an inbox watcher or a desk must stop it. A
# viewer left behind held a port for 53 minutes after a parallel run
# (testFramer-own.153), and a watcher polled on until killed by hand
# (testFramer-own.156). This stops each one whose working dir or arguments
# sit in this run's temp dir, names it, and fails the run.
teardown_suite() {
  local d dir root args what left=0
  [[ -n ${BATS_RUN_TMPDIR:-} && -d $BATS_RUN_TMPDIR ]] || return 0
  root=$(realpath "$BATS_RUN_TMPDIR")
  for d in /proc/[0-9]*; do
    { args=$(tr '\0' ' ' < "$d/cmdline"); } 2>/dev/null || continue
    case $args in
      *viewer-serve.py*) what=viewer-serve.py ;;
      *'framer.sh inbox wait'*) what='framer.sh inbox wait' ;;
      *'desk.py run'*) what='desk.py run' ;;
      *) continue ;;
    esac
    dir=$(readlink "$d/cwd" 2>/dev/null) || continue
    if [[ $dir == "$root"/* || $args == *"$root/"* ]]; then
      echo "teardown_suite: a test left $what ${d#/proc/} running in $dir" >&2
      kill "${d#/proc/}" 2>/dev/null || true
      left=1
    fi
  done
  if [[ -f $BATS_RUN_TMPDIR/rig-untracked.before ]]; then
    local f leaked=() noted=()
    while IFS= read -r f; do
      [[ -n $f ]] || continue
      if [[ $f =~ \.(bats|bash|sh|py|md|js|css|html)$ && /$f != */.* ]]; then
        noted+=("$f")
      else
        leaked+=("$f")
      fi
    done < <(rig_untracked | comm -13 "$BATS_RUN_TMPDIR/rig-untracked.before" -)
    if (( ${#noted[@]} )); then
      echo "# teardown_suite: new source files in the rig repo, likely an agent's edits:" >&3
      printf '#   %s\n' "${noted[@]}" >&3
    fi
    if (( ${#leaked[@]} )); then
      echo "teardown_suite: the run left files in the rig repo:" >&2
      printf '  %s\n' "${leaked[@]}" >&2
      left=1
    fi
  fi
  return "$left"
}

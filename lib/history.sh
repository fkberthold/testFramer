#!/usr/bin/env bash
# Issue and PR history for setup_framer.sh and framer. Sourced, not run.
# skills/framer-recon/history-fetch.sh does the fetch with the user's gh
# login. Only its JSON reaches the VM, never a token (testFramer-6w8.9).

# Put the history in <target>/.framer/history/github.json. In a VM setup,
# framer fetched it on the host and staged it at FRAMER_HISTORY_JSON, or set
# that to "skip" when it fetched none. Otherwise fetch it here, which works
# where gh is logged in, on the host.
import_history() {
  local target=$1 sut=$2 out=$1/.framer/history/github.json
  case ${FRAMER_HISTORY_JSON:-} in
    skip) return 0 ;;
    '') bash "$FRAMER_HOME/skills/framer-recon/history-fetch.sh" "$sut" "$out" "$target/.framer/sut-src" || true ;;
    *)
      if [[ -s $FRAMER_HISTORY_JSON ]]; then
        mkdir -p "${out%/*}"
        mv "$FRAMER_HISTORY_JSON" "$out"
        echo "history: the host's fetch is in .framer/history/github.json"
      else
        echo "history: no file at $FRAMER_HISTORY_JSON, so none"
      fi
      ;;
  esac
}

# Start the fetch on the host in the background, so it runs while the VM
# comes up. history_fetch_finish waits for it.
history_fetch_start() {
  HISTORY_TMP=$(mktemp -d)
  bash "$FRAMER_HOME/skills/framer-recon/history-fetch.sh" "$1" "$HISTORY_TMP/github.json" > "$HISTORY_TMP/fetch.log" 2>&1 &
  HISTORY_PID=$!
}

# Wait for the fetch, print its line, copy its JSON into the VM beside the
# working dir <rel>, and set HISTORY_ENV to the export line setup reads in
# the VM. It runs in framer's own shell, since a subshell can't wait for
# the fetch.
# shellcheck disable=SC2034 # framer reads HISTORY_ENV
history_fetch_finish() {
  local rel=$1 name
  HISTORY_ENV='export FRAMER_HISTORY_JSON=skip; '
  wait "$HISTORY_PID" || true
  sed 's/^/framer: /' "$HISTORY_TMP/fetch.log" >&2
  if [[ -s $HISTORY_TMP/github.json ]]; then
    name=$(printf '%s' "$rel" | tr -c 'A-Za-z0-9._-' '_').json
    if vm_run "mkdir -p .framer/history-in && cat > .framer/history-in/$name" < "$HISTORY_TMP/github.json"; then
      HISTORY_ENV="export FRAMER_HISTORY_JSON=~/.framer/history-in/$name; "
    else
      echo "framer: couldn't copy the history into the VM, so recon has none" >&2
    fi
  fi
  rm -f "$HISTORY_TMP/github.json" "$HISTORY_TMP/fetch.log"
  rmdir "$HISTORY_TMP" 2> /dev/null || true
}

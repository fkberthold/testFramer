#!/usr/bin/env bash
# Check the machine before the clock starts. One line per check, and a
# non-zero exit if any required check fails.
# usage: preflight.sh [--fast|--full|--event] [dir]
set -euo pipefail

FRAMER_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/preflight.sh
source "$FRAMER_HOME/lib/preflight.sh"

usage() {
  echo "usage: preflight.sh [--fast|--full|--event] [dir]" >&2
  echo "  --fast  the launch checks, under 10 seconds (the default)" >&2
  echo "  --full  every check, for the night before" >&2
  echo "  --event full plus a real claude call, gh, the VM and the last prewarm, before you leave" >&2
  echo "  dir     where the working repo will live, for the disk check (default \$HOME)" >&2
  exit 2
}

mode=fast
dir=$HOME
while [[ $# -gt 0 ]]; do
  case $1 in
    --fast) mode=fast ;;
    --full) mode=full ;;
    --event) mode=event ;;
    -h|--help|-*) usage ;;
    *) dir=$1 ;;
  esac
  shift
done

run_preflight "$mode" "$dir"

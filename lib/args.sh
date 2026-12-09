#!/usr/bin/env bash
# Argument handling for setup_framer.sh. Sourced, not run.

# Print a clone location git accepts, or return 1.
# Accepts github.com/owner/repo, https and ssh URLs, and paths to local repos.
normalize_sut() {
  local sut=$1
  case $sut in
    git@*:*)
      printf '%s\n' "$sut" ;;
    https://*|http://*)
      sut=${sut%/}
      printf '%s\n' "${sut%.git}.git" ;;
    github.com/*/*|gitlab.com/*/*|bitbucket.org/*/*)
      sut=${sut%/}
      printf 'https://%s\n' "${sut%.git}.git" ;;
    *)
      # A local repo, which rehearsals and tests use.
      [[ -d $sut/.git ]] || return 1
      (cd "$sut" && pwd) ;;
  esac
}

# Split setup_framer.sh's arguments into SETUP_PATHS (working dir, SUT),
# GO_MODE and UNCLOCKED (1 with --unclocked, testFramer-1mq.2). Options may come before, between or after the two paths, since the
# framer wrapper appends them. Prints why and returns 2 on a bad call.
parse_setup_args() {
  GO_MODE='' UNCLOCKED='' SETUP_PATHS=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      --go) [[ $# -ge 2 ]] || return 2; GO_MODE=$2; shift ;;
      --go=*) GO_MODE=${1#--go=} ;;
      --unclocked) export UNCLOCKED=1 ;;
      -h|--help) return 2 ;;
      --) shift; SETUP_PATHS+=("$@"); break ;;
      -*) echo "unknown option $1" >&2; return 2 ;;
      *) SETUP_PATHS+=("$1") ;;
    esac
    shift
  done
  case $GO_MODE in
    ''|early|late) ;;
    *) echo "--go takes early or late, not '$GO_MODE'" >&2; return 2 ;;
  esac
  [[ ${#SETUP_PATHS[@]} -eq 2 ]] || return 2
}

# Succeed when no directory in the target's absolute path is named sut,
# before or after resolving links. The rig's settings hide every CLAUDE.md
# under a sut/ directory, and above the SUT that would include the rig's own.
target_outside_sut() {
  local p=$1
  [[ $p == /* ]] || p=$PWD/$p
  [[ /$p/ != */sut/* && /$(realpath -m "$p")/ != */sut/* ]]
}

# Succeed when the target is missing or an empty directory.
target_usable() {
  [[ ! -e $1 ]] || { [[ -d $1 ]] && [[ -z $(ls -A "$1") ]]; }
}

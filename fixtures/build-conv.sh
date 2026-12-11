#!/usr/bin/env bash
# Build a small working repo in one test style, for the gate's conv-check.
# usage: fixtures/build-conv.sh pytest|node <dest>
#
# conv-<style>/ holds the SUT's files under sut/, harness files an earlier
# bead merged under harness/, the conventions file the tests lane would
# write, and one bead's files under bead/. The build commits sut/, harness/
# and .framer/conventions.md on main, then the bead's files on branch
# bead/<style>-good. Pinned identity, dates and git config make every build
# produce the same commit ids. Nothing is installed or fetched.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [[ $# -ne 2 || ! -d $here/conv-${1:-none} ]]; then
  echo "usage: fixtures/build-conv.sh pytest|node <dest>" >&2
  exit 2
fi
style=$1 dest=$2 src=$here/conv-$1
if [[ -e $dest ]] && [[ ! -d $dest || -n $(ls -A "$dest") ]]; then
  echo "$dest exists and isn't empty" >&2
  exit 1
fi

# Ignore the caller's git config and environment, so signing, hooks, a
# default branch name or an inherited identity can't change the commits.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_TEMPLATE_DIR GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@localhost
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@localhost
export GIT_AUTHOR_DATE='2026-12-01T10:00:00Z' GIT_COMMITTER_DATE='2026-12-01T10:00:00Z'

mkdir -p "$dest/.framer"
git init -q -b main "$dest"
cp -R "$src/sut" "$src/harness" "$dest/"
cp "$src/conventions.md" "$dest/.framer/conventions.md"
printf '.framer/logs/\n.framer/wt/\n' > "$dest/.gitignore"
git -C "$dest" add -A
git -C "$dest" commit -q -m "Import the $style fixture SUT and an earlier bead's harness files"

git -C "$dest" checkout -q -b "bead/$style-good"
cp -R "$src/bead/." "$dest/"
git -C "$dest" add -A
GIT_AUTHOR_DATE='2026-12-01T10:05:00Z' GIT_COMMITTER_DATE='2026-12-01T10:05:00Z' \
  git -C "$dest" commit -q -m "$style-good: one new test in the project's style"
git -C "$dest" checkout -q main

echo "built the $style fixture in $dest, main $(git -C "$dest" rev-parse --short main), bead/$style-good $(git -C "$dest" rev-parse --short "bead/$style-good")"

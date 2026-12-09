#!/usr/bin/env bash
# Build the library fixture SUT as a local git repo with a fixed history.
# usage: fixtures/build-lib.sh <dest>
#
# Each numbered directory under sut-lib/ is one commit, applied in name
# order. Its tree/ is copied over the work tree, so it holds every file that
# commit adds or changes, in full. Its COMMIT file holds author and date
# lines, a blank line, then the message. Pinned identity, dates and git
# config make every build produce the same commit ids. The devbox/ and
# check.sh beside the steps are for proving the SUT and never enter it.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [[ $# -ne 1 ]]; then
  echo "usage: fixtures/build-lib.sh <dest>" >&2
  exit 2
fi
dest=$1
if [[ -e $dest ]] && [[ ! -d $dest || -n $(ls -A "$dest") ]]; then
  echo "$dest exists and isn't empty" >&2
  exit 1
fi

# Ignore the caller's git config and environment, so signing, hooks, a
# default branch name or an inherited identity can't change the commits.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_TEMPLATE_DIR GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT

created=false
[[ -e $dest ]] || created=true
finished=false
cleanup() {
  $finished && return
  if $created; then rm -rf "$dest"; else find "$dest" -mindepth 1 -delete; fi
  echo "build failed, $dest removed" >&2
}
trap cleanup EXIT

mkdir -p "$dest"
git init -q -b main "$dest"
# setup_framer.sh clones with --filter. Without this, a local clone warns
# and falls back to a full clone, which a remote SUT never does.
git -C "$dest" config uploadpack.allowFilter true

for step in "$here"/sut-lib/[0-9]*/; do
  step=${step%/}
  meta=$step/COMMIT
  author=$(sed -n '/^$/q; s/^author: //p' "$meta")
  date=$(sed -n '/^$/q; s/^date: //p' "$meta")
  if [[ $author != *' <'*'>' || -z $date ]]; then
    echo "$meta needs an 'author: Name <email>' line and a 'date:' line" >&2
    exit 1
  fi
  name=${author% <*}
  email=${author##*<}
  email=${email%>}

  cp -R "$step/tree/." "$dest/"
  git -C "$dest" add -A
  sed '1,/^$/d' "$meta" |
    GIT_AUTHOR_NAME=$name GIT_AUTHOR_EMAIL=$email GIT_AUTHOR_DATE=$date \
      GIT_COMMITTER_NAME=$name GIT_COMMITTER_EMAIL=$email GIT_COMMITTER_DATE=$date \
      git -C "$dest" commit -q -F -
done

finished=true
echo "built $(git -C "$dest" rev-list --count HEAD) commits in $dest, head $(git -C "$dest" rev-parse --short HEAD)"

#!/usr/bin/env bash
# Build a finished run's working repo for the hand-back (testFramer-6w8.16).
# usage: fixtures/build-handback.sh pytest|node <dest>
#
# <dest>/upstream is the SUT's own repo: conv-<style>/sut with
# handback-<style>/sut over it. <dest>/work is the working repo, imported
# from it the way setup_framer.sh does (lib/import.sh), so .framer/sut-src
# holds the SUT's history as a filtered clone. On main sit the harness files
# merged beads left (conv-<style>/harness, conv-<style>/bead, then
# handback-<style>/harness), conventions.md, expectations.md and the tests
# lane's baseline in recon/tests.md.
#
# sut.env names https://github.com/example/<name> as SUT_URL, and so does
# sut-src's origin, so nothing can fetch from the network or from upstream
# by accident. Pinned identity, dates and git config keep the commits the
# same apart from the import's path. Nothing is installed or fetched.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [[ $# -ne 2 || ! -d $here/handback-${1:-none} ]]; then
  echo "usage: fixtures/build-handback.sh pytest|node <dest>" >&2
  exit 2
fi
style=$1 dest=$2
if [[ -e $dest ]] && [[ ! -d $dest || -n $(ls -A "$dest") ]]; then
  echo "$dest exists and isn't empty" >&2
  exit 1
fi

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_TEMPLATE_DIR GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@localhost
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@localhost
export GIT_AUTHOR_DATE='2026-12-01T10:00:00Z' GIT_COMMITTER_DATE='2026-12-01T10:00:00Z'

conv=$here/conv-$style hb=$here/handback-$style
name=boxes
[[ $style == node ]] && name=shapes
up=$dest/upstream work=$dest/work

mkdir -p "$up"
git init -q -b main "$up"
git -C "$up" config uploadpack.allowFilter true
cp -R "$conv/sut/." "$up/"
cp -R "$hb/sut/." "$up/"
git -C "$up" add -A
git -C "$up" commit -q -m "The $name package and its tests"

# shellcheck source=lib/import.sh
source "$here/../lib/import.sh"
import_sut "$work" "$up" >/dev/null

url=https://github.com/example/$name
git -C "$work/.framer/sut-src" remote set-url origin "$url.git"
sed -i "s#^SUT_URL=.*#SUT_URL=$url#" "$work/.framer/sut.env"
cp -R "$conv/harness" "$work/"
cp -R "$conv/bead/." "$work/"
cp -R "$hb/harness/." "$work/harness/"
cp "$conv/conventions.md" "$work/.framer/conventions.md"
cp -R "$hb/framer/." "$work/.framer/"
printf 'logs/\nwt/\nhandback/\n' >> "$work/.framer/.gitignore"
GIT_AUTHOR_DATE='2026-12-01T11:00:00Z' GIT_COMMITTER_DATE='2026-12-01T11:00:00Z' \
  git -C "$work" add -A
GIT_AUTHOR_DATE='2026-12-01T11:00:00Z' GIT_COMMITTER_DATE='2026-12-01T11:00:00Z' \
  git -C "$work" commit -q -m "Merge the run's beads: harness tests, conventions and recon's baseline"

echo "built the $style hand-back fixture in $dest, SUT $(git -C "$up" rev-parse --short HEAD), main $(git -C "$work" rev-parse --short main)"

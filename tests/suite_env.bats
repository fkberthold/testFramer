#!/usr/bin/env bats
# git 2.54 runs "git maintenance run --auto --detach" after a commit, which
# repacks a small repo in the background. A file's setup_file commit then
# raced each test's "cp -a $BASE" and the copy failed on a vanished object
# (testFramer-own.176). setup_suite turns that off for the whole run.

@test "suite env: a commit starts no background maintenance" {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  local r="$BATS_TEST_TMPDIR/r"
  git init -q "$r"
  [ "$(git -C "$r" config --get maintenance.auto)" = false ]
  [ "$(git -C "$r" config --get gc.auto)" = 0 ]
  echo x > "$r/x" && git -C "$r" add x
  git -C "$r" commit -qm x
  [ "$(git -C "$r" count-objects -v | sed -n 's/^packs: //p')" = 0 ]
}

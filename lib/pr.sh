#!/usr/bin/env bash
# framer pr: open the hand-back's PR from the host (testFramer-6w8.17).
# Sourced by framer, which has sourced lib/vm.sh. Not run.
#
# The VM never holds a GitHub token, so the PR goes from here, with the
# user's own gh login, and only after the user types yes with the target
# named. It copies .framer/handback/ out of the working dir, on this machine
# or in the VM, and refuses a hand-back whose SUMMARY.md says FAILED. Then it
# forks the SUT's repo, pushes the bundle's branch to the fork and opens the
# PR. --dry-run prints each command and the PR body, and runs no gh.
# FRAMER_PR_GIT_BASE stands in for https://github.com in git URLs, for tests.

pr_die() { echo "framer: $*" >&2; exit 1; }

# owner/repo from a GitHub URL, as history-fetch.sh reads one.
pr_repo_of() {
  local u=$1
  [[ $u =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] && { printf '%s\n' "${u%.git}"; return 0; }
  u=$(printf '%s\n' "${u%/}" | sed -nE 's#^(https?://|ssh://)?(git@)?(www\.)?github\.com[:/]+([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$#\4#p')
  [[ -n $u ]] && printf '%s\n' "${u%.git}"
}

# The lines of SUMMARY.md's "## <name>" section, without its heading.
pr_section() {
  awk -v h="## $2" '$0 == h { on = 1; next } on && /^## / { exit } on { a[++n] = $0 }
    END { s = 1; while (s <= n && a[s] == "") s++; e = n; while (e >= s && a[e] == "") e--; for (i = s; i <= e; i++) print a[i] }' "$1"
}

# Copy the working dir's .framer/handback/, sut.env and gain.md into $1.
pr_fetch() {
  local to=$1 dir=$2 rel
  if [[ -f $dir/.framer/sut.env ]]; then
    [[ -d $dir/.framer/handback ]] || return 3
    cp -R "$dir/.framer/handback" "$to/"
    cp "$dir/.framer/sut.env" "$to/"
    [[ ! -f $dir/.framer/gain.md ]] || cp "$dir/.framer/gain.md" "$to/"
    return 0
  fi
  rel=$(vm_path "$dir") || pr_die "$dir isn't a working repo here, and isn't under your home for the VM"
  vm_alive || pr_die "no working repo at $dir here, and the VM is down. Start it with framer up."
  # shellcheck disable=SC2088 # the VM's home, for the user to read
  vm_run "test -f $(printf %q "$rel")/.framer/sut.env" || pr_die "~/$rel isn't a working repo in the VM"
  vm_run "test -d $(printf %q "$rel")/.framer/handback" || return 3
  vm_run "cd $(printf %q "$rel")/.framer && tar -cf - handback sut.env \$(test -f gain.md && echo gain.md)" | tar -xf - -C "$to" ||
    pr_die "couldn't copy .framer/handback out of the VM"
}

pr_body() {
  local d=$1 sha=$2 gain s
  printf 'These tests came from a testFramer run on %s. Each one checks a behavior that a doc, a docstring, a commit or an issue states, and a comment above it names that source.\n' "${sha:0:12}"
  # Wrap writes gain.md, and a hand-back can finish before wrap does. A
  # missing file left sed's exit to set -e, so framer pr --dry-run on
  # ts-smoke-1 stopped with exit 2 and said nothing (testFramer-2fw).
  gain=$(sed -n 3p "$d/gain.md" 2>/dev/null || true)
  [[ -z $gain ]] || printf '\n%s\n' "$gain"
  printf '\n## Files\n\n'
  pr_section "$d/handback/SUMMARY.md" "Files moved" | sed -n 's/^- .* -> /- /p'
  s=$(pr_section "$d/handback/SUMMARY.md" "Dev dependencies")
  [[ -z $s ]] || printf '\n## Dev dependencies\n\n%s\n' "$s"
  s=$(pr_section "$d/handback/SUMMARY.md" "Bugs pinned")
  if [[ -n $s && $s != none ]]; then
    printf '\n## Bugs found\n\nEach stays a strict expected failure, so it fails once the bug is fixed.\n\n%s\n' "$s"
  fi
  printf '\n## Tests and their sources\n\n'
  pr_section "$d/handback/SUMMARY.md" "Tests and their sources"
  printf '\n## How it was checked\n\n'
  pr_section "$d/handback/SUMMARY.md" "Entry point" | sed 's/\. Log: .*$/./' 
}

# Run a command, or under --dry-run print it.
pr_run() {
  if [[ -n $PR_DRY ]]; then pr_show "$@"; else "$@"; fi
}

# Print a command as a shell would take it, quoting only what needs it.
pr_show() {
  local a out=''
  for a in "$@"; do
    if [[ $a =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then out+=" $a"; else out+=" ${a@Q}"; fi
  done
  printf '  %s\n' "${out# }"
}

pr_main() {
  local dir='' a d head url repo name sha base branch n k title login ans git_base
  PR_DRY=''
  for a in "$@"; do
    case $a in
      --dry-run) PR_DRY=1 ;;
      -*) usage ;;
      *) [[ -z $dir ]] || usage; dir=$a ;;
    esac
  done
  [[ -n $dir ]] || usage
  d=$(mktemp -d)
  # shellcheck disable=SC2064 # d is fixed now
  trap "rm -rf '$d'" EXIT
  pr_fetch "$d" "$dir" || pr_die "no hand-back in $dir yet. Press Hand back on the PRESENT tab, or say handback on the page, and wait for it."
  [[ -s $d/handback/SUMMARY.md ]] || pr_die "the hand-back in $dir has no SUMMARY.md, so it didn't finish. Hand back again."
  head=$(head -n 1 "$d/handback/SUMMARY.md")
  [[ $head != *FAILED* ]] || pr_die "the hand-back says ${head#\# }. No PR from a failed hand-back. Fix it, then hand back again."
  [[ -s $d/handback/tests.bundle ]] || pr_die "the hand-back in $dir has no tests.bundle. Hand back again."
  url=$(sed -n 's/^SUT_URL=//p' "$d/sut.env" | tail -n 1)
  sha=$(sed -n 's/^SUT_COMMIT=//p' "$d/sut.env" | tail -n 1)
  base=$(sed -n 's/^SUT_BRANCH=//p' "$d/sut.env" | tail -n 1)
  repo=$(pr_repo_of "$url") || repo=''
  [[ -n $repo ]] || pr_die "the SUT came from $url, which isn't a GitHub repo, so there's no PR to open. The patch is .framer/handback/tests.patch in $dir."
  name=${repo#*/}
  branch=$(git bundle list-heads "$d/handback/tests.bundle" 2>/dev/null | sed -n 's#^[0-9a-f]* refs/heads/##p' | head -n 1)
  [[ -n $branch && -n $sha ]] || pr_die "the hand-back's bundle names no branch, or sut.env no SUT_COMMIT. Hand back again."
  n=$(pr_section "$d/handback/SUMMARY.md" "Tests and their sources" | awk '/^\| / && NR > 2 && !/^\| none \|/' | wc -l)
  k=$(pr_section "$d/handback/SUMMARY.md" "Bugs pinned" | grep -c '^- ' || true)
  title="Add $n tests from a testFramer run"
  ((k == 0)) || title+=", with $k known bug$( ((k == 1)) || echo s) pinned as expected failures"
  pr_body "$d" "$sha" > "$d/body.md"
  git_base=${FRAMER_PR_GIT_BASE:-https://github.com}

  echo "framer: the hand-back's branch $branch, on $repo at ${sha:0:12}"
  echo "framer: title: $title"
  if [[ -n $PR_DRY ]]; then
    echo "framer: --dry-run, so nothing runs. The commands:"
    login=YOUR-LOGIN
  else
    command -v gh > /dev/null || pr_die "no gh on this machine. Install it and run gh auth login, or use --dry-run."
    printf 'Open a PR to %s from your fork? Type yes: ' "$repo"
    read -r ans || ans=''
    [[ $ans == yes ]] || { echo "framer: no PR opened."; return 1; }
  fi
  pr_run gh repo fork "$repo" --clone=false || pr_die "gh repo fork $repo failed."
  if [[ -n $PR_DRY ]]; then
    pr_show gh api user --jq .login
  else
    login=$(gh api user --jq .login) && [[ -n $login ]] || pr_die "gh couldn't say who you are. Run gh auth login."
  fi
  pr_run git init -q --bare "$d/push.git"
  # The bundle needs its base commit. One shallow fetch of it is enough.
  # gh lends git the user's login for a private repo.
  pr_run git -C "$d/push.git" -c credential.helper= -c "credential.helper=!gh auth git-credential" \
    fetch -q --depth=1 "$git_base/$repo.git" "$sha" || pr_die "couldn't fetch $sha from $repo."
  pr_run git -C "$d/push.git" fetch -q "$d/handback/tests.bundle" "$branch:$branch" ||
    pr_die "the bundle didn't apply on $sha."
  pr_run git -C "$d/push.git" -c credential.helper= -c "credential.helper=!gh auth git-credential" \
    push -q "$git_base/$login/$name.git" "$branch:$branch" || pr_die "couldn't push $branch to $login/$name."
  pr_run gh pr create --repo "$repo" --head "$login:$branch" --base "$base" --title "$title" --body-file "$d/body.md" ||
    pr_die "gh pr create failed. The branch $branch is on your fork $login/$name."
  if [[ -n $PR_DRY ]]; then
    echo "framer: the body:"
    cat "$d/body.md"
  fi
}

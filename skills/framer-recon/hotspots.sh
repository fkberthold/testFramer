#!/usr/bin/env bash
# Rank the SUT's code files by what its git history says about them.
# usage: hotspots.sh <git dir> [<prefix>]
#
# Prints TSV, best first: rank, path, fixes, untested, churn, recent, last.
#   fixes     commits whose message names a fix, bug, revert or closed issue
#   untested  commits that changed the file and no test file
#   churn     commits that changed the file
#   recent    of those, commits in the year before the newest commit
#   last      date of the last change
# Rank is fixes, then untested, then churn. Measured on procrastinate, the
# top 10 held 5 of the 6 files with the most uncovered lines, against 4 for
# file size alone. On the three fixtures, untested breaks the churn ties in
# favor of the file with the planted bug (testFramer-own.94).
#
# The history is first-parent, so a merged branch counts once with all its
# files and its fix word can come from the branch name. Bot and dependency
# commits don't count. Only code files still in HEAD are ranked, never
# tests, docs, config or vendored code. --no-renames matters: on a blobless
# clone, rename detection fetched blobs and took 14.8 s where this takes
# 0.03 s. <prefix> goes in front of each path, such as sut. HOTSPOTS_MAX caps
# the rows (default 30).
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: hotspots.sh <git dir> [<prefix>]" >&2
  exit 2
fi
G=$1 P=${2:+${2%/}/}
if ! git -C "$G" rev-parse -q --verify HEAD > /dev/null 2>&1; then
  echo "hotspots.sh: $G has no history: no commits, or not a git repo" >&2
  exit 1
fi
head_t=$(git -C "$G" log -1 --format=%ct)

printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n'
HEAD_T=$head_t awk '
  BEGIN {
    RS = "\036"; FS = "\037"; head = ENVIRON["HEAD_T"] + 0
    TEST = "(^|/)(tests?|specs?|__tests__|testdata|fixtures)/|(^|/)(test_[^/]*|conftest\\.py)$|_test\\.[A-Za-z]+$|\\.(test|spec)\\.[A-Za-z]+$|(Test|Tests|Spec)\\.[A-Za-z]+$"
    SKIP = "(^|/)(docs?|examples?|demos?|samples?|vendor|third_party|node_modules|dist|build|site-packages)/"
    CODE = "\\.(py|pyx|js|jsx|mjs|cjs|ts|tsx|go|rs|java|kt|kts|scala|sc|cs|fs|vb|rb|php|ex|exs|erl|c|h|cc|cpp|cxx|hpp|hh|m|mm|swift|dart|lua|pl|pm|clj|cljs|hs|ml|sql|vue|svelte)$"
    FIX = "(^|[^a-z])(fix|fixes|fixed|fixing|bugfix|hotfix|bug|bugs|regression|revert|reverts|reverted|crash|crashes|broken|incorrect)([^a-z]|$)|(close[sd]?|fix(e[sd])?|resolve[sd]?) #[0-9]+"
    BOT = "\\[bot\\]|renovate|dependabot|pre-commit-ci|github-actions"
    DEP = "^(lock file maintenance|update (all )?dependenc|update .* docker tag|bump |chore\\(deps|\\[pre-commit\\.ci\\]|pre-commit autoupdate)|^[^ ]*/(renovate|dependabot)/"
  }
  FNR == NR {
    n = split($0, a, "\n")
    for (i = 1; i <= n; i++) if (a[i] ~ CODE && a[i] !~ TEST && a[i] !~ SKIP) present[a[i]] = 1
    next
  }
  NF < 7 { next }
  {
    if (tolower($4 " " $5) ~ BOT) next
    m = $6; sub(/^Merge pull request #[0-9]+ from /, "", m); m = tolower(m)
    s = m; sub(/\n.*/, "", s)
    if (s ~ DEP) next
    fix = (m ~ FIX); recent = ($2 + 0 >= head - 365 * 86400)
    nf = split($7, fl, "\n"); tests = 0
    for (i = 1; i <= nf; i++) if (fl[i] ~ TEST) tests = 1
    for (i = 1; i <= nf; i++) {
      f = fl[i]
      if (!(f in present)) continue
      churn[f]++; rec[f] += recent; fixes[f] += fix; unt[f] += !tests
      if (!(f in last)) last[f] = $3
    }
  }
  END { for (f in churn) printf "%d\t%d\t%d\t%d\t%s\t%s\n", fixes[f], unt[f], churn[f], rec[f], last[f], f }
' <(git -C "$G" ls-tree -r --name-only HEAD) \
  <(git -C "$G" log --first-parent -m --no-renames --name-only \
    --format='%x1e%H%x1f%ct%x1f%cs%x1f%an%x1f%ae%x1f%B%x1f' HEAD) |
  sort -t $'\t' -k1,1nr -k2,2nr -k3,3nr -k4,4nr -k6,6 |
  head -n "${HOTSPOTS_MAX:-30}" |
  awk -F'\t' -v OFS='\t' -v p="$P" '{ print NR, p $6, $1, $2, $3, $4, $5 }'

#!/usr/bin/env bash
# Read a GitHub repo's public issues and pull requests for the docs lane,
# within a call cap, with no credentials, and skip cleanly when offline.
#
# usage: issues.sh list <owner/repo>            issues and PRs, newest 100, one call
#        issues.sh search <owner/repo> <words>  issues and PRs matching the words, one call
#        issues.sh show <owner/repo> <number>   one issue or PR's title and body, one call
#
# ISSUE_LOG (required) is a file that counts calls across the lane, one line
# each. ISSUE_CALLS caps them, 20 by default, and 0 skips every call. GitHub
# allows 60 calls an hour without a login, so the cap leaves room for a rerun.
# A failed connection or a rate limit marks the log, and every later call
# skips. Every skip prints one "issues: skipped, <why>" line and exits 0, so
# the lane carries on. GITHUB_API overrides the API base, for tests.
set -uo pipefail

usage() { sed -n 's/^# usage: /usage: /p; s/^#        /       /p' "$0" | head -3 >&2; exit 2; }

cmd=${1:-}
repo=${2:-}
case $cmd in
  list) [[ $# -eq 2 ]] || usage ;;
  search | show) [[ $# -ge 3 ]] || usage ;;
  *) usage ;;
esac
[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "issues.sh: '$repo' isn't owner/repo" >&2; exit 2; }
[[ -n ${ISSUE_LOG:-} ]] || { echo "issues.sh: set ISSUE_LOG to the call log file" >&2; exit 2; }
cap=${ISSUE_CALLS:-20}
[[ $cap =~ ^[0-9]+$ ]] || { echo "issues.sh: ISSUE_CALLS must be a number, not '$cap'" >&2; exit 2; }
api=${GITHUB_API:-https://api.github.com}

skip() { echo "issues: skipped, $1"; exit 0; }

touch "$ISSUE_LOG"
((cap > 0)) || skip "ISSUE_CALLS=0"
grep -q '^offline' "$ISSUE_LOG" && skip "offline earlier in this lane"
grep -q '^limited' "$ISSUE_LOG" && skip "rate limited earlier in this lane"
used=$(grep -c '^call ' "$ISSUE_LOG")
((used < cap)) || skip "cap of $cap calls reached"

case $cmd in
  list) path="/repos/$repo/issues?state=all&per_page=100" ;;
  search)
    shift 2
    words=$(printf '%s' "$*" | tr -c 'A-Za-z0-9_.-' '+' | sed -E 's/\++/+/g; s/^\+|\+$//g')
    path="/search/issues?per_page=30&q=repo:$repo+$words" ;;
  show)
    [[ $3 =~ ^[0-9]+$ ]] || { echo "issues.sh: '$3' isn't an issue number" >&2; exit 2; }
    path="/repos/$repo/issues/$3" ;;
esac

echo "call $(date +%H:%M:%S) $path" >> "$ISSUE_LOG"
body=$(mktemp)
trap 'rm -f "$body"' EXIT
# No token reaches GitHub: the variables gh and others read are dropped, -q
# skips any .curlrc, and no netrc or header option is passed.
code=$(env -u GITHUB_TOKEN -u GH_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN \
  curl -q -sS --max-time 10 -o "$body" -w '%{http_code}' \
  -H 'Accept: application/vnd.github+json' "$api$path" 2>/dev/null)
rc=$?
if ((rc != 0)) || [[ $code == 000 ]]; then
  echo "offline $(date +%H:%M:%S)" >> "$ISSUE_LOG"
  skip "offline (curl exit $rc)"
fi
if [[ $code == 403 || $code == 429 ]]; then
  echo "limited $(date +%H:%M:%S)" >> "$ISSUE_LOG"
  skip "rate limited (HTTP $code)"
fi
[[ $code == 200 ]] || skip "HTTP $code for $path"

kind='if .pull_request then "pr" else "issue" end'
case $cmd in
  list) jq -r ".[]? | \"#\(.number) \(.state) \($kind) \(.title) \(.html_url)\"" "$body" ;;
  search) jq -r ".items?[]? | \"#\(.number) \(.state) \($kind) \(.title) \(.html_url)\"" "$body" ;;
  show) jq -r "\"#\(.number) \(.state) \($kind) \(.title) \(.html_url)\", \"\", (.body // \"\")" "$body" ;;
esac

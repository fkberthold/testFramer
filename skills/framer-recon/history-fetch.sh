#!/usr/bin/env bash
# Fetch a GitHub SUT's issues and pull requests through the user's own gh
# login, on the host, for the history lane (testFramer-6w8.9).
# usage: history-fetch.sh <SUT> <out.json> [<git dir>]
#
# SUT is a GitHub URL, owner/repo, or a local repo whose origin is on
# GitHub. It writes one JSON file and nothing else. No token goes in it, and
# only that file goes into the VM. It fetches, best first:
#   commit  issues and PRs a fix commit names (#N, GH-N, a merge's PR)
#   bug     issues with a bug, defect or regression label, or bug in the title
#   fix-pr  merged pull requests with fix in the title
#   ref     issues and PRs other commits name
# plus the issues a fetched PR closes. Each item keeps its body and its first
# and maintainers' comments, clipped. HISTORY_FETCH_MAX caps the items
# (default 200), HISTORY_FETCH_SECONDS the time for new calls (default 60).
# With <git dir> the commit messages come from it, and otherwise from up to
# HISTORY_FETCH_PAGES pages of 100 commits (default 5).
#
# Every skip prints one "history-fetch: skipped, <why>" line and exits 0:
# FRAMER_SKIP_HISTORY set, a SUT not on GitHub, gh or jq missing, gh not
# logged in, or GitHub not answering. FRAMER_GH names the gh to run, for tests.
#
# shellcheck disable=SC2016 # GraphQL variables start with $
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "usage: history-fetch.sh <SUT> <out.json> [<git dir>]" >&2
  exit 2
fi
sut=$1 out=$2 gitdir=${3:-}
gh=${FRAMER_GH:-gh}
max=${HISTORY_FETCH_MAX:-200}
pages=${HISTORY_FETCH_PAGES:-5}
deadline=$(($(date +%s) + ${HISTORY_FETCH_SECONDS:-60}))

skip() { echo "history-fetch: skipped, $1"; exit 0; }

[[ -z ${FRAMER_SKIP_HISTORY:-} ]] || skip "FRAMER_SKIP_HISTORY is set"

# owner/repo from a GitHub URL or path, or from a local repo's origin.
repo_of() {
  local u=$1
  if [[ -d $u ]]; then
    u=$(git -C "$u" remote get-url origin 2>/dev/null) || return 1
  fi
  [[ $u =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ && $u != */*/* ]] && { printf '%s\n' "${u%.git}"; return 0; }
  u=$(printf '%s\n' "${u%/}" | sed -nE 's#^(https?://|ssh://)?(git@)?(www\.)?github\.com[:/]+([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$#\4#p')
  [[ -n $u ]] && printf '%s\n' "${u%.git}"
}
repo=$(repo_of "$sut") || repo=''
[[ -n $repo ]] || skip "$sut isn't on GitHub"
owner=${repo%%/*} name=${repo#*/}
command -v "$gh" > /dev/null 2>&1 || skip "gh isn't installed"
command -v jq > /dev/null 2>&1 || skip "jq isn't installed"
if ! why=$(timeout 20 "$gh" auth status 2>&1); then
  skip "gh isn't logged in, or GitHub didn't answer: $(printf '%s\n' "$why" | grep -v '^[[:space:]]*$' | head -1 | sed 's/^[[:space:]]*//')"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
calls=0
errors=()

# gql <out file> <query> [<-f or -F field>...]: one GraphQL call. A reply
# with data counts even when GitHub adds errors, such as for a number that
# names no issue.
gql() {
  local f=$1 q=$2
  shift 2
  if (($(date +%s) >= deadline)); then
    errors+=("out of time before $(basename "$f" .json)")
    return 1
  fi
  calls=$((calls + 1))
  timeout 30 "$gh" api graphql -f query="$q" "$@" > "$f" 2> "$tmp/err" || true
  if jq -e '.data' "$f" > /dev/null 2>&1; then return 0; fi
  errors+=("$(basename "$f" .json): $(head -1 "$tmp/err" | cut -c1-160)")
  return 1
}

# GraphQL refuses a query that defines a fragment it doesn't use.
FRAG_I='fragment I on Issue { __typename number title url state createdAt closedAt body author { login } authorAssociation labels(first: 10) { nodes { name } } c1: comments(first: 3) { nodes { author { login } authorAssociation body } } c2: comments(last: 5) { nodes { author { login } authorAssociation body } } }'
FRAG_P='fragment P on PullRequest { __typename number title url state merged mergedAt createdAt closedAt body author { login } authorAssociation labels(first: 10) { nodes { name } } c1: comments(first: 3) { nodes { author { login } authorAssociation body } } c2: comments(last: 5) { nodes { author { login } authorAssociation body } } closingIssuesReferences(first: 10) { nodes { number } } }'

# The first call tells a GitHub that answers from one that doesn't.
gql "$tmp/labels.json" 'query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) {
  a: labels(first: 20, query: "bug") { nodes { name } }
  b: labels(first: 20, query: "defect") { nodes { name } }
  c: labels(first: 20, query: "regression") { nodes { name } } } }' -f owner="$owner" -f name="$name" ||
  skip "GitHub didn't answer for $repo: ${errors[0]#*: }"
jq -e '.data.repository' "$tmp/labels.json" > /dev/null 2>&1 || skip "GitHub has no repo $repo"
mapfile -t labels < <(jq -r '[.data.repository[]?.nodes[]?.name] | unique | .[]
  | select(test("(^|[^a-z])(bug|defect|regression)"; "i")) | select(test("not.?a.?bug|^invalid|wontfix"; "i") | not)' "$tmp/labels.json")

# The commit messages, newest first, each ended by 0x1e.
if [[ -n $gitdir ]] && git -C "$gitdir" rev-parse -q --verify HEAD > /dev/null 2>&1; then
  git -C "$gitdir" log -n 3000 --format='%B%x1e' HEAD > "$tmp/messages"
else
  : > "$tmp/messages"
  after=()
  for ((p = 1; p <= pages; p++)); do
    gql "$tmp/history-$p.json" 'query($owner: String!, $name: String!, $after: String) { repository(owner: $owner, name: $name) {
      defaultBranchRef { target { ... on Commit { history(first: 100, after: $after) { pageInfo { hasNextPage endCursor } nodes { message } } } } } } }' \
      -f owner="$owner" -f name="$name" "${after[@]}" || break
    jq -j '.data.repository.defaultBranchRef.target.history.nodes[]?.message | . + "\u001e"' "$tmp/history-$p.json" >> "$tmp/messages"
    [[ $(jq -r '.data.repository.defaultBranchRef.target.history.pageInfo.hasNextPage' "$tmp/history-$p.json") == true ]] || break
    after=(-f after="$(jq -r '.data.repository.defaultBranchRef.target.history.pageInfo.endCursor' "$tmp/history-$p.json")")
  done
fi
python3 "$here/history.py" refs < "$tmp/messages" | head -n "$max" > "$tmp/refs.tsv"

# search <tag> <query>: up to 100 issues or PRs, tagged with why they came.
search() {
  gql "$tmp/search-$1.json" "query(\$q: String!) { search(query: \$q, type: ISSUE, first: 100) { nodes { ...I ...P } } } $FRAG_I $FRAG_P" -f q="$2" || return 0
}
# A label list goes in as a JSON array, which is also a GraphQL list.
if ((${#labels[@]})); then
  list=$(printf '%s\n' "${labels[@]}" | jq -R . | jq -sc .)
  gql "$tmp/search-bug-label.json" "query(\$owner: String!, \$name: String!) { repository(owner: \$owner, name: \$name) {
    issues(labels: $list, first: 100, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { ...I } } } } $FRAG_I" \
    -f owner="$owner" -f name="$name" || true
fi
search bug-title "repo:$repo is:issue bug in:title"
search fix-pr "repo:$repo is:pr is:merged fix in:title"

# fetch_numbers <tag> <number>...: those issues and PRs, 50 a call.
fetch_numbers() {
  local tag=$1 i=0 q n
  shift
  while (($#)); do
    q=''
    for n in "${@:1:50}"; do q+=" n$n: issueOrPullRequest(number: $n) { ...I ...P }"; done
    shift $(($# < 50 ? $# : 50))
    i=$((i + 1))
    gql "$tmp/num-$tag-$i.json" "query(\$owner: String!, \$name: String!) { repository(owner: \$owner, name: \$name) {$q } } $FRAG_I $FRAG_P" \
      -f owner="$owner" -f name="$name" || true
  done
}
mapfile -t nums < <(cut -f1 "$tmp/refs.tsv")
((${#nums[@]} == 0)) || fetch_numbers refs "${nums[@]}"
# The issues a fetched PR closes, when not fetched yet.
mapfile -t closes < <(cat "$tmp"/num-*.json "$tmp"/search-*.json 2> /dev/null | jq -r '
  [.. | objects | select(.__typename? == "PullRequest") | .closingIssuesReferences.nodes[]?.number] | .[]' | sort -un)
mapfile -t have < <(cat "$tmp"/num-*.json "$tmp"/search-*.json 2> /dev/null | jq -r '.. | objects | select(.__typename?) | .number' | sort -un)
mapfile -t closes < <(comm -23 <(printf '%s\n' "${closes[@]}" | sed '/^$/d' | sort) <(printf '%s\n' "${have[@]}" | sed '/^$/d' | sort) | sort -n | head -n "$max")
((${#closes[@]} == 0)) || fetch_numbers closes "${closes[@]}"

# One item per number, best reason first, clipped, capped.
mkdir -p "$(dirname "$out")"
errs=$(printf '%s\n' "${errors[@]}" | jq -R . | jq -s 'map(select(length > 0))')
{
  for f in "$tmp"/search-*.json; do
    [[ -f $f ]] || continue
    t=$(basename "$f" .json); t=${t#search-}
    jq -c --arg tag "${t%-*}" '.data | .. | objects | select(has("__typename") and has("number"))
      | {tag: (if $tag == "fix" then "fix-pr" else "bug" end), n: .}' "$f"
  done
  for f in "$tmp"/num-*.json; do
    [[ -f $f ]] || continue
    jq -c --slurpfile refs <(jq -R 'split("\t") | {n: (.[0] | tonumber), tag: .[1]}' "$tmp/refs.tsv") '
      ($refs | map({key: (.n | tostring), value: .tag}) | from_entries) as $why
      | .data.repository // {} | to_entries[] | .value | select(. != null)
      | {tag: ($why[.number | tostring] // "closed-by-pr"), n: .}' "$f"
  done
} | jq -s --arg repo "$repo" --argjson max "$max" --argjson calls "$calls" --argjson errors "$errs" '
  def clip($k): (. // "") | if length > $k then .[0:$k] + " [clipped]" else . end;
  def rank: {commit: 0, bug: 1, "closed-by-pr": 2, "fix-pr": 3, ref: 4}[.] // 5;
  def maint: . == "OWNER" or . == "MEMBER" or . == "COLLABORATOR";
  def item($n):
    { number: $n.number,
      kind: (if $n.__typename == "PullRequest" then "pr" else "issue" end),
      state: (if $n.merged == true then "merged" else (($n.state // "") | ascii_downcase) end),
      title: $n.title, url: $n.url, created: $n.createdAt, closed: $n.closedAt,
      author: $n.author.login?, association: $n.authorAssociation,
      labels: [$n.labels.nodes[]?.name],
      body: ($n.body | clip(4000)),
      comments: ([($n.c1.nodes // [])[], ($n.c2.nodes // [])[]] | reduce .[] as $c ([]; if any(.[]; .body == $c.body) then . else . + [$c] end)
        | to_entries | map(select(.key == 0 or (.value.authorAssociation | maint))) | map(.value) | .[0:5]
        | map({author: .author.login?, association: .authorAssociation, body: (.body | clip(1500))})),
      closes: [$n.closingIssuesReferences.nodes[]?.number] };
  group_by(.n.number)
  | map({item: item(.[0].n), why: (map(.tag) | unique | sort_by(rank)), open: (.[0].n.state == "OPEN")})
  | sort_by((.why[0] | rank), (if .why[0] == "bug" and .open then 0 else 1 end), -(.item.number))
  | .[0:$max]
  | map(.item + {why})
  | { repo: $repo, fetched: (now | todate), calls: $calls, errors: $errors,
      counts: { items: length, issues: map(select(.kind == "issue")) | length, prs: map(select(.kind == "pr")) | length,
                commit: map(select(.why | index("commit"))) | length,
                open_bugs: map(select(.kind == "issue" and .state == "open" and (.why | index("bug")))) | length },
      items: . }' > "$out.tmp" && mv "$out.tmp" "$out"

if [[ -s $out ]]; then
  jq -r --arg out "$out" '"history-fetch: \(.counts.items) items (\(.counts.issues) issues, \(.counts.prs) pull requests, \(.counts.commit) named by fix commits, \(.counts.open_bugs) open bugs) in \(.calls) calls\(if (.errors | length) > 0 then ", \(.errors | length) failed" else "" end), \($out)"' "$out"
else
  rm -f "$out.tmp"
  skip "no JSON written for $repo"
fi

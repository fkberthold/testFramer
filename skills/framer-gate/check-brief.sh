#!/usr/bin/env bash
# Hold a worker's brief against its red-run log and its branch, so the gate
# can show Frank the brief instead of the whole diff.
# usage: check-brief.sh --brief F --red F --repo ROOT --branch B
#          [--base main] [--oracle "<the bead's Oracle line>"]
#          [--kind test|capability] [--budget N] [--templates DIR]
#          [--proof "<Proof line>"] [--target "<Target line>"]
#
# Prints one "mismatch:" or "brief:" line per problem, then the key lines'
# code, then the diff's line count against the budget. A diff more than
# twice its budget gets a "far over budget:" line, which doesn't fail the
# check. Exit 0 with "ok: brief matches the red run", 1 on any problem, 2
# when it couldn't run. The formats are in framer-work's brief.md and
# red-run.sh. With --kind capability and --templates, it also prints one
# "template:" line a changed file with its cmp result, and "template copy:"
# when every file is byte-identical to its template.
#
# When the bead's Proof or Target names a SUT line, as sut/app/x.py:88 or
# x.py:88 for a file under sut/, the red run's break must change a file
# under sut/. In run 7 four beads proved a SUT line by editing their own
# expected value, which shows nothing about the SUT (.113).
set -uo pipefail

brief='' red='' repo='' branch='' base=main oracle='' kind=test budget='' templates='' proof='' target=''
while [[ $# -gt 0 ]]; do
  case $1 in
    --brief) brief=$2 ;;
    --red) red=$2 ;;
    --repo) repo=$2 ;;
    --branch) branch=$2 ;;
    --base) base=$2 ;;
    --oracle) oracle=$2 ;;
    --kind) kind=$2 ;;
    --budget) budget=$2 ;;
    --templates) templates=$2 ;;
    --proof) proof=$2 ;;
    --target) target=$2 ;;
    *) sed -n '4,7p' "$0" >&2; exit 2 ;;
  esac
  shift 2 || { sed -n '4,7p' "$0" >&2; exit 2; }
done
if [[ -z $brief || -z $red || -z $repo || -z $branch ]]; then
  sed -n '4,7p' "$0" >&2
  exit 2
fi
g=(git -C "$repo")
"${g[@]}" rev-parse -q --verify "$branch^{commit}" >/dev/null || { echo "check-brief.sh: no branch $branch" >&2; exit 2; }

problems=()
say() { problems+=("$1"); }

# The value of a "Name: value" line in the brief.
field() { sed -n "s/^$1:[[:space:]]*//p" "$brief" | head -1; }

changed=$("${g[@]}" diff --name-only "$base...$branch")

if [[ ! -f $brief ]]; then
  say "brief: missing $brief"
else
  for f in Proves Oracle Break Fails Message Key\ lines Guesses; do
    grep -q "^$f:" "$brief" || say "brief: no $f line"
  done
  n=$(wc -l < "$brief")
  ((n <= 30)) || say "brief: $n lines, limit 30"

  # Oracle: the brief cites entries the bead cites. A capability has none.
  # A docstring cite, "docstring <path>:<line>", counts (testFramer-own.124).
  # So does a cited standard definition, "definition <name>", which the
  # test computes apart from the SUT (testFramer-6ew.6). The bead's line
  # names entries only, so a definition isn't held to it.
  ids=$(field Oracle | grep -oE '\b(dict|doc|inv|char)-[a-z0-9-]*[0-9]\b|\bdocstring [^ ,:]+:[0-9]+' | sort -u)
  if [[ -z $ids ]]; then
    [[ $kind == capability ]] || field Oracle | grep -qE '\bdefinition [^ ,]' || say "brief: Oracle cites no entry"
  elif [[ -n $oracle ]]; then
    while IFS= read -r id; do
      grep -qwF -- "$id" <<<"$oracle" || say "brief: Oracle cites $id, which the bead's Oracle line doesn't"
    done <<<"$ids"
  fi

  # Key lines: "- path:N" or "- path:N-M", in files this bead changed.
  refs=$(awk '/^Key lines:/ { on = 1; next } on && /^[A-Z][a-z ]*:/ { exit } on && /^- / { print $2 }' "$brief")
  total=0
  shown=''
  for ref in $refs; do
    if [[ ! $ref =~ ^([^:]+):([0-9]+)(-([0-9]+))?$ ]]; then
      say "brief: key line $ref isn't path:line or path:start-end"
      continue
    fi
    p=${BASH_REMATCH[1]} a=${BASH_REMATCH[2]} b=${BASH_REMATCH[4]:-${BASH_REMATCH[2]}}
    total=$((total + b - a + 1))
    if ! grep -qxF -- "$p" <<<"$changed"; then
      say "brief: key line $ref is in a file this bead didn't change"
      continue
    fi
    len=$("${g[@]}" show "$branch:$p" | wc -l)
    if ((b > len)); then
      say "brief: key line $ref is past the end of the file ($len lines)"
      continue
    fi
    shown+=$("${g[@]}" show "$branch:$p" | awk -v p="$p" -v a="$a" -v b="$b" 'NR >= a && NR <= b { print p ":" NR ": " $0 }')$'\n'
  done
  if [[ -z $refs ]]; then say "brief: no key lines"
  elif ((total > 10)); then say "brief: $total key lines, limit 10"
  fi
fi

# The red run: it failed, it broke something, and it failed the way the
# brief says.
if [[ ! -f $red ]]; then
  say "mismatch: no red log at $red"
elif [[ -f $brief ]]; then
  ex=$(sed -n 's/^Exit:[[:space:]]*//p' "$red" | head -1)
  [[ $ex =~ ^[0-9]+$ && $ex != 0 ]] || say "mismatch: the red run passed (Exit: ${ex:-none})"
  brk=$(awk '/^--- break$/ { on = 1; next } /^--- output$/ { exit } on' "$red")
  out=$(awk 'on; /^--- output$/ { on = 1 }' "$red")
  [[ -n $brk ]] || say "mismatch: the red log holds no break"
  fails=$(field Fails) msg=$(field Message)
  if [[ -n $fails ]] && ! grep -qF -- "$fails" <<<"$out"; then
    say "mismatch: the brief says $fails fails, the red run's output doesn't name it"
  fi
  if [[ -n $msg ]] && ! grep -qF -- "$msg" <<<"$out"; then
    say "mismatch: the brief's message \"$msg\" isn't in the red run's output"
  fi
  bpath=$(field Break | grep -oE '[A-Za-z0-9_./-]+:[0-9]+' | head -1 | sed 's/:[0-9]*$//')
  broke=$(sed -n 's|^+++ b/||p' <<<"$brk" | sort -u)
  if [[ -n $bpath && -n $brk ]] && ! grep -qxF -- "$bpath" <<<"$broke"; then
    say "mismatch: the brief says the break was in $bpath, the red run changed $(paste -sd' ' <<<"$broke")"
  fi
  # A SUT line in Proof or Target: the break goes under sut/.
  sutref=''
  if [[ -n $proof$target && -n $brk ]]; then
    sutfiles=$("${g[@]}" ls-tree -r --name-only "$branch" -- sut)
    while IFS= read -r ref; do
      [[ -n $ref ]] || continue
      p=${ref%:*}
      [[ $p == sut/* ]] && { sutref=$ref; break; }
      while IFS= read -r f; do
        [[ -n $f && $f == */"$p" ]] && { sutref=$ref; break 2; }
      done <<<"$sutfiles"
    done < <(grep -oE '[A-Za-z0-9_./-]+:[0-9]+' <<<"$proof $target")
  fi
  if [[ -n $sutref ]] && ! grep -q '^sut/' <<<"$broke"; then
    say "mismatch: the bead's Proof names $sutref, a SUT line, but the red run changed only $(paste -sd' ' <<<"$broke"). Break the SUT under sut/, not the test."
  fi
fi

for p in "${problems[@]}"; do echo "$p"; done
if [[ -n ${shown:-} ]]; then
  echo "--- key lines"
  printf '%s' "$shown"
fi

# A capability's files against the templates setup ships, one cmp result a
# file. When every file is a copy, the route merges it on its own
# (testFramer-own.146). A changed byte or a file with no template is new
# code, so Frank reads it live.
if [[ $kind == capability && -n $templates ]]; then
  rel=${templates#"$repo"/}
  same=0 all=0
  while IFS= read -r p; do
    [[ -n $p ]] || continue
    all=$((all + 1))
    if [[ ! -f $templates/$p ]]; then
      echo "template: $p has no template"
    elif "${g[@]}" show "$branch:$p" 2>/dev/null | cmp -s - "$templates/$p"; then
      echo "template: $p cmp identical to $rel/$p"
      same=$((same + 1))
    else
      echo "template: $p differs from $rel/$p"
    fi
  done <<<"$changed"
  if ((all > 0 && same == all)); then echo "template copy: $all files cmp identical to their templates"; fi
fi

# Lines Frank would read in the whole diff, less files copied byte for byte
# from the templates setup ships.
lines=0
while IFS=$'\t' read -r add del p; do
  [[ -n ${p:-} ]] || continue
  if [[ -n $templates && $p == harness/* && -f $templates/$p ]] &&
    "${g[@]}" show "$branch:$p" 2>/dev/null | cmp -s - "$templates/$p"; then
    continue
  fi
  [[ $add == - ]] && add=0 del=0
  lines=$((lines + add + del))
done < <("${g[@]}" diff --numstat "$base...$branch")
if [[ -n $budget ]]; then
  echo "lines: $lines, budget $budget"
  ((lines <= 2 * budget)) || echo "far over budget: $lines lines, budget $budget"
else
  echo "lines: $lines"
fi

if ((${#problems[@]} > 0)); then exit 1; fi
echo "ok: brief matches the red run"

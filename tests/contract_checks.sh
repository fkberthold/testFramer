#!/usr/bin/env bash
# Agreement checks between the contract in docs/design/skills.md and the
# skills, agents, templates, PLAN_B.md and the manual. tests/contract.bats runs each one
# on the real files and on a copy with a planted defect. These cover what
# tests/skills_static.sh doesn't: values and vocabularies, not names and paths.
#
# Usage: tests/contract_checks.sh <check> [root]
#
# A check prints one "path:line: problem" per problem, with the path relative
# to root, and exits 1 when it printed any. Exit 2 means it couldn't run.
#
# shellcheck disable=SC2329,SC2016
# The checks are called by name, and the awk programs are single-quoted.
set -uo pipefail

[[ $# -ge 1 ]] || { sed -n '7,10p' "$0" >&2; exit 2; }
CHECK=$1
ROOT=${2:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$ROOT" || exit 2
export LC_ALL=C
CONTRACT=docs/design/skills.md
[[ -f $CONTRACT ]] || { echo "$CONTRACT: missing" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# The rows of the table in $2 (default the contract) whose header row starts
# with "$1", one row per line, cells trimmed and joined by tabs, each row
# prefixed with its line number and a tab.
table() {
  awk -v head="$1" '
    index($0, head) == 1 { on = 1; next }
    on && /^\|---/ { next }
    on && /^\|/ {
      n = split($0, c, "|"); row = NR
      for (i = 2; i < n; i++) { gsub(/^ +| +$/, "", c[i]); row = row "\t" c[i] }
      print row; next
    }
    on { exit }' "${2:-$CONTRACT}"
}

# Every `code span` in stdin, one per line.
spans() { grep -oE '`[^`]+`' | tr -d '`'; }

# A <placeholder> of any wording becomes <>, so tool-<layer> matches tool-<l>.
generic() { sed -E 's/<[^>]*>/<>/g'; }

layers() { grep -m1 'Layer names are' "$CONTRACT" | grep -oE '`[a-z0-9]+`' | tr -d '`' | paste -sd'|'; }

line_of() { local n; n=$(grep -n -m1 -E -- "$2" "$1" | cut -d: -f1); echo "${n:-1}"; }

# Skill, agent and template text files that ship, without bats tests, which
# plant bad values on purpose.
rig_files() {
  # Vendored libraries in the viewer aren't the rig's text.
  find skills agents templates -type f ! -name '*.bats' ! -path '*/vendor/*' 2>/dev/null | sort | while read -r f; do
    grep -Iq . "$f" 2>/dev/null && echo "$f"
  done
}

# Report each "file:line:value" on stdin whose value isn't in the allowed
# list $1 (newline separated, may hold regexes when $3 is "re"), as
# "<value> isn't a $2 in <contract>".
not_in() {
  ALLOWED="$1" WHAT="$2" MODE="${3:-}" CONTRACT="$CONTRACT" awk -F: '
    BEGIN { n = split(ENVIRON["ALLOWED"], a, "\n") }
    {
      v = $0; sub(/^[^:]*:[^:]*:/, "", v); ok = 0
      for (i = 1; i <= n && !ok; i++)
        if (a[i] != "" && (ENVIRON["MODE"] == "re" ? v ~ ("^" a[i] "$") : v == a[i])) ok = 1
      if (!ok) print $1 ":" $2 ": " v " isn'"'"'t a " ENVIRON["WHAT"] " in " ENVIRON["CONTRACT"]
    }'
}

# --- Checks ------------------------------------------------------------------

# Copied to harness/ in a git repo, the template ignores results and Python
# caches at any depth, and keeps test files.
check_harness_ignore() {
  local t=templates/harness r=$TMP/repo p
  [[ -f $t/.gitignore ]] || { echo "$t/.gitignore:1: missing"; return; }
  git init -q "$r" && cp -R "$t" "$r/harness"
  # A global gitignore could hide what the template misses.
  git -C "$r" config core.excludesFile /dev/null
  for p in harness/results/summary.json harness/support/lifecycle/__pycache__/fixture.cpython-313.pyc \
    harness/e2e/__pycache__/conftest.cpython-313.pyc harness/__pycache__/x.pyc; do
    git -C "$r" check-ignore -q "$p" || echo "$t/.gitignore:1: $p isn't ignored"
  done
  for p in harness/run harness/README.md harness/e2e/test_happy_path.py harness/support/lifecycle/env.sh; do
    ! git -C "$r" check-ignore -q "$p" || echo "$t/.gitignore:1: $p is ignored"
  done
}

# Each label a bd command sets, removes or filters on, and each label in a
# graph node, is in section 6: the label table or the bead table's Labels.
check_labels() {
  local allowed
  allowed=$( { table "| Label | Means |" | cut -f2 | spans
    table "| Bead | ID |" | cut -f4 | spans; } | sed -E "s/<layer>/($(layers))/; s/<[^>]*>/[a-z0-9-]+/g" | sort -u)
  # shellcheck disable=SC2046
  {
    grep -noE -- '--(add-label|remove-label|label-any|label)[ =][A-Za-z0-9:,_<>-]+' $(rig_files) "$CONTRACT" /dev/null |
      sed -E 's/--[a-z-]+[ =]//' | awk -F: '{ n = split($3, v, ","); for (i = 1; i <= n; i++) print $1 ":" $2 ":" v[i] }'
    grep -noE '"labels": \[[^]]*\]' $(rig_files) "$CONTRACT" /dev/null |
      awk -F: '{ l = $0; sub(/^[^:]*:[^:]*:/, "", l); while (match(l, /"[^"]*"/)) { v = substr(l, RSTART + 1, RLENGTH - 2); l = substr(l, RSTART + RLENGTH); if (v != "labels") print $1 ":" $2 ":" v } }'
  } | grep -v '<' | not_in "$allowed" label re
}

# Each status a bd command or graph node sets or filters on is in section 6's
# status table.
check_statuses() {
  local allowed
  allowed=$(table "| Status | Means |" | cut -f2)
  # shellcheck disable=SC2046
  {
    grep -noE -- '--status[ =][a-z_,]+' $(rig_files) "$CONTRACT" /dev/null |
      sed -E 's/--status[ =]//' | awk -F: '{ n = split($3, v, ","); for (i = 1; i <= n; i++) print $1 ":" $2 ":" v[i] }'
    grep -noE '"status": "[a-z_]+"' $(rig_files) "$CONTRACT" /dev/null | sed -E 's/"status": "([a-z_]+)"/\1/'
  } | not_in "$allowed" status
}

# Each metadata key the rig sets or reads is one section 9 sets.
check_metadata() {
  local allowed
  allowed=$(grep -oE -- '--set-metadata [a-z_]+' "$CONTRACT" | sed 's/.* //' | sort -u)
  [[ -n $allowed ]] || { echo "$CONTRACT:1: names no --set-metadata key"; return; }
  # shellcheck disable=SC2046
  grep -noE -- '--set-metadata [a-z_]+|metadata\.[a-z_]+' $(rig_files) /dev/null |
    sed -E 's/--set-metadata |metadata\.//' | not_in "$allowed" "metadata key"
}

# run.env: the template's keys and values match section 4's defaults, every
# key the rig appends is a default or a run-time key, and PLAN_B.md's
# fallback defaults and clock table carry the template's values.
check_run_env() {
  local t=templates/framer/run.env defaults runtime
  defaults=$(awk '/Setup copies the defaults/ { want = 1; next }
    want && /^```/ { if (inb) exit; inb = 1; next }
    inb && /^[A-Z][A-Z0-9_]*=/ { print NR ":" $0 }' "$CONTRACT")
  runtime=$(table "| Key | Appended |" | cut -f2 | spans | sed 's/=.*//')
  [[ -n $defaults ]] || { echo "$CONTRACT:1: no defaults block after \"Setup copies the defaults\""; return; }
  # The template against the contract, both ways.
  DEF="$defaults" T="$t" C="$CONTRACT" awk -F= '
    BEGIN { n = split(ENVIRON["DEF"], d, "\n"); for (i = 1; i <= n; i++) { split(d[i], p, ":"); split(p[2], kv, "="); want[kv[1]] = kv[2]; at[kv[1]] = p[1] } }
    /^[A-Z][A-Z0-9_]*=/ {
      seen[$1] = 1
      if (!($1 in want)) print ENVIRON["T"] ":" NR ": " $1 " isn'"'"'t in " ENVIRON["C"] " section 4 defaults"
      else if (want[$1] != $2) print ENVIRON["C"] ":" at[$1] ": " $1 " is " want[$1] " in " ENVIRON["C"] ", " $2 " in " ENVIRON["T"]
    }
    END { for (k in want) if (!(k in seen)) print ENVIRON["C"] ":" at[k] ": " k " is a default, but " ENVIRON["T"] " doesn'"'"'t set it" }' "$t"
  # Keys the rig appends.
  # shellcheck disable=SC2046
  grep -nE '>>[[:space:]]*("?\$E"?|[^ ]*run\.env)' $(rig_files) PLAN_B.md /dev/null |
    grep -oE '^[^:]+:[0-9]+:|echo ["'"'"']?[A-Z][A-Z0-9_]*=' | awk '/^[^:]+:[0-9]+:$/ { at = $0; next } { k = $0; sub(/^echo ["'"'"']?/, "", k); sub(/=$/, "", k); print at k }' |
    KEYS="$(sed 's/^[0-9]*://; s/=.*//' <<<"$defaults"; echo "$runtime")" awk -F: '
      BEGIN { n = split(ENVIRON["KEYS"], k, "\n"); for (i = 1; i <= n; i++) ok[k[i]] = 1 }
      !($3 in ok) { print $1 ":" $2 ": appends " $3 ", which isn'"'"'t a default or run-time key in section 4" }'
  # PLAN_B.md values.
  [[ -f PLAN_B.md ]] || return 0
  {
    grep -nE "printf '%s\\\\n' [A-Z][A-Z0-9_]*=" PLAN_B.md | grep -oE '^[0-9]+:|[A-Z][A-Z0-9_]*=[0-9]+' | awk '/:$/ { at = $0; next } { print at $0 }'
    awk '/^\| [A-Z][A-Z0-9_]* \| [0-9]+ \|/ { split($0, c, "|"); gsub(/ /, "", c[2]); gsub(/ /, "", c[3]); print NR ":" c[2] "=" c[3] }' PLAN_B.md
  } | T="$t" awk -F'[:=]' '
    BEGIN { while ((getline l < ENVIRON["T"]) > 0) if (l ~ /^[A-Z][A-Z0-9_]*=/) { split(l, kv, "="); v[kv[1]] = kv[2] } }
    !($2 in v) { print "PLAN_B.md:" $1 ": " $2 " isn'"'"'t in " ENVIRON["T"]; next }
    v[$2] != $3 { print "PLAN_B.md:" $1 ": " $2 " is " $3 ", " ENVIRON["T"] " has " v[$2] }'
}

# The field lines in the test and capability description templates, in order,
# from the fenced block in $1 that opens with "<1 to 3 sentences" plus $2.
template_fields() {
  awk -v open="$2" '
    /^ *```/ { if (inb) { if (want) { print at "\t" f; exit } inb = 0; next } inb = 1; first = 1; next }
    inb && first { first = 0; want = (index($0, "<1 to 3 sentences" open) == 1); at = NR; f = ""; next }
    inb && want && /^[A-Z][a-z]+:/ { k = $0; sub(/:.*/, "", k); f = f (f == "" ? "" : ",") k }' "$1"
}

# Section 6's description templates, framer-plan's and the field list
# check-plan.sh uses to tell prose from fields all hold the same fields.
check_bead_fields() {
  local plan=skills/framer-plan/SKILL.md cp=skills/framer-plan/check-plan.sh kind open c p union listed
  for kind in test capability; do
    if [[ $kind == test ]]; then open=" for interviewers"; else open=": what tests get"; fi
    c=$(template_fields "$CONTRACT" "$open")
    p=$(template_fields "$plan" "$open")
    [[ -n $c ]] || { echo "$CONTRACT:1: no $kind description template"; continue; }
    [[ -n $p ]] || { echo "$plan:1: no $kind description template"; continue; }
    [[ ${c#*$'\t'} == "${p#*$'\t'}" ]] ||
      echo "$plan:${p%%$'\t'*}: $kind template fields ${p#*$'\t'}, $CONTRACT:${c%%$'\t'*} has ${c#*$'\t'}"
    union+="${c#*$'\t'},"
  done
  union=$(tr ',' '\n' <<<"$union" | sed '/^$/d' | sort -u | paste -sd,)
  listed=$(grep -oE 'test\("\^\(([A-Za-z|]+)\):"\)' "$cp" | head -1 | sed -E 's/.*\(([A-Za-z|]+)\).*/\1/' | tr '|' '\n' | sort -u | paste -sd,)
  [[ $union == "$listed" ]] ||
    echo "$cp:$(line_of "$cp" 'def prose'): fields $listed, the templates in $CONTRACT have $union"
}

# The pick keys recon raises itself. report.md owns the rules, so the
# contract, the picks template and PLAN_B.md are held against it.
check_pick_keys() {
  local rules=skills/framer-recon/report.md want got f head at
  want=$(table "| Key | Live when |" "$rules" | cut -f2 | tr -d '`' | generic | sort -u)
  [[ -n $want ]] || { echo "$rules:1: no \"| Key | Live when |\" table"; return; }
  for f in "$CONTRACT" PLAN_B.md templates/framer/picks.md; do
    [[ -f $f ]] || continue
    case $f in
      "$CONTRACT") head="| Key | Asks |" ;;
      PLAN_B.md) head="| Key | Live when |" ;;
      *) head="" ;;
    esac
    if [[ -n $head ]]; then
      got=$(table "$head" "$f" | cut -f2 | tr -d '`' | generic | sort -u)
      at=$(grep -nF -m1 "$head" "$f" | cut -d: -f1)
    else
      at=$(line_of "$f" '^Keys:')
      got=$(awk '/^Keys:/ { on = 1 } on { s = s " " $0 } on && /any other/ { exit } END { print s }' "$f" |
        sed -E 's/^ *Keys: *//; s/,? *and any other.*//' | tr ',' '\n' | sed -E 's/^ +| +$//g' | generic | sort -u)
    fi
    comm -23 <(echo "$want") <(echo "$got") | sed "/^$/d; s|^|$f:$at: lacks |; s|\$|, which $rules raises|"
    comm -13 <(echo "$want") <(echo "$got") | sed "/^$/d; s|^|$f:$at: raises |; s|\$|, which $rules doesn't|"
  done
}

# framer-cap-entry copies the harness template, so its Files line lists the
# template's top-level files, wherever a Files list for it appears.
check_entry_files() {
  local want f
  want=$(find templates/harness -maxdepth 1 -type f -printf 'harness/%f\n' | sort | paste -sd,)
  for f in skills/framer-plan/SKILL.md PLAN_B.md "$CONTRACT"; do
    [[ -f $f ]] || continue
    grep -noE 'harness/run(, harness/[A-Za-z0-9._-]+)+' "$f" | while IFS=: read -r n list; do
      got=$(tr ',' '\n' <<<"$list" | sed 's/^ *//' | sort | paste -sd,)
      [[ $got == "$want" ]] || echo "$f:$n: framer-cap-entry Files $got, templates/harness/ holds $want"
    done
  done
  grep -q 'harness/run, harness/' skills/framer-plan/SKILL.md || echo "skills/framer-plan/SKILL.md:1: no framer-cap-entry Files list"
}

# PLAN_B.md's report block keeps the contract's labels in order, and R3 has
# a section for each lane but shape, which R2 covers.
check_plan_b() {
  local f=PLAN_B.md lanes l
  [[ -f $f ]] || { echo "$f:1: missing"; return; }
  diff <(awk '/^### report\.md/ { w = 1; next } w && /^```/ { if (inb) exit; inb = 1; next } inb && n++ > 0 && !/^DECIDE:/ { sub(/:.*/, ""); print }' "$CONTRACT") \
    <(awk '/^### R5\./ { w = 1; next } !w { next } /^```/ { if (inb) { if (rep) exit; inb = 0 } else { inb = 1; first = 1 } next }
           inb && first { first = 0; rep = ($0 ~ /^STATUS: /); next } inb && rep && !/^DECIDE:/ { sub(/:.*/, ""); print }' "$f") |
    sed -nE "s|^> (.*)|$f:$(line_of "$f" '^### R5\.'): report label \\1 isn't the contract's|p; s|^< (.*)|$f:$(line_of "$f" '^### R5\.'): report lacks the contract's \\1|p"
  lanes=$(tr '\n' ' ' < "$CONTRACT" | grep -oE 'The [a-z]+ lanes are [a-z, ]+ and [a-z]+\.' | head -1 |
    sed -E 's/^The [a-z]+ lanes are //; s/\.$//; s/,? and /, /' | tr ',' '\n' | tr -d ' ')
  for l in $lanes; do
    [[ $l == shape ]] && continue
    grep -qE "^\*\*$l\.\*\*" "$f" || echo "$f:$(line_of "$f" '^### R3\.'): R3 has no section for lane $l"
  done
}

# Frank's words (.84): the contract's "Frank says" table in section 3 and
# the manual's "What you say" table hold the same words, and a skill defines
# each one, so the orchestrator never offers a command nobody wrote.
check_franks_words() {
  local manual=docs/manual.md want got at mat w
  want=$(table "| Frank says | Effect |" | cut -f2 | spans | generic | sort -u)
  [[ -n $want ]] || { echo "$CONTRACT:1: no \"| Frank says | Effect |\" table"; return; }
  at=$(grep -nF -m1 "| Frank says | Effect |" "$CONTRACT" | cut -d: -f1)
  if [[ -f $manual ]]; then
    got=$(table "| Say | Effect |" "$manual" | cut -f2 | spans | generic | sort -u)
    mat=$(grep -nF -m1 "| Say | Effect |" "$manual" | cut -d: -f1)
    comm -23 <(echo "$want") <(echo "$got") | sed "/^$/d; s|^|$manual:${mat:-1}: lacks |; s|\$|, which $CONTRACT:$at lists|"
    comm -13 <(echo "$want") <(echo "$got") | sed "/^$/d; s|^|$manual:${mat:-1}: lists |; s|\$|, which $CONTRACT:$at doesn't|"
  fi
  while read -r w; do
    w=${w%% *}
    [[ -n $w ]] || continue
    # shellcheck disable=SC2046
    grep -qE "[\`\"]$w([\`\" ]|$)" $(find skills -name SKILL.md) ||
      echo "$CONTRACT:$at: Frank's word $w isn't defined in any skill"
  done <<<"$want"
  # Every phrase a skill offers Frank, as Say "<words>" or can say `<words>`,
  # must be a row of the table, its <placeholders> filled by any words. In
  # run 8 the session offered "accept all five", which no row allows (.141).
  local pats f n phrase
  pats=$(table "| Frank says | Effect |" | cut -f2 | spans | sed -E 's/[.]/\\./g; s/<[^>]*>|HH:MM/.+/g')
  for f in skills/framer-run/SKILL.md skills/framer-gate/SKILL.md skills/framer-start-early/SKILL.md \
      skills/framer-start-late/SKILL.md skills/framer-dictate/SKILL.md; do
    [[ -f $f ]] || continue
    grep -noE 'Say "[^"]+"|[Cc]an say [`"][^`"]+[`"]' "$f" | while IFS=: read -r n phrase; do
      phrase=$(sed -E 's/^([Ss]ay|[Cc]an say) //; s/^[`"]//; s/[`"]$//; s/<[^>]*>/x/g' <<<"$phrase")
      grep -qxE -f <(echo "$pats") <<<"$phrase" ||
        echo "$f:$n: offers \"$phrase\", which no row of $CONTRACT:$at allows"
    done
  done
}

fn="check_${CHECK//-/_}"
declare -F "$fn" >/dev/null || { echo "no check named $CHECK" >&2; exit 2; }
out=$("$fn")
rc=$?
[[ $rc -eq 2 ]] && exit 2
[[ -z $out ]] && exit 0
echo "$out"
exit 1

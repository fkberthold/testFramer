#!/usr/bin/env bash
# Static checks on the rig's skills, agents and run templates, held against
# the contract in docs/design/skills.md. tests/skills_static.bats runs each
# check on the real files and on a copy with a planted defect.
#
# Usage: tests/skills_static.sh <check> [root]
#
# A check prints one "path:line: problem" per problem, with the path relative
# to root, and exits 1 when it printed any. Exit 2 means it couldn't run.
# The checks are the function names below that start with "check_".
#
# shellcheck disable=SC2329,SC2016
# The checks are called by name, and the awk programs are single-quoted.
set -uo pipefail

[[ $# -ge 1 ]] || { sed -n '5,10p' "$0" >&2; exit 2; }
CHECK=$1
ROOT=${2:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$ROOT" || exit 2
CONTRACT=docs/design/skills.md
[[ -f $CONTRACT ]] || { echo "$CONTRACT: missing" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- What the contract says -------------------------------------------------

# The rows of the contract table whose header row starts with "$1", one row
# per line, with cells trimmed and joined by tabs.
table() {
  awk -v head="$1" '
    index($0, head) == 1 { on = 1; next }
    on && /^\|---/ { next }
    on && /^\|/ {
      n = split($0, c, "|"); row = ""
      for (i = 2; i < n; i++) { gsub(/^ +| +$/, "", c[i]); row = row (i > 2 ? "\t" : "") c[i] }
      print row; next
    }
    on { exit }' "$CONTRACT"
}

first_code_span() { sed -E 's/^[^`]*`([^`]*)`.*/\1/'; }

contract_skills() { table "| Skill | Owner |" | cut -f1; }

# The entry skills are the rows that --go starts.
entry_skills() { table "| Skill | Owner |" | awk -F'\t' '$3 ~ /--go/ { print $1 }'; }

# "framer-recon-map, -standup" names framer-recon-map and framer-recon-standup.
contract_agents() {
  table "| Agent | Owner |" | cut -f1 | tr -d '`' | awk -F', *' '{
    p = $1; sub(/-[^-]*$/, "-", p); print $1
    for (i = 2; i <= NF; i++) print (substr($i, 1, 1) == "-" ? p substr($i, 2) : $i)
  }'
}

contract_templates() { table "| testFramer source |" | cut -f1 | first_code_span; }

contract_lanes() {
  tr '\n' ' ' < "$CONTRACT" | grep -oE 'The [a-z]+ lanes are [a-z, ]+ and [a-z]+\.' | head -1 |
    sed -E 's/^The [a-z]+ lanes are //; s/\.$//; s/,? and /, /' | tr ',' '\n' | tr -d ' '
}

contract_layers() {
  grep -m1 'Layer names are' "$CONTRACT" | grep -oE '`[a-z0-9]+`' | tr -d '`'
}

# The entries under ".framer/" in section 2's tree, plus every .framer/ path
# the contract names anywhere else, such as .framer/.gitignore.
contract_framer_paths() {
  awk '
    /^```/ { inb = !inb; on = 0; next }
    inb && /^  \.framer\/ *$/ { on = 1; next }
    inb && on {
      if (match($0, /^ +/) && RLENGTH >= 4) { sub(/^ +/, ""); split($0, w, / +/); print w[1] }
      else on = 0
    }' "$CONTRACT"
  grep -oE '\.framer/[A-Za-z0-9_.<>/-]+' "$CONTRACT" | sed -E 's|^\.framer/||; s/[.,]+$//'
}

# KEY=value lines in the block after "Setup copies the defaults".
contract_run_env() {
  awk '/Setup copies the defaults/ { want = 1; next }
       want && /^```/ { if (inb) exit; inb = 1; next }
       inb { print }' "$CONTRACT"
}

# Keys only the run appends: the first column of the "Key | Appended" table.
contract_runtime_keys() {
  table "| Key | Appended |" | cut -f1 | first_code_span | sed 's/=.*//'
}

# Line 2 onward of the report block in section 5, as "LABEL:" plus padding.
contract_report_lines() {
  awk '/^### report\.md/ { want = 1; next }
       want && /^```/ { if (inb) exit; inb = 1; next }
       inb && n++ > 0 && !/^DECIDE:/ { print }' "$CONTRACT"
}

# Bead ID patterns from section 6, as regular expressions.
contract_bead_regexes() {
  local layers
  layers=$(contract_layers | paste -sd'|')
  table "| Bead | ID |" | cut -f2 | first_code_span |
    sed -E "s/<layer>/($layers)/g; s/<[a-z-]+>/[a-z0-9-]+/g; s/^/^/; s/$/\$/"
}

# --- What the rig holds -----------------------------------------------------

skill_files() { ls skills/*/SKILL.md 2>/dev/null; }
agent_files() { ls agents/*.md 2>/dev/null; }

# Every text file deployed from skills/, agents/ and templates/.
rig_files() {
  # Vendored libraries in the viewer aren't the rig's text.
  find skills agents templates -type f ! -path '*/vendor/*' 2>/dev/null | sort | while read -r f; do
    grep -Iq . "$f" 2>/dev/null && echo "$f"
  done
}

# The frontmatter of $1 as JSON, or nothing if it has none or it won't parse.
fm_json() {
  [[ $(head -1 "$1") == --- ]] || return 1
  yq --front-matter=extract -o=json '.' "$1" 2>/dev/null
}

line_of() { local n; n=$(grep -n -m1 -E "$2" "$1" | cut -d: -f1); echo "${n:-1}"; }

need_yq() {
  command -v yq >/dev/null || { echo "yq not installed" >&2; exit 2; }
}

# Each fenced block in $1 that holds shell, written to $TMP/block.<start>,
# with the list indent stripped and every <placeholder> made a plain word.
# A block holds shell when its fence says bash, sh, shell or zsh, or when it
# has no language and its first line starts like a command.
shell_blocks() {
  rm -f "$TMP"/block.*
  OUT=$TMP awk '
    function shell(lab, first) {
      if (lab ~ /^(bash|sh|shell|zsh)( |$)/) return 1
      if (lab != "") return 0
      return first ~ /^(#!|[A-Za-z_][A-Za-z0-9_]*=|\. |"\$|\[ |(bd|git|jq|grep|awk|sed|cat|echo|printf|date|mkdir|cp|rm|cd|devbox|timeout|ls|bash|sh|if|for|while)( |$))/
    }
    /^ *```/ {
      t = $0; sub(/^ *```/, "", t)
      if (!on) { on = 1; lab = t; start = NR; ind = match($0, /[^ ]/) - 1; n = 0; next }
      on = 0; first = ""
      for (i = 1; i <= n; i++) if (buf[i] !~ /^ *$/) { first = buf[i]; sub(/^ */, "", first); break }
      if (shell(lab, first)) {
        f = ENVIRON["OUT"] "/block." start
        for (i = 1; i <= n; i++) print buf[i] > f
        close(f)
      }
      next
    }
    on {
      l = $0
      if (ind > 0 && substr(l, 1, ind) ~ /^ *$/) l = substr(l, ind + 1)
      gsub(/<[a-z][^<>]*>/, "X", l)
      buf[++n] = l
    }' "$1"
}

# --- Checks ------------------------------------------------------------------

# Frontmatter parses as YAML, and name and description are set. A skill's
# name is its directory, and an agent's is its file name.
check_frontmatter() {
  need_yq
  local f want fm name
  for f in $(skill_files) $(agent_files); do
    if [[ $f == skills/* ]]; then want=$(basename "$(dirname "$f")"); else want=$(basename "$f" .md); fi
    if [[ $(head -1 "$f") != --- ]] || ! awk 'NR > 1 && /^---$/ { found = 1; exit } END { exit !found }' "$f"; then
      echo "$f:1: no frontmatter between --- lines"; continue
    fi
    if ! fm=$(fm_json "$f") || [[ $(jq -r 'type' <<<"$fm") != object ]]; then
      echo "$f:1: frontmatter isn't a YAML mapping: $(yq --front-matter=extract '.' "$f" 2>&1 >/dev/null | head -1)"; continue
    fi
    name=$(jq -r '.name // "" | strings' <<<"$fm")
    [[ -n $name ]] || echo "$f:1: frontmatter has no name"
    [[ -z $name || $name == "$want" ]] || echo "$f:$(line_of "$f" '^name:'): name is $name, the path says $want"
    [[ -n $(jq -r '.description // "" | strings' <<<"$fm") ]] || echo "$f:1: frontmatter has no description"
  done
}

# The skills and agents on disk are the ones the contract's section 1 lists.
check_inventory() {
  local n d
  for n in $(contract_skills); do
    [[ -f skills/$n/SKILL.md ]] || echo "$CONTRACT:$(line_of "$CONTRACT" "^\| $n \|"): skill $n has no skills/$n/SKILL.md"
  done
  for d in skills/*/; do
    n=$(basename "$d")
    contract_skills | grep -qx "$n" || echo "skills/$n:1: skill $n isn't in $CONTRACT section 1"
  done
  for n in $(contract_agents); do
    [[ -f agents/$n.md ]] || echo "$CONTRACT:$(line_of "$CONTRACT" '^\| Agent \|'): agent $n has no agents/$n.md"
  done
  for d in $(agent_files); do
    n=$(basename "$d" .md)
    contract_agents | grep -qx "$n" || echo "$d:1: agent $n isn't in $CONTRACT section 1"
  done
}

# Agents set background: true. A skills: list names real skills, and
# framer-worker preloads framer-work. An agent that uses the Skill tool and
# limits its tools must list Skill.
check_agents() {
  need_yq
  local f fm s
  for f in $(agent_files); do
    fm=$(fm_json "$f") || continue
    jq -e '.background == true' <<<"$fm" >/dev/null ||
      echo "$f:$(line_of "$f" '^background:'): background isn't true"
    for s in $(jq -r '.skills // [] | if type == "array" then .[] else . end' <<<"$fm"); do
      [[ -f skills/$s/SKILL.md ]] || echo "$f:$(line_of "$f" '^skills:'): skills names $s, which has no skills/$s/SKILL.md"
    done
    if jq -e 'has("tools")' <<<"$fm" >/dev/null && grep -q 'Skill tool' "$f" &&
      ! jq -r '.tools | if type == "array" then join(",") else tostring end' <<<"$fm" | grep -qw Skill; then
      echo "$f:$(line_of "$f" '^tools:'): body uses the Skill tool, but tools doesn't list Skill"
    fi
  done
  if [[ -f agents/framer-worker.md ]]; then
    fm=$(fm_json agents/framer-worker.md) &&
      { jq -e '.skills // [] | index("framer-work")' <<<"$fm" >/dev/null ||
        echo "agents/framer-worker.md:$(line_of agents/framer-worker.md '^skills:'): skills doesn't preload framer-work"; }
  fi
}

# Only the entry skills set disable-model-invocation: true. Every other skill
# says "Use only when" in its description.
check_invocation() {
  need_yq
  local f n fm entry
  entry=$(entry_skills)
  for f in $(skill_files); do
    n=$(basename "$(dirname "$f")")
    fm=$(fm_json "$f") || continue
    if grep -qx "$n" <<<"$entry"; then
      jq -e '.["disable-model-invocation"] == true' <<<"$fm" >/dev/null ||
        echo "$f:1: entry skill doesn't set disable-model-invocation: true"
    else
      ! jq -e '.["disable-model-invocation"] == true' <<<"$fm" >/dev/null ||
        echo "$f:$(line_of "$f" '^disable-model-invocation:'): only entry skills set disable-model-invocation, and the Skill tool can't call this one"
      jq -r '.description // ""' <<<"$fm" | grep -q 'Use only when' ||
        echo "$f:$(line_of "$f" '^description:'): description doesn't say \"Use only when\""
    fi
  done
}

# Every framer-* name is a skill, an agent or a bead ID from section 6. A
# name followed by <, $, { or * is a pattern and isn't checked. Every
# .claude/skills/ or .claude/agents/ path names a file the rig ships.
check_refs() {
  local known regexes f
  known=$( { contract_skills; contract_agents; for f in skills/*/ agents/*.md; do basename "$f" .md; done; } | sort -u)
  regexes=$(contract_bead_regexes)
  # shellcheck disable=SC2046
  KNOWN="$known" REGEXES="$regexes" awk '
    BEGIN {
      n = split(ENVIRON["KNOWN"], k, "\n"); for (i = 1; i <= n; i++) known[k[i]] = 1
      m = split(ENVIRON["REGEXES"], r, "\n")
    }
    {
      l = $0
      while (match(l, /framer-[a-z0-9-]*/)) {
        tok = substr(l, RSTART, RLENGTH); prev = substr(l, RSTART - 1, 1); next_c = substr(l, RSTART + RLENGTH, 1)
        l = substr(l, RSTART + RLENGTH)
        if (prev ~ /[A-Za-z0-9_.\/-]/ || next_c ~ /[<${*]/ || tok ~ /-$/) continue
        ok = (tok in known)
        for (i = 1; i <= m && !ok; i++) if (tok ~ r[i]) ok = 1
        if (!ok) print FILENAME ":" FNR ": " tok " is no skill, agent or bead ID pattern"
      }
    }' $(rig_files)
  # shellcheck disable=SC2046
  grep -noE '\.claude/(skills|agents)/[A-Za-z0-9_.*<>/-]+' $(rig_files) /dev/null |
    while IFS=: read -r file line p; do
      p=${p#.claude/}; p=${p%%[.,]}
      [[ $p == *[\<*]* ]] && continue
      [[ $p == */ ]] && p=${p%/}
      [[ -e $p ]] || echo "$file:$line: .claude/$p isn't shipped as $p"
    done
}

# Every .framer/ path is one the contract lays out in section 2. A <lane>
# is one of the lanes section 5 names.
check_paths() {
  local lanes allowed
  lanes=$(contract_lanes | paste -sd'|')
  [[ -n $lanes ]] || { echo "$CONTRACT:1: can't find the lane list" >&2; exit 2; }
  allowed=$(contract_framer_paths | sort -u)
  # shellcheck disable=SC2046
  grep -noE '\.framer/[A-Za-z0-9_.<>/$*{}-]*' $(rig_files) /dev/null |
    LANES="$lanes" ALLOWED="$allowed" awk '
      function rx(e,   dir, r) {
        dir = (e ~ /\/$/); sub(/\/$/, "", e)
        r = e; gsub(/\./, "\\.", r)
        gsub(/<lane>/, "(" ENVIRON["LANES"] "|@)", r)
        gsub(/<[^>]*>/, "[^/]+", r)
        return "^" r (dir ? "(/.*)?" : "") "$"
      }
      BEGIN {
        n = split(ENVIRON["ALLOWED"], a, "\n")
        for (i = 1; i <= n; i++) {
          if (a[i] == "") continue
          R[++m] = rx(a[i])
          if (a[i] ~ /\//) { d = a[i]; sub(/\/.*/, "", d); R[++m] = "^" d "/?$" }
        }
      }
      {
        split($0, p, ":"); file = p[1]; line = p[2]
        t = substr($0, length(file) + length(line) + 3); sub(/^\.framer\/?/, "", t)
        sub(/[.,:`)]+$/, "", t)
        if (t == "") next
        u = t
        gsub(/<[^>]*>|\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|\*/, "@", u)
        ok = 0
        for (i = 1; i <= m && !ok; i++) if (u ~ R[i]) ok = 1
        if (!ok) print file ":" line ": .framer/" t " isn'"'"'t in the layout in '"$CONTRACT"' section 2"
      }'
}

# Each recon lane agent names its own lane file, and framer-recon names
# recon/shape.md. A lane whose agent writes another name never reaches the
# report.
check_lanes() {
  local lane f
  for lane in $(contract_lanes); do
    if [[ $lane == shape ]]; then f=skills/framer-recon/SKILL.md
    elif [[ -f agents/framer-recon-$lane.md ]]; then f=agents/framer-recon-$lane.md
    elif [[ -f agents/framer-$lane.md ]]; then f=agents/framer-$lane.md
    else echo "$CONTRACT:$(line_of "$CONTRACT" 'lanes are'): lane $lane has no agent"; continue
    fi
    grep -q "recon/$lane\.md" "$f" || echo "$f:1: never names its lane file recon/$lane.md"
  done
}

# Every template section 1 lists exists, every file and directory in
# templates/framer/ is listed, and each file but report.md opens with a #
# header line.
check_templates() {
  local t f
  for t in $(contract_templates); do
    [[ -e $t ]] || echo "$CONTRACT:$(line_of "$CONTRACT" "^\| \`$t\`"): $t is listed but missing"
  done
  for f in templates/framer/*; do
    # A directory is listed with its trailing slash, and its files carry
    # their format their own way.
    if [[ -d $f ]]; then
      contract_templates | grep -qx "$f/" || echo "$f/:1: not listed in $CONTRACT section 1"
      continue
    fi
    contract_templates | grep -qx "$f" || echo "$f:1: not listed in $CONTRACT section 1"
    [[ $f == */report.md ]] && continue
    [[ $(head -c1 "$f") == "#" ]] || echo "$f:1: doesn't open with a # header giving its format"
  done
}

# The report template isn't final, keeps the contract's labels in order with
# values at column 15, and passes the fit check from framer-recon's rules.
check_report_template() {
  local t=templates/framer/report.md fit
  [[ -f $t ]] || { echo "$t:1: missing"; return; }
  head -1 "$t" | grep -q '^STATUS: ' || echo "$t:1: line 1 doesn't start with STATUS:"
  head -1 "$t" | grep -q '^STATUS: final' && echo "$t:1: starts as STATUS: final, so recon would count as done"
  contract_report_lines | awk -v t="$t" '
    { want[NR] = $0; sub(/:.*/, "", want[NR]) }
    END {
      n = 0
      while ((getline l < t) > 0) {
        if (++n == 1) continue
        lab = l; sub(/:.*/, "", lab)
        if (n - 1 > NR) print t ":" n ": a line past the contract'"'"'s " NR " fields"
        else if (lab != want[n - 1]) print t ":" n ": label " lab ", the contract has " want[n - 1]
        else if (substr(l, 15, 1) == " " || substr(l, 14, 1) != " ") print t ":" n ": value doesn'"'"'t start at column 15"
      }
      if (n - 1 < NR) print t ":" n ": stops before " want[n]
    }'
  fit=$(awk '/^## Fit/ { on = 1 } on && /^```bash/ { inb = 1; next } inb && /^```/ { exit } inb' skills/framer-recon/report.md)
  [[ -n $fit ]] || { echo "skills/framer-recon/report.md:1: no bash block under ## Fit"; return; }
  mkdir -p "$TMP/fit/.framer" && cp "$t" "$TMP/fit/.framer/report.md"
  ROOT="$TMP/fit" bash -c "$fit" | sed "s|^|$t:1: fit check: |"
}

# The picks template holds no determination: no "## key" block and no Pick:
# line, so the open-picks grep prints 0.
check_picks_template() {
  local t=templates/framer/picks.md
  grep -nE '^(## |Pick:)' "$t" | sed -E "s|^([0-9]+):.*|$t:\1: a determination in the template, recon writes these|"
}

# The expectations template holds no entry and no Conflict: line, so HOLES
# counts 0 doc conflicts.
check_expectations_template() {
  local t=templates/framer/expectations.md
  grep -nE '^(### |Conflict:)' "$t" | sed -E "s|^([0-9]+):.*|$t:\1: an entry or conflict in the template|"
}

# Every stakes line that isn't a # comment counts as Frank's, so the
# template holds only comments and blank lines.
check_stakes_template() {
  local t=templates/framer/stakes.md
  grep -nvE '^(#|[[:space:]]*$)' "$t" | sed -E "s|^([0-9]+):.*|$t:\1: counts as a stakes line from Frank|"
}

# run.env sources in bash and zsh, sets every default key from section 4 to
# a whole number, and leaves the keys only the run appends unset.
check_run_env() {
  local t=templates/framer/run.env k sh keys
  keys=$(contract_run_env | sed -n 's/=.*//p')
  for sh in bash zsh; do
    command -v "$sh" >/dev/null || continue
    for k in $keys; do
      # shellcheck disable=SC2016
      "$sh" -c '. "$1" && eval "v=\${$2-}" && [ -n "$v" ] && [ "$v" -eq "$v" ] 2>/dev/null' _ "$t" "$k" ||
        echo "$t:1: $sh doesn't get a whole number for $k"
    done
  done
  for k in $(contract_runtime_keys); do
    grep -n "^$k=" "$t" | sed -E "s|^([0-9]+):.*|$t:\1: sets $k, which only the run appends|"
  done
}

# Shell blocks in skills, agents and templates parse under bash -n or zsh -n.
check_shell_syntax() {
  local sh=$1 f b start msg n
  command -v "$sh" >/dev/null || { echo "$sh not installed" >&2; exit 2; }
  for f in $(rig_files); do
    [[ $f == *.md ]] || continue
    shell_blocks "$f"
    for b in "$TMP"/block.*; do
      [[ -e $b ]] || continue
      start=${b##*.}
      msg=$("$sh" -n "$b" 2>&1) && continue
      n=$(grep -oE '(line |:)[0-9]+' <<<"$msg" | head -1 | grep -oE '[0-9]+')
      echo "$f:$((start + ${n:-1})): $sh -n: $(head -1 <<<"$msg" | sed "s|^${b}[: ]*||")"
    done
  done
}
check_bash_syntax() { check_shell_syntax bash; }
check_zsh_syntax() { check_shell_syntax zsh; }

# Named blocks ("```bash <name>") are unique in their file, since tests pull
# snippets out by name.
check_shell_names() {
  local f
  for f in $(rig_files); do
    [[ $f == *.md ]] || continue
    awk -v f="$f" 'match($0, /^ *```(bash|sh|shell|zsh) +[a-z0-9-]+ *$/) {
      n = $NF; if (n in seen) print f ":" NR ": block name " n " is also used at line " seen[n]; else seen[n] = NR
    }' "$f"
  done
}

# No em dash and no semicolon in prose. Fenced blocks, indented code, inline
# code and shell code are exempt. Shell comments are prose.
check_prose() {
  local f kind
  for f in $(rig_files); do
    case $f in
      *.md) kind="md" ;;
      *.sh | *.bats | *.env | templates/harness/run) kind="sh" ;;
      *) if head -1 "$f" | grep -q '^#!'; then kind="sh"; else continue; fi ;;
    esac
    LC_ALL=C awk -v f="$f" -v kind="$kind" '
      function report(l) {
        gsub(/``[^`]*``|`[^`]*`/, "", l)
        if (index(l, "\342\200\224")) print f ":" NR ": em dash in prose"
        if (index(l, ";")) print f ":" NR ": semicolon in prose"
      }
      kind == "sh" { if ($0 ~ /^[[:space:]]*#/ && $0 !~ /^#!/ && $0 !~ /^[[:space:]]*# shellcheck /) report($0); next }
      /^ *```/ { fence = !fence; next }
      fence { next }
      /^[[:space:]]*$/ { blank = 1; next }
      /^    / && (blank || code) { code = 1; next }
      { code = 0; blank = 0; report($0) }' "$f"
  done
}

# No rig file names a company or person on this list. The list holds 32-bit
# FNV-1a hashes of lowercase words, so the file itself names no one. To add a
# word: printf '%s\n' word | tests/skills_static.sh hash-words
# FRAMER_DENIED_HASHES replaces the list, so a test can plant a harmless word.
# Each listed word prints its own line with its hash, so a known exception
# can let one word through in one file and still catch the rest.
DENIED_HASHES=${FRAMER_DENIED_HASHES:-"1961984351 1396567498 2757105984 3943317175 3590285168"}

fnv_awk='
  BEGIN { for (i = 97; i <= 122; i++) code[sprintf("%c", i)] = i }
  function fnv(w,   h, i, c, lo, x, b) {
    h = 2166136261
    for (i = 1; i <= length(w); i++) {
      c = code[substr(w, i, 1)]; lo = h % 256; x = 0
      for (b = 1; b < 256; b *= 2) if ((int(lo / b) % 2) != (int(c / b) % 2)) x += b
      h = h - lo + x
      h = (h * 403 + (h % 256) * 16777216) % 4294967296
    }
    return sprintf("%.0f", h)
  }'

check_denied_names() {
  local files
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    files=$(git ls-files --cached --others --exclude-standard | grep -v '^\.beads/')
  else
    files=$(find . -type f -not -path './.git/*' -not -path './.beads/*' | sed 's|^\./||')
  fi
  # shellcheck disable=SC2086
  grep -Il . $files /dev/null 2>/dev/null | while read -r f; do
    LC_ALL=C awk -v f="$f" -v denied="$DENIED_HASHES" "$fnv_awk"'
      BEGIN { n = split(denied, d, " "); for (i = 1; i <= n; i++) bad[d[i]] = 1 }
      { l = tolower($0)
        while (match(l, /[a-z]+/)) {
          w = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
          if (length(w) < 4) continue
          h = fnv(w)
          if (h in bad) print f ":" NR ": names a company or person on the denied list (hash " h ")"
        } }' "$f"
  done
}

hash_words() { LC_ALL=C awk "$fnv_awk"'{ print fnv(tolower($0)) }'; }

case $CHECK in
  hash-words) hash_words; exit 0 ;;
esac
fn="check_${CHECK//-/_}"
declare -F "$fn" >/dev/null || { echo "no check named $CHECK" >&2; exit 2; }
out=$("$fn")
rc=$?
[[ $rc -eq 2 ]] && exit 2
[[ -z $out ]] && exit 0
echo "$out"
exit 1

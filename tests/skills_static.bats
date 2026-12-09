#!/usr/bin/env bats
# Static checks on the rig's skills, agents and run templates, held against
# docs/design/skills.md. The checks live in skills_static.sh. Each one runs on
# the real files, then on a copy with a planted defect that it must name by
# file and line. A real file that fails waits on its owner in a skipped test
# at the end, and the real-file test leaves out only that failure.

bats_require_minimum_version 1.5.0

# Real-file failures already reported to their owners. Each matches the
# check's message, not a line number, so an edit elsewhere can't hide it.
KNOWN_PATHS='^skills/framer-work/SKILL\.md:[0-9]+: \.framer/templates/harness/'
KNOWN_DENIED='^profiles/samples/java/sut/(target|build)/'
# The public repo's README links its own Pages site and repo. Their URLs hold
# the owner's GitHub handle, a listed word. The user allowed that one word in
# README.md alone (2026-12-09). The pattern names the word's hash, so another
# listed word in README.md, or the handle in any other file, still fails.
KNOWN_HANDLE='^README\.md:[0-9]+: names a company or person on the denied list \(hash 3590285168\)$'

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  LINT="$BATS_TEST_DIRNAME/skills_static.sh"
  C="$BATS_TEST_TMPDIR/rig"
  mkdir -p "$C/docs/design"
  cp -R "$REPO/skills" "$REPO/agents" "$REPO/templates" "$C/"
  cp "$REPO/docs/design/skills.md" "$C/docs/design/"
  git -C "$C" init -q
}

need_yq() { command -v yq >/dev/null || skip "yq not installed, and devbox.json doesn't list it"; }
need_zsh() { command -v zsh >/dev/null || skip "zsh not installed"; }

# Run a check on the real files. Output lines matching $2 are known failures
# with a skipped test of their own.
real() {
  run "$LINT" "$1" "$REPO"
  if [ "$status" -eq 2 ]; then echo "$output"; return 1; fi
  local left
  left=$(grep -vE "${2:-^\$}" <<<"$output" || true)
  if [ -n "$left" ]; then echo "$left"; return 1; fi
}

# Run a check on the copy. It must fail and print $2.
planted() {
  run "$LINT" "$1" "$C"
  if [ "$status" -ne 1 ]; then echo "status $status: $output"; return 1; fi
  has "$2"
}

has() { [[ $output == *"$1"* ]] || { echo "no \"$1\" in: $output"; return 1; }; }
lacks() { [[ $output != *"$1"* ]] || { echo "\"$1\" in: $output"; return 1; }; }

# Append lines to a file in the copy and print the number of the first one.
plant() {
  local f="$C/$1"
  if [ -s "$f" ] && [ -n "$(tail -c1 "$f")" ]; then echo >> "$f"; fi
  echo $(( $(wc -l < "$f") + 1 ))
  printf '%s\n' "$2" >> "$f"
}

line_in() { grep -n -m1 -E "$2" "$C/$1" | cut -d: -f1; }

# --- Frontmatter -----------------------------------------------------------

@test "frontmatter: every skill and agent parses, with a name and a description" {
  need_yq
  real frontmatter
}

@test "frontmatter: catches a name that isn't the skill's directory" {
  need_yq
  sed -i 's/^name: framer-gate$/name: framer-gates/' "$C/skills/framer-gate/SKILL.md"
  planted frontmatter "skills/framer-gate/SKILL.md:2: name is framer-gates, the path says framer-gate"
}

@test "frontmatter: catches a description that breaks YAML" {
  need_yq
  sed -i '1,6{/^description:/s/$/ Note: this colon breaks YAML./}' "$C/skills/framer-plan/SKILL.md"
  planted frontmatter "skills/framer-plan/SKILL.md:1: frontmatter isn't a YAML mapping"
}

@test "frontmatter: catches an agent with no opening --- line" {
  need_yq
  sed -i '1d' "$C/agents/framer-docs.md"
  planted frontmatter "agents/framer-docs.md:1: no frontmatter between --- lines"
}

# --- Inventory -------------------------------------------------------------

@test "inventory: skills and agents match the contract's section 1" {
  real inventory
}

@test "inventory: catches a renamed agent" {
  mv "$C/agents/framer-recon-map.md" "$C/agents/framer-recon-mapper.md"
  planted inventory "agents/framer-recon-mapper.md:1: agent framer-recon-mapper isn't in docs/design/skills.md section 1"
  has "agent framer-recon-map has no agents/framer-recon-map.md"
}

@test "inventory: catches a missing skill" {
  rm -r "$C/skills/framer-gate"
  planted inventory "skill framer-gate has no skills/framer-gate/SKILL.md"
}

# --- Agents ----------------------------------------------------------------

@test "agents: background, preloaded skills and the Skill tool" {
  need_yq
  real agents
}

@test "agents: catches an agent that runs in the foreground" {
  need_yq
  sed -i 's/^background: true$/background: false/' "$C/agents/framer-recon-tests.md"
  planted agents "agents/framer-recon-tests.md:$(line_in agents/framer-recon-tests.md '^background:'): background isn't true"
}

@test "agents: catches framer-worker preloading a skill that doesn't exist" {
  need_yq
  sed -i 's/^skills: \[framer-work\]$/skills: [framer-wrok]/' "$C/agents/framer-worker.md"
  planted agents "agents/framer-worker.md:4: skills names framer-wrok, which has no skills/framer-wrok/SKILL.md"
  has "agents/framer-worker.md:4: skills doesn't preload framer-work"
}

@test "agents: catches a tools list without Skill in an agent that uses the Skill tool" {
  need_yq
  sed -i 's/^background: true$/tools: Bash, Read\nbackground: true/' "$C/agents/framer-recon-tools.md"
  planted agents "agents/framer-recon-tools.md:$(line_in agents/framer-recon-tools.md '^tools:'): body uses the Skill tool, but tools doesn't list Skill"
}

# --- Invocation ------------------------------------------------------------

@test "invocation: only the entry skills disable model invocation" {
  need_yq
  real invocation
}

@test "invocation: catches a skill that framer-run can't call" {
  need_yq
  sed -i 's/^name: framer-plan$/&\ndisable-model-invocation: true/' "$C/skills/framer-plan/SKILL.md"
  planted invocation "skills/framer-plan/SKILL.md:3: only entry skills set disable-model-invocation"
}

@test "invocation: catches an entry skill the model could fire" {
  need_yq
  sed -i '/^disable-model-invocation: true$/d' "$C/skills/framer-start-late/SKILL.md"
  planted invocation "skills/framer-start-late/SKILL.md:1: entry skill doesn't set disable-model-invocation: true"
}

@test "invocation: catches a description without \"Use only when\"" {
  need_yq
  sed -i '1,6s/ Use only when/ Run when/' "$C/skills/framer-gate/SKILL.md"
  planted invocation "skills/framer-gate/SKILL.md:3: description doesn't say \"Use only when\""
}

# --- References ------------------------------------------------------------

@test "refs: every framer-* name and .claude path exists" {
  real refs
}

@test "refs: catches an unknown name and a missing helper, and passes bead IDs" {
  n=$(plant skills/framer-run/SKILL.md 'Invoke framer-recon-lanes, then run `.claude/skills/framer-run/framer2.sh`.')
  plant skills/framer-run/SKILL.md 'framer-cap-auth framer-api-orders framer-e2e framer-cap-<name> framer-$ID framer-recon-<lane> .claude/skills/framer-plan/check-plan.sh' >/dev/null
  planted refs "skills/framer-run/SKILL.md:$n: framer-recon-lanes is no skill, agent or bead ID pattern"
  has "skills/framer-run/SKILL.md:$n: .claude/skills/framer-run/framer2.sh isn't shipped"
  lacks "SKILL.md:$((n + 1)):"
}

@test "refs: catches a name right after another name" {
  n=$(plant agents/framer-docs.md 'framer-run framer-gaet')
  planted refs "agents/framer-docs.md:$n: framer-gaet is no skill"
}

# --- .framer paths ---------------------------------------------------------

@test "paths: every .framer path is in the contract's layout" {
  real paths "$KNOWN_PATHS"
}

@test "paths: section 2's tree lists the explore view's tree.json and chunks (testFramer-own.133, .154)" {
  grep -qE '^    viewer/explore/tree\.json +[a-z]' "$REPO/docs/design/skills.md"
  grep -qE '^    viewer/explore/groups/ +[a-z]' "$REPO/docs/design/skills.md"
}

@test "paths: catches a misspelled file and an unknown lane, and passes patterns" {
  n=$(plant skills/framer-plan/SKILL.md 'Read `.framer/pick.md` and `.framer/recon/standups.md`.')
  plant skills/framer-plan/SKILL.md 'Fine: .framer/recon/<lane>.md, .framer/recon/*.md, .framer/logs/x.log, .framer/beads/framer-e2e.json, .framer/wt/$ID, .framer/profiles/<tool>.md, .framer/.gitignore.' >/dev/null
  planted paths "skills/framer-plan/SKILL.md:$n: .framer/pick.md isn't in the layout"
  has "skills/framer-plan/SKILL.md:$n: .framer/recon/standups.md isn't in the layout"
  lacks "SKILL.md:$((n + 1)):"
}

# --- Lanes -----------------------------------------------------------------

@test "lanes: each lane's writer names its own lane file" {
  real lanes
}

@test "lanes: catches an agent that writes another file name" {
  sed -i 's|recon/map\.md|recon/maps.md|g' "$C/agents/framer-recon-map.md"
  planted lanes "agents/framer-recon-map.md:1: never names its lane file recon/map.md"
}

# --- Templates -------------------------------------------------------------

@test "templates: every listed template exists, and each carries a header" {
  real templates
}

@test "templates: catches a missing template, an unlisted one and a lost header" {
  rm "$C/templates/framer/stakes.md"
  echo '# Notes' > "$C/templates/framer/notes.md"
  sed -i '1d' "$C/templates/framer/picks.md"
  planted templates "templates/framer/stakes.md is listed but missing"
  has "templates/framer/notes.md:1: not listed in docs/design/skills.md section 1"
  has "templates/framer/picks.md:1: doesn't open with a # header"
}

@test "report template: not final, the contract's labels at column 15, and it fits" {
  real report-template
}

@test "report template: catches a final status line" {
  sed -i '1s|.*|STATUS: final 9/9 lanes 14:12|' "$C/templates/framer/report.md"
  planted report-template "templates/framer/report.md:1: starts as STATUS: final"
}

@test "report template: catches a renamed label, a shifted value and an extra line" {
  sed -i 's/^HOLES:        /GAPS:         /; s/^STAKES:       /STAKES:  /' "$C/templates/framer/report.md"
  echo 'DECIDE:       cut  a | b   (rec a)' >> "$C/templates/framer/report.md"
  planted report-template "templates/framer/report.md:8: label GAPS, the contract has HOLES"
  has "templates/framer/report.md:7: value doesn't start at column 15"
  has "templates/framer/report.md:10: a line past the contract's 8 fields"
}

@test "report template: framer-recon's fit check catches a long line" {
  sed -i "3s/\$/ $(printf 'x%.0s' {1..90})/" "$C/templates/framer/report.md"
  planted report-template "templates/framer/report.md:1: fit check: line 3: "
}

@test "picks template: holds no determination" {
  real picks-template
}

@test "picks template: catches a preset pick" {
  n=$(plant templates/framer/picks.md $'## cut\nQ: Which layers?\nPick: e2e [frank]')
  planted picks-template "templates/framer/picks.md:$n: a determination in the template"
  has "templates/framer/picks.md:$((n + 2)): a determination in the template"
}

@test "expectations template: holds no entry and no conflict" {
  real expectations-template
}

@test "expectations template: catches an entry with a conflict" {
  n=$(plant templates/framer/expectations.md $'### doc-1 (rank 2) [claude]\nClaim: x\nConflict: y')
  planted expectations-template "templates/framer/expectations.md:$n: an entry or conflict"
  has "templates/framer/expectations.md:$((n + 2)): an entry or conflict"
}

@test "stakes template: no line counts as Frank's" {
  real stakes-template
}

@test "stakes template: catches a line that would count as Frank's" {
  n=$(plant templates/framer/stakes.md 'auth matters most')
  planted stakes-template "templates/framer/stakes.md:$n: counts as a stakes line from Frank"
}

@test "run.env template: every default is a whole number in bash and zsh, and no run-time key is set" {
  real run-env
}

@test "run.env template: catches a preset BUILD_START, a word for a number and a missing key" {
  sed -i '/^CHECK_E2E=/d' "$C/templates/framer/run.env"
  n=$(plant templates/framer/run.env $'BUILD_START=1764160020\nCHECK_STOP=soon')
  planted run-env "templates/framer/run.env:$n: sets BUILD_START, which only the run appends"
  has "templates/framer/run.env:1: bash doesn't get a whole number for CHECK_STOP"
  has "templates/framer/run.env:1: bash doesn't get a whole number for CHECK_E2E"
}

# --- Shell blocks ----------------------------------------------------------

@test "shell blocks: every one parses under bash -n" {
  real bash-syntax
}

@test "shell blocks: every one parses under zsh -n" {
  need_zsh
  real zsh-syntax
}

@test "shell blocks: bash -n catches a labeled block and an unlabeled command block, past placeholders" {
  n=$(plant skills/framer-gate/SKILL.md $'```bash\nbd dep add <id> <cap>\necho )\n```\n\n```\ngit -C "$ROOT" status\nfi\n```\n\n```\nSTATUS: running | done | failed <reason>\n```')
  planted bash-syntax "skills/framer-gate/SKILL.md:$((n + 2)): bash -n:"
  has "skills/framer-gate/SKILL.md:$((n + 7)): bash -n:"
  lacks "SKILL.md:$((n + 1)):"
  lacks "SKILL.md:$((n + 11)):"
}

@test "shell blocks: zsh -n catches bash-only syntax that bash -n passes" {
  need_zsh
  n=$(plant skills/framer-run/SKILL.md $'```bash\necho "${MODE,,}"\n```')
  planted zsh-syntax "skills/framer-run/SKILL.md:$((n + 1)): zsh -n:"
  run "$LINT" bash-syntax "$C"
  lacks "SKILL.md:$((n + 1)):"
}

@test "shell blocks: names are unique in their file" {
  real shell-names
}

@test "shell blocks: catches a reused block name" {
  n=$(plant skills/framer-run/SKILL.md $'```bash cap\necho again\n```')
  planted shell-names "skills/framer-run/SKILL.md:$n: block name cap is also used at line"
}

# --- Prose -----------------------------------------------------------------

@test "prose: no em dash and no semicolon outside code" {
  real prose
}

@test "prose: catches an em dash and a semicolon, and skips code" {
  dash=$(printf '\342\200\224')
  n=$(plant skills/framer-dictate/SKILL.md "Frank reads it $dash then the gate runs; it merges.
Run \`a; b\` first.

\`\`\`bash
echo a; echo b
\`\`\`

    indented; code")
  planted prose "skills/framer-dictate/SKILL.md:$n: em dash in prose"
  has "skills/framer-dictate/SKILL.md:$n: semicolon in prose"
  for i in 1 4 7; do lacks "SKILL.md:$((n + i)):"; done
}

@test "prose: catches a semicolon in a shell comment, and skips the code" {
  n=$(plant skills/framer-run/framer.sh $'# wait here; then go\necho a; echo b')
  planted prose "skills/framer-run/framer.sh:$n: semicolon in prose"
  lacks "framer.sh:$((n + 1)):"
}

# --- Names -----------------------------------------------------------------

@test "names: no rig file names a company or person on the list" {
  real denied-names "$KNOWN_DENIED|$KNOWN_HANDLE"
}

@test "names: the hash is 32-bit FNV-1a" {
  run "$LINT" hash-words <<<$'a\nfoobar'
  [ "$output" = $'3826002220\n3214735720' ]
}

@test "names: catches a listed word in any case, anywhere in the repo" {
  FRAMER_DENIED_HASHES=$("$LINT" hash-words <<<quuxcorp)
  export FRAMER_DENIED_HASHES
  mkdir -p "$C/docs/notes"
  echo 'Built for QuuxCorp staff.' > "$C/docs/notes/x.md"
  n=$(plant templates/framer/stakes.md '# quuxcorp')
  planted denied-names "docs/notes/x.md:1: names a company or person on the denied list"
  has "templates/framer/stakes.md:$n: names a company or person"
}

@test "names: every listed word is reported with its hash, two on one line too" {
  q=$("$LINT" hash-words <<<quuxcorp)
  z=$("$LINT" hash-words <<<zorbinc)
  FRAMER_DENIED_HASHES="$q $z"
  export FRAMER_DENIED_HASHES
  mkdir -p "$C/docs/notes"
  printf 'For quuxcorp.\nFor QuuxCorp and Zorbinc.\n' > "$C/docs/notes/x.md"
  planted denied-names "docs/notes/x.md:1: names a company or person on the denied list (hash $q)"
  has "docs/notes/x.md:2: names a company or person on the denied list (hash $q)"
  has "docs/notes/x.md:2: names a company or person on the denied list (hash $z)"
}

@test "names: the README exception passes the handle in README.md alone" {
  grep -qE "$KNOWN_HANDLE" <<<'README.md:7: names a company or person on the denied list (hash 3590285168)'
  ! grep -qE "$KNOWN_HANDLE" <<<'docs/manual.md:7: names a company or person on the denied list (hash 3590285168)'
  ! grep -qE "$KNOWN_HANDLE" <<<'docs/README.md:7: names a company or person on the denied list (hash 3590285168)'
  ! grep -qE "$KNOWN_HANDLE" <<<'README.md:7: names a company or person on the denied list (hash 1961984351)'
}

# --- Regressions: these failed once, keep them fixed ---

@test "regression: framer-work reads .framer/templates/harness/, which the contract lists and setup ships" {
  run "$LINT" paths "$REPO"
  ! grep -qE "$KNOWN_PATHS" <<<"$output"
}

@test "regression: no tracked file names the user in absolute paths" {
  run "$LINT" denied-names "$REPO"
  ! grep -qE "$KNOWN_DENIED" <<<"$output"
}

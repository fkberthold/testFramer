#!/usr/bin/env bash
# Make, list and find a run's verb scripts (VERBS.md, testFramer-2fw.1).
# The recon script planner writes .framer/scripts/ with these commands, and
# rig callers find a verb with `path`, so nobody composes the files by hand.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "$here/lib.sh"

usage() {
  cat >&2 <<'EOF'
usage: verbs.sh <command>
  list                     the twelve verbs, one a line
  bodies                   the rig's shipped bodies: verb TAB tool, one a line
  about VERB TOOL          a shipped body's header: its env settings, report form and proof
  call VERB                VERB's call line, as VERBS.md gives it
  new VERB DIR             copy VERB's template to DIR/VERB, for a body written here
  ship VERB TOOL DIR       write DIR/VERB to run the shipped body framer-verbs/VERB/TOOL.sh
  missing VERB DIR WHY     write DIR/VERB so every call says not measured: WHY, and its manifest
  manifest VERB DIR KEY=VALUE...  write DIR/VERB.manifest, verb and status first
  index DIR                write DIR/INDEX.md from the manifests
  check DIR                name each script, manifest or index line that disagrees; exit 1 if any
  cmd ROOT KIND            the command a rig caller runs for KIND: cover-run, kill-apply or
                           kill-restore. Exit 0 with the verb's call when it's present, or the
                           old file's text (.framer/cover-run and the rest) when recon wrote no
                           verb for it; 1 none
                           of either; 2 recon wrote the verb missing, the why on stderr
  path ROOT VERB           print ROOT/.framer/scripts/VERB. Exit 0 present; 1 the run has
                           no INDEX.md or recon wrote nothing for VERB yet, so callers do what
                           they did before; 2 recon wrote it missing, the why on stderr
  kill-mode ROOT           how a kill check or kill trace runs a mutant: apply (cmd kill-apply
                           gives a command), mutate (apply-mutant written missing, mutate
                           present), or none
EOF
  exit 64
}

# Each shipped body sits at <verb>/<tool>.sh beside this script.
cmd_bodies() {
  local f v
  for v in "${VERBS_ALL[@]}"; do
    for f in "$here/$v"/*.sh; do
      [[ ! -f $f ]] || printf '%s\t%s\n' "$v" "$(basename "$f" .sh)"
    done
  done
}

# The header lines a body starts with: what it is, its report form, every
# setting it reads from <verb>.env with its default, and its proof.
cmd_about() {
  [[ $# -eq 2 ]] || usage
  need_verb "$1"
  local f=$here/$1/$2.sh
  [[ -f $f ]] || { echo "verbs.sh: the rig ships no $1 body for $2" >&2; exit 1; }
  grep -E '^# (framer verb body|report|env|proof):' "$f" || true
}

need_verb() { verb_known "$1" || { echo "verbs.sh: $1 isn't a verb (verbs.sh list)" >&2; exit 64; }; }

cmd_new() {
  [[ $# -eq 2 ]] || usage
  need_verb "$1"
  mkdir -p "$2"
  cp "$here/templates/$1" "$2/$1"
  chmod +x "$2/$1"
  echo "$2/$1"
}

cmd_ship() {
  [[ $# -eq 3 ]] || usage
  local verb=$1 tool=$2 dir=$3
  need_verb "$verb"
  [[ -f $here/$verb/$tool.sh ]] || { echo "verbs.sh: the rig ships no $verb body for $tool" >&2; exit 1; }
  mkdir -p "$dir"
  cat > "$dir/$verb" <<EOF
#!/usr/bin/env bash
# framer verb: $verb
# call: $verb $(verb_call "$verb")
# body: shipped $verb/$tool.sh
# The contract is skills/framer-verbs/VERBS.md. This repo's settings for
# the body are in $verb.env beside this script.
here=\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd)
export VERB_SCRIPT="\$here/$verb"
body="\${FRAMER_VERBS:-\$here/../../.claude/skills/framer-verbs}/$verb/$tool.sh"
[[ -f \$body ]] || { echo "not measured: the shipped body $verb/$tool.sh is missing"; exit 2; }
exec bash "\$body" "\$@"
EOF
  chmod +x "$dir/$verb"
  echo "$dir/$verb"
}

cmd_missing() {
  [[ $# -eq 3 && -n $3 ]] || usage
  local verb=$1 dir=$2 why=$3
  need_verb "$verb"
  mkdir -p "$dir"
  # The template, with a body that only says why.
  WHY=$why awk -v verb="$verb" '
    /# FRAMER-VERB-BODY/ { print "  # missing: recon found no way to run this verb here."; next }
    $0 ~ "verb_not_measured \"no body for " verb { w = ENVIRON["WHY"]; gsub(/["\\$`]/, "\\\\&", w); print "  verb_not_measured \"" w "\""; next }
    { sub(/^# body: written for this repo from .*/, "# body: missing") ; print }
  ' "$here/templates/$verb" > "$dir/$verb"
  chmod +x "$dir/$verb"
  cmd_manifest "$verb" "$dir" status=missing "why=$why"
}

cmd_manifest() {
  [[ $# -ge 2 ]] || usage
  local verb=$1 dir=$2 kv status='' rest=()
  shift 2
  need_verb "$verb"
  for kv in "$@"; do
    [[ $kv == *=* ]] || { echo "verbs.sh: $kv isn't KEY=VALUE" >&2; exit 64; }
    if [[ ${kv%%=*} == status ]]; then status=${kv#*=}; else rest+=("$kv"); fi
  done
  [[ $status == present || $status == missing ]] || { echo "verbs.sh: status is present or missing" >&2; exit 64; }
  mkdir -p "$dir"
  {
    echo "verb: $verb"
    echo "status: $status"
    for kv in ${rest[@]+"${rest[@]}"}; do
      # One line a key: a newline in a value would start a false key.
      printf '%s: %s\n' "${kv%%=*}" "$(tr '\n' ' ' <<<"${kv#*=}" | sed 's/ *$//')"
    done
  } > "$dir/$verb.manifest"
}

field() { sed -n "s/^$2: //p" "$1" | head -1; }

# Two recon agents write verbs, so the index goes to a temp file and moves
# into place: a reader never sees half of it.
cmd_index() {
  [[ $# -eq 1 ]] || usage
  local dir=$1 verb m status tool why
  mkdir -p "$dir"
  {
    echo "# This run's verbs"
    echo
    echo "Use the verb for its action (.claude/skills/framer-verbs/VERBS.md). A"
    echo "missing verb reads not measured with its reason. If an action has no"
    echo "verb, raise a block: never write a script for it."
    echo
    echo "| Verb | Status | Call | Tool | Why |"
    echo "|---|---|---|---|---|"
    for verb in "${VERBS_ALL[@]}"; do
      m=$dir/$verb.manifest
      if [[ -f $m ]]; then
        status=$(field "$m" status) tool=$(field "$m" tool) why=$(field "$m" why)
      else
        status=missing tool='' why="recon wrote no script for it"
      fi
      # shellcheck disable=SC2016 # the backticks are markdown
      printf '| %s | %s | `.framer/scripts/%s %s` | %s | %s |\n' "$verb" "$status" "$verb" \
        "$(verb_call "$verb" | sed 's/|/\\|/g')" "${tool:--}" "${why:--}"
    done
  } > "$dir/INDEX.md.$$"
  mv "$dir/INDEX.md.$$" "$dir/INDEX.md"
  echo "$dir/INDEX.md"
}

cmd_check() {
  [[ $# -eq 1 ]] || usage
  local dir=$1 verb m s bad=0
  [[ -f $dir/INDEX.md ]] || { echo "$dir: no INDEX.md"; bad=1; }
  for verb in "${VERBS_ALL[@]}"; do
    s=$dir/$verb m=$dir/$verb.manifest
    if [[ ! -f $m ]]; then echo "$verb: no manifest"; bad=1; continue; fi
    if [[ ! -x $s ]]; then echo "$verb: no executable $s"; bad=1; continue; fi
    grep -q "^# framer verb: $verb\$" "$s" || { echo "$verb: the script doesn't name its verb on line 2"; bad=1; }
    case $(field "$m" status) in
      present) grep -q '^# body: missing' "$s" && { echo "$verb: the manifest says present, the script says missing"; bad=1; } ;;
      missing) [[ -n $(field "$m" why) ]] || { echo "$verb: missing with no why"; bad=1; } ;;
      *) echo "$verb: the manifest's status is neither present nor missing"; bad=1 ;;
    esac
    if [[ -f $dir/INDEX.md ]] && ! grep -q "^| $verb | $(field "$m" status) |" "$dir/INDEX.md"; then
      echo "$verb: INDEX.md disagrees with the manifest"; bad=1
    fi
  done
  return "$bad"
}

# 0 present, 1 not written (no INDEX.md, or no manifest for the verb, as
# when the lane that owns it didn't run: the caller keeps what it did before
# the verbs), 2 written missing.
verb_state() {
  local dir=$1/.framer/scripts verb=$2
  [[ -f $dir/INDEX.md && -f $dir/$verb.manifest ]] || return 1
  [[ $(field "$dir/$verb.manifest" status) == present && -x $dir/$verb ]] || return 2
}

cmd_path() {
  [[ $# -eq 2 ]] || usage
  local dir=$1/.framer/scripts verb=$2 rc=0
  need_verb "$verb"
  verb_state "$1" "$verb" || rc=$?
  ((rc != 1)) || exit 1
  echo "$dir/$verb"
  ((rc == 0)) || { echo "not measured: $(field "$dir/$verb.manifest" why)" >&2; exit 2; }
}

# The run-written files the verbs replace (testFramer-2fw.6). trace.sh,
# mutinc.sh, dup-check.sh and framer.sh's kill check read their command
# here, so each takes the verb the same way. A cover-test body says its
# report's form on a `# report: lcov|json` line, and the call carries it as
# a comment, since trace.sh covers picks the report's extension from the
# command's text.
# shellcheck disable=SC2016 # each call is expanded by the caller's shell
cmd_cmd() {
  [[ $# -eq 2 ]] || usage
  local root=$1 kind=$2 verb rc=0 s body report old
  case $kind in
    cover-run) verb=cover-test ;;
    kill-apply|kill-restore) verb=apply-mutant ;;
    *) usage ;;
  esac
  verb_state "$root" "$verb" || rc=$?
  case $rc in
    0)
      s=$root/.framer/scripts/$verb
      case $kind in
        cover-run)
          body=$(sed -n 's/^# body: shipped //p' "$s" | head -1)
          [[ -z $body ]] || s=$root/.claude/skills/framer-verbs/$body
          report=$(sed -n 's/^# report: \(lcov\|json\)$/\1/p' "$s" 2>/dev/null | head -1)
          printf '"$ROOT/.framer/scripts/cover-test" "$TEST_FILE" "$TEST_NAME" "$OUT"%s\n' "${report:+ # report: $report}" ;;
        kill-apply) echo '"$ROOT/.framer/scripts/apply-mutant" "$MUTANT" "$MUTANT_FILE" "$TREE"' ;;
        # The kill trace restores its own tree, as it does after mutapply.py.
        kill-restore) echo true ;;
      esac ;;
    2) echo "not measured: $(field "$root/.framer/scripts/$verb.manifest" why)" >&2; return 2 ;;
    *)
      old=$root/.framer/
      old+=$kind
      [[ -s $old ]] || { [[ $kind == kill-restore && -s ${old%/*}/kill-apply ]] && echo true && return 0; return 1; }
      cat "$old" ;;
  esac
}

# How a kill check or kill trace runs one mutant (testFramer-2fw.14). PIT
# mutates bytecode, so recon writes apply-mutant missing, and java-smoke-1
# read every kill check not measured. mutate --test-ids then runs each
# mutant against chosen tests in a copy. none leaves the caller its own
# fallbacks, the mutmut copy and StrykerJS's reports.
cmd_kill_mode() {
  [[ $# -eq 1 ]] || usage
  local rc=0
  if cmd_cmd "$1" kill-apply > /dev/null 2>&1; then echo apply; return 0; fi
  verb_state "$1" apply-mutant || rc=$?
  if ((rc == 2)) && verb_state "$1" mutate; then echo mutate; return 0; fi
  echo none
}

[[ $# -ge 1 ]] || usage
cmd=$1
shift
case $cmd in
  list) printf '%s\n' "${VERBS_ALL[@]}" ;;
  bodies) cmd_bodies ;;
  about) cmd_about "$@" ;;
  call) [[ $# -eq 1 ]] || usage; need_verb "$1"; verb_call "$1" ;;
  new) cmd_new "$@" ;;
  ship) cmd_ship "$@" ;;
  missing) cmd_missing "$@" ;;
  manifest) cmd_manifest "$@" ;;
  index) cmd_index "$@" ;;
  check) cmd_check "$@" ;;
  path) cmd_path "$@" ;;
  cmd) cmd_cmd "$@" ;;
  kill-mode) cmd_kill_mode "$@" ;;
  *) usage ;;
esac

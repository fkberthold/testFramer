#!/usr/bin/env bash
# Check a framer bead graph before bd create --graph sees it.
# usage: check-plan.sh <graph.json> <expectations.md>
# Prints one line per problem and exits 1, or prints the counts and exits 0.
# The rules come from section 6 of docs/design/skills.md in testFramer.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: check-plan.sh <graph.json> <expectations.md>" >&2
  exit 2
fi
plan=$1 exp=$2

# The default line budget per bead. The environment wins, then run.env beside
# the plan or one level up (plan.json sits in .framer/, one-node files in
# .framer/beads/). With neither, the ok line leaves the total out.
if [[ -z ${LINE_BUDGET:-} ]]; then
  for f in "$(dirname "$plan")/run.env" "$(dirname "$plan")/../run.env"; do
    [[ -f $f ]] || continue
    LINE_BUDGET=$(sed -n 's/^LINE_BUDGET=\([0-9][0-9]*\)$/\1/p' "$f" | tail -1)
    [[ -n $LINE_BUDGET ]] && break
  done
fi

# Expectation IDs, the ones still Open, and the ones a later entry replaces.
# An entry's "Source: docstring <path>:<line>" may be cited on Oracle too
# (testFramer-own.124).
ids=$(awk '/^### /{print $2} /^Source:[[:space:]]*docstring [^ ,]+:[0-9]/{print $2, $3}' "$exp")
open=$(awk '/^### /{id=$2} /^Open:/{print id}' "$exp")
superseded=$(sed -n 's/^Supersedes:[[:space:]]*//p' "$exp" | tr ',' '\n' | tr -d ' ')

# Intent picks (testFramer-own.112), from picks.md beside the plan or one
# level up. One "<key> <word>" line each, the Pick or, for an open pick in
# a draft, the Rec.
intent='' asks=''
for d in "$(dirname "$plan")" "$(dirname "$plan")/.."; do
  [[ -z $intent && -f $d/picks.md ]] || continue
  intent=$(awk '/^## / { if (k ~ /^intent-/) print k, (p != "" ? p : r); k = $2; p = r = "" }
    /^Pick:/ { p = $2 } /^Rec:/ { r = $2 }
    END { if (k ~ /^intent-/) print k, (p != "" ? p : r) }' "$d/picks.md")
  intent=${intent:-none}
  # Plan questions (testFramer-own.171): the intent picks framer-plan asks
  # when a cut item has no oracle. One "<key><tab><level>" line each.
  asks=$(awk '/^## / { if (q) print k "\t" l; k = $2; l = ""; q = 0 }
    /^Asked-by:[[:space:]]*framer-plan/ { q = 1 }
    /^Level:/ { q = 1; l = $0; sub(/^Level:[[:space:]]*/, "", l) }
    END { if (q) print k "\t" l }' "$d/picks.md")
done

# A bead's prose is everything above its first field line. Under 80
# characters it can't say what the bead proves and why, which is what an
# interviewer reading the graph needs.
# PLAN_MAX_BEADS caps a graph's nodes (20), the environment first, then
# run.env. It only stops a runaway, never a target (testFramer-6ew.5).
if [[ -z ${PLAN_MAX_BEADS:-} ]]; then
  for f in "$(dirname "$plan")/run.env" "$(dirname "$plan")/../run.env"; do
    [[ -f $f ]] || continue
    PLAN_MAX_BEADS=$(sed -n 's/^PLAN_MAX_BEADS=\([0-9][0-9]*\)$/\1/p' "$f" | tail -1)
    [[ -n $PLAN_MAX_BEADS ]] && break
  done
fi

problems=$(jq -r --argjson max "${PLAN_MAX_BEADS:-20}" --arg ids "$ids" --arg open "$open" --arg sup "$superseded" --arg intent "$intent" --arg asks "$asks" '
  def lines: (.description // "") | split("\n");
  def field($n): [lines[] | select(startswith($n + ":")) | sub("^[A-Za-z]+:\\s*"; "")] | first // "";
  def items($s): $s | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0));
  def every($n): [lines[] | select(startswith($n + ":"))] | join(" ");
  def prose: lines | (map(test("^(Driver|Oracle|Kind|Provides|Calls|Files|Verify|Proof|Budget|Target|Reserve):")) | index(true)) as $i
    | .[0:($i // length)] | join(" ") | gsub("\\s+"; " ") | gsub("^ | $"; "");
  def epic: .type == "epic" or .id == "framer-run";
  def cap: (.id // "") | startswith("framer-cap-");
  def deferred: .status == "deferred";
  def reserve: (.labels // []) | index("reserve") != null;
  def layer: .id | capture("^framer-(?<l>e2e|api|component|unit)").l;

  ($ids | split("\n")) as $known
  | ($open | split("\n")) as $opened
  | ($sup | split("\n")) as $replaced
  | ([$intent | split("\n")[] | select(test("^intent-")) | split(" ") | {(.[0]): (.[1] // "")}] | add // {}) as $picks
  | ([.nodes[] | {(.key): .id}] | add) as $byKey
  | [.edges[] | {from: $byKey[.from_key], to: (.to_id // $byKey[.to_key]), type}] as $edges
  | .nodes as $nodes
  | [ (if ($nodes | length) > $max then "\($nodes | length) nodes, limit \($max)" else empty end),

      ($nodes | group_by(.id)[] | select(length > 1) | "\(.[0].id): id used twice"),
      ($nodes | group_by(.key)[] | select(length > 1) | "\(.[0].key): key used twice"),

      ($nodes[] | select(.id | test("^framer-(run|e2e|cap-[a-z0-9][a-z0-9-]{3,}|(e2e|api|component|unit)-[a-z0-9][a-z0-9-]{3,})$") | not)
        | "\(.id): id must be framer-run, framer-cap-<name>, framer-e2e or framer-<layer>-<slug>, with a slug of 4 or more"),

      ($nodes[] | select(prose | length < 80) | "\(.id): description too short for an interviewer"),

      ($nodes[] | select(epic | not) | . as $n
        | select([$edges[] | select(.from == $n.id and .type == "parent-child" and .to == "framer-run")] | length == 0)
        | "\(.id): not a child of framer-run"),

      ($nodes[] | select((epic | not) and (deferred | not) and .id != "framer-cap-entry") | . as $n
        | select([$edges[] | select(.from == $n.id and .type == "blocks" and .to == "framer-cap-entry")] | length == 0)
        | "\(.id): doesn'"'"'t depend on framer-cap-entry"),

      ($nodes[] | select(cap) | select((.labels // []) | index("capability") | not)
        | "\(.id): labels must include capability"),

      ($nodes[] | select((epic or cap or reserve) | not) | select(layer != null) | layer as $l
        | select(((.labels // []) | index("test")) == null or ((.labels // []) | index("layer:" + $l)) == null)
        | "\(.id): labels must include test and layer:\($l)"),

      # Reserve beads (testFramer-own.84): complete tests the cut left out,
      # open and ready, pulled by framer.sh dispatch in rank order when a
      # worker is free and time allows. Without the test label, dispatch,
      # the stage test and the counts never see one until the pull.
      ($nodes[] | select(reserve) | layer as $l
        | select($l != null and ((.labels // []) | index("layer:" + $l)) == null)
        | "\(.id): labels must include reserve and layer:\($l)"),
      ($nodes[] | select(reserve) | select((.labels // []) | (index("test") != null or index("capability") != null))
        | "\(.id): a reserve bead can'"'"'t carry test or capability, or dispatch takes it before the pull"),
      ($nodes[] | select(reserve and deferred) | "\(.id): a reserve bead stays open, ready to pull, never deferred"),
      ($nodes[] | select(reserve) | field("Reserve") as $r
        | if $r == "" then "\(.id): labelled reserve, so it needs a line such as Reserve: rank 1, estimate 12 min"
          elif ($r | test("^rank [1-9][0-9]*, estimate [1-9][0-9]* min$") | not)
            then "\(.id): Reserve must read rank <n>, estimate <minutes> min, not \"\($r)\""
          else empty end),
      ($nodes[] | select((reserve | not) and field("Reserve") != "")
        | "\(.id): has a Reserve line, so label it reserve in place of test"),
      ([$nodes[] | select(deferred) | .id] as $gone
        | $nodes[] | select(reserve) | . as $n
        | $edges[] | select(.from == $n.id and .type == "blocks" and (.to as $t | $gone | index($t)))
        | "\($n.id): depends on \(.to), which is deferred, so the reserve bead could never start"),
      ([$nodes[] | select(reserve) | field("Reserve") | capture("^rank (?<r>[0-9]+)") | .r | tonumber] | sort
        | select(length > 0 and . != [range(1; length + 1)])
        | "reserve ranks are \(map(tostring) | join(", ")). Number them 1 to \(length) in the order to pull them"),

      ($nodes[] | select((epic or cap) | not) | . as $n
        | $edges[] | select(.from == $n.id and .type == "blocks" and ((.to // "") | startswith("framer-cap-") | not))
        | "\($n.id): depends on \(.to), which isn'"'"'t a capability"),

      ($nodes[] | select(cap and (deferred | not)) | . as $n | every("Calls") as $calls
        | $edges[] | select(.from == $n.id and .type == "blocks" and .to != "framer-cap-entry" and ((.to // "") | startswith("framer-cap-")))
        | . as $e | select($calls | contains($e.to) | not)
        | "\($n.id): depends on \($e.to), so it needs a Calls: line naming \($e.to) and the code it uses"),

      ($nodes[] | select(cap and (deferred | not)) | . as $n
        | [every("Calls") | scan("framer-cap-[a-z0-9][a-z0-9-]*")] | unique[] as $c
        | select([$edges[] | select(.from == $n.id and .type == "blocks" and .to == $c)] | length == 0)
        | "\($n.id): its Calls: line names \($c), so it needs to depend on \($c)"),

      ($nodes[] | select(deferred) | select((.description // "") | startswith("Skipped.") | not)
        | "\(.id): deferred, but doesn'"'"'t open with \"Skipped.\""),

      ($nodes[] | select((epic or deferred) | not) | select(field("Files") == "") | "\(.id): no Files line"),
      ($nodes[] | select(.id == "framer-cap-entry") | items(field("Files")) as $f
        | select(($f | index("harness/")) == null)
        | ("harness/run", "harness/README.md", "harness/.gitignore") as $t
        | select(($f | index($t)) == null)
        | "\(.id): Files must list \($t), a file the harness template holds"),
      ($nodes[] | field("Budget") as $b | select($b != "" and ($b | test("^[1-9][0-9]{0,5}$") | not))
        | "\(.id): Budget must be a whole number of lines, not \"\($b)\""),
      ($nodes[] | select(cap and (deferred | not)) | select(field("Provides") == "") | "\(.id): no Provides line"),
      ($nodes[] | select(cap and (deferred | not)) | select(field("Verify") == "") | "\(.id): no Verify line"),
      ($nodes[] | select((epic or cap or deferred) | not) | select(field("Proof") == "") | "\(.id): no Proof line"),

      ($nodes[] | select((epic or cap or deferred) | not) | . as $n | items(field("Oracle")) as $o
        | if ($o | length) == 0 then "\($n.id): no Oracle line"
          else $o[] as $e
            | if ($known | index($e)) == null then "\($n.id): \($e) isn'"'"'t in expectations"
              elif ($opened | index($e)) != null then "\($n.id): \($e) is Open, settle it before a test cites it"
              elif ($replaced | index($e)) != null then "\($n.id): \($e) is superseded, cite the entry that replaced it"
              else empty end
          end),

      # No target, no bead (testFramer-6ew.5): the Driver names a probe, a
      # survivor, a hole, an entry or a pick of Frank, or the Oracle names
      # the entry the test checks. A stake alone is no target.
      ($nodes[] | select((epic or cap or deferred) | not) | field("Driver") as $d | field("Oracle") as $o
        | select($d != "" and ([items($d)[] | select(test("^((doc|inv|dict)-[a-z0-9-]*[0-9]|dict|hole [^ ]+|survivor [^ ]+|probe [^ ]+|pick intent-.+)$"))] | length) == 0
                 and ([items($o)[] | select(test("^(dict|doc|inv|char)-[a-z0-9-]*[0-9]$"))] | length) == 0)
        | "\(.id): names no target: a probe, survivor, hole, entry or pick. No target, no bead"),

      ($nodes[] | select((epic or cap or deferred) | not) | . as $n | field("Driver") as $d | field("Kind") as $k
        | field("Oracle") as $o
        | ([$d | scan("pick (intent-[^ ,]+)") | .[0]]) as $pk
        | (if $d == "" then "\($n.id): no Driver line"
           else (items($d)[] | select(test("^(stake [0-9]+|(doc|inv|dict)-[a-z0-9-]*[0-9]|dict|hole [^ ]+|survivor [^ ]+|probe [^ ]+|hotspot [^ ]+|pick intent-(dict|doc|inv|char)-[a-z0-9-]*[0-9])$") | not)
             | "\($n.id): Driver '"'"'\(.)'"'"' isn'"'"'t a stake, entry, hole, survivor, probe, hotspot, dict or pick intent-<entry>") end),
          ($pk[] | . as $key
           | if $intent == "" or $picks[$key] == null then "\($n.id): Driver names pick \($key), which picks.md doesn'"'"'t hold"
             elif $picks[$key] == "ask" then "\($n.id): Driver names pick \($key), answered ask, so no test pins it"
             elif $picks[$key] == "char" then "\($n.id): Driver names pick \($key), which Frank hasn'"'"'t answered, so Kind stays characterization"
             else empty end),
          (if $k == "" then "\($n.id): no Kind line, spec or characterization"
           elif ($k == "spec" or $k == "characterization") | not then "\($n.id): Kind '"'"'\($k)'"'"' isn'"'"'t spec or characterization"
           elif $k == "spec" and ($o | test("\\b(dict|doc|inv)-|\\bdocstring ") | not) and ($pk | length) == 0
             then "\($n.id): Kind spec, but Oracle cites no dict, doc or inv entry and Driver names no intent pick"
           elif $k == "characterization" and ($o | test("\\b(dict|doc|inv)-|\\bdocstring "))
             then "\($n.id): Oracle cites \([items($o)[] | select(test("^(dict|doc|inv)-|^docstring "))] | join(", ")), so intent is found and Kind is spec"
           else empty end)),

      # Only the whole plan holds the run bead, so a one-node graph skips this.
      ($asks | split("\n")[] | select(length > 0 and ([$nodes[] | select(epic)] | length) > 0) | split("\t") | {k: .[0], l: (.[1] // "")}
        | (.k | sub("^intent-"; "")) as $e
        | if .l == "" then "picks.md asks \(.k) with no Level line. Say what the plan delivers now and after the answer"
          elif ($e | test("^(dict|doc|inv|char)-")) | not then empty
          elif ($known | index($e)) == null then "picks.md asks \(.k), but expectations.md holds no \($e)"
          elif [$nodes[] | select((epic or cap or deferred) | not) | items(field("Oracle"))[] | select(. == $e)] | length > 0 then empty
          else "picks.md asks \(.k) at level '"'"'\(.l)'"'"', but no test or reserve bead cites \($e)" end),

      ([$nodes[] | select((epic or deferred) | not) | .id as $id | items(field("Files"))[] | {id: $id, p: .}] as $owned
        | [$owned[] as $a | $owned[] as $b
           | select($a.id != $b.id and ($a.p == $b.p or (($a.p | endswith("/")) and ($b.p | startswith($a.p)))))
           | "\($b.p) is owned by both \([$a.id, $b.id] | sort | join(" and "))"]
        | unique[])
    ] | .[]
' "$plan")

# Merges before the first test can start. A test is ready once every bead
# it depends on, directly or not, has merged, and the gate merges one bead
# at a time. So its count is the size of that set, and the first test is
# the one with the smallest set. Only a whole plan holds framer-cap-entry.
# A one-node file points at beads that already exist, and their state is
# bd's to know, so it gets no chain.
# Between tests with equal sets, a test at priority 0 is first, since that's
# the planner naming it. Priority 0 marks the first test and the capabilities
# it waits on: dispatch takes them first, and the gate holds other reads for a
# priority 0 capability still being written.
# Prints "<test id> <merges> <its priority> <slow ids> <stray ids> <id>, <id>, ..."
# in merge order, or nothing. Slow ids are the capabilities on that chain,
# past framer-cap-entry, without priority 0. Stray ids are other live beads at
# priority 0. Each list is joined by commas, or "-" when empty.
chain=$(jq -r '
  def cap: (.id // "") | startswith("framer-cap-");
  def epic: .type == "epic" or .id == "framer-run";
  def deferred: .status == "deferred";
  def reserve: (.labels // []) | index("reserve") != null;
  def below($deps): . as $start
    | {seen: [], next: ($deps[$start] // [])}
    | until((.next | length) == 0;
        .seen as $s | (.next - $s | unique) as $new
        | {seen: ($s + $new), next: ([$new[] | ($deps[.] // [])[]] | unique - $s - $new)})
    | .seen;

  select([.nodes[].id] | index("framer-cap-entry"))
  | ([.nodes[] | {(.key): .id}] | add) as $byKey
  | ([.nodes | to_entries[] | {(.value.id): .key}] | add) as $pos
  | ([.nodes[] | {(.id): (.priority // 2)}] | add) as $prio
  | ([.edges[] | select(.type == "blocks") | {from: $byKey[.from_key], to: (.to_id // $byKey[.to_key])}
      | select(.from != null and .to != null)]
     | group_by(.from) | map({key: .[0].from, value: map(.to)}) | from_entries) as $deps
  | [.nodes[] | select((epic or cap or deferred or reserve) | not) | .id] as $tests
  | select($tests | length > 0)
  | [.nodes[] | select((epic or deferred) | not) | select(.priority == 0) | .id] as $zero
  | [$tests | to_entries[] | {id: .value, i: .key, set: (.value | below($deps))}]
  | sort_by((.set | length), ($prio[.id] != 0), .i) | first
  | . as $f
  | ([.set[] | select(. != "framer-cap-entry" and startswith("framer-cap-") and ($prio[.] // 0) != 0)] | join(",")) as $slow
  | ([$zero[] | select(. != $f.id and (. as $z | $f.set | index($z) | not))] | join(",")) as $stray
  | "\(.id) \(.set | length) \($prio[.id]) \(if $slow == "" then "-" else $slow end) \(if $stray == "" then "-" else $stray end) \(.set | map({id: ., n: (below($deps) | length), p: ($pos[.] // 999)}) | sort_by(.n, .p) | map(.id) | join(", "))"
' "$plan")

if [[ -n $chain ]]; then
  read -r first merges firstprio slow stray order <<<"$chain"
  # Dispatch takes the top of bd ready, which breaks a priority tie by ID.
  for cap in ${slow//,/ }; do
    [[ $cap == - ]] && continue
    problems+="${problems:+$'\n'}$cap: the first test, $first, waits on it, so give it priority 0. bd ready breaks a priority tie by ID, so dispatch would take another capability first."
  done
  if [[ $firstprio != 0 ]]; then
    problems+="${problems:+$'\n'}$first: the first test, so give it priority 0. bd ready breaks a priority tie by ID, so dispatch would take a priority 1 capability first."
  fi
  for id in ${stray//,/ }; do
    [[ $id == - ]] && continue
    problems+="${problems:+$'\n'}$id: priority 0 marks the first test, $first, and the capabilities it waits on. The gate holds other reads for a priority 0 capability, so give this one its usual priority."
  done
  if ((merges > 3)); then
    problems+="${problems:+$'\n'}first test $first starts after $merges merges: $order. Limit 3. Depend each capability on framer-cap-entry alone unless it calls another capability's code, and plan one test that needs framer-cap-entry and one capability."
  fi
fi

# Gap targets (testFramer-own.91). gaps.sh writes gaps.tsv and the strategy
# pick lives in picks.md, both beside the plan or one level up, like run.env.
# STRATEGY in the environment wins. A draft has no Pick yet, so its Rec counts.
gaps='' strategy=${STRATEGY:-}
for d in "$(dirname "$plan")" "$(dirname "$plan")/.."; do
  [[ -z $gaps && -f $d/gaps.tsv ]] && gaps=$d/gaps.tsv
  if [[ -z $strategy && -f $d/picks.md ]]; then
    strategy=$(awk '/^## / { k = $2 } k == "strategy" && /^Pick:/ { p = $2 } k == "strategy" && /^Rec:/ { r = $2 }
      END { print (p != "" ? p : r) }' "$d/picks.md")
  fi
done
# One row per Target item: id, priority, status, live test (1 or 0), item.
targets=$(jq -r '
  .nodes[] | . as $n
  | ((.type == "epic" or .id == "framer-run" or ((.id // "") | startswith("framer-cap-")) or .status == "deferred"
      or ((.labels // []) | index("reserve") != null)) | not) as $live
  | [(.description // "") | split("\n")[] | select(startswith("Target:")) | sub("^Target:\\s*"; "") | split(",")[]
     | gsub("^\\s+|\\s+$"; "") | select(length > 0)][]
  | [$n.id, ($n.priority // 2), ($n.status // "open"), (if $live then 1 else 0 end), .] | @tsv' "$plan")
cited=0 listed=0
if [[ -n $gaps ]]; then
  listed=$(grep -cv '^#' "$gaps" || true)
fi
if [[ -n $targets && -z $gaps ]]; then
  problems+="${problems:+$'\n'}$(cut -f1 <<<"$targets" | sort -u | sed "s/$/: has a Target: line, but there's no gaps.tsv beside the plan. Run gaps.sh first/")"
elif [[ -n $gaps ]]; then
  # A target is path, path:N or path:N-M. A listed path ending in / holds
  # every file under it. An item matches a row on the same path whose line
  # ranges overlap, or where either side gives no line.
  out=$(STRATEGY="$strategy" awk -F'\t' '
    function parse(t, r) { r["p"] = t; r["a"] = r["b"] = ""
      if (match(t, /:[0-9]+(-[0-9]+)?$/)) { r["p"] = substr(t, 1, RSTART - 1); split(substr(t, RSTART + 1), x, "-"); r["a"] = x[1] + 0; r["b"] = (x[2] == "" ? x[1] : x[2]) + 0 } }
    function hit(item, row,   I, R) { parse(item, I); parse(row, R)
      if (R["p"] ~ /\/$/) return index(I["p"], R["p"]) == 1
      if (I["p"] != R["p"]) return 0
      if (I["a"] == "" || R["a"] == "") return 1
      return I["a"] <= R["b"] && R["a"] <= I["b"] }
    NR == FNR { if ($0 !~ /^#/ && NF >= 2) { n++; row[n] = $2; if (top == "") top = $2 } next }
    {
      ok = 0
      for (i = 1; i <= n; i++) if (hit($5, row[i])) { ok = 1; got[i] = 1 }
      if (!ok) print "problem\t" $1 ": Target " $5 " isn'"'"'t a target in gaps.tsv"
      if (ENVIRON["STRATEGY"] == "gaps" && $4 == 1 && $2 > 1 && !late[$1]++)
        print "problem\t" $1 ": a gap test under strategy gaps, so give it priority 1 (or 0 as the first test), ahead of general tests at 2"
    }
    END {
      c = 0; for (i in got) c++
      print "cited\t" c
      if (ENVIRON["STRATEGY"] == "gaps" && n > 0 && !got[1])
        print "problem\tstrategy gaps: no bead cites the top target, " top ". Plan a test for it, or defer one that says why"
    }' "$gaps" <(printf '%s\n' "$targets" | sed '/^$/d'))
  cited=$(sed -n 's/^cited\t//p' <<<"$out")
  more=$(sed -n 's/^problem\t//p' <<<"$out")
  [[ -z $more ]] || problems+="${problems:+$'\n'}$more"
fi

# Completeness share (testFramer-6ew.5). Stakes alone left demo-qs-1's 39
# unchecked functions untargeted. A whole plan gives COMPLETENESS_SHARE
# percent of its test and reserve beads (default 30) to checked-decision
# gaps and survivors: a Driver naming a probe or a survivor. It applies
# when checked.py's results or the survivors sit beside the plan, and asks
# no more beads than there are gap functions and survivors. 0 turns it off.
pd=$(dirname "$plan")
share=${COMPLETENESS_SHARE:-}
if [[ -z $share ]]; then
  for f in "$pd/run.env" "$pd/../run.env"; do
    [[ -f $f ]] || continue
    share=$(sed -n 's/^COMPLETENESS_SHARE=\([0-9][0-9]*\)$/\1/p' "$f" | tail -1)
    [[ -n $share ]] && break
  done
fi
avail=0
if [[ -s $pd/checked/results.json ]]; then
  avail=$(jq '[.[] | select(.after == "unchecked" or .after == "not reached") | "\(.file):\(.qual)"] | unique | length' "$pd/checked/results.json" 2>/dev/null || echo 0)
fi
if [[ -s $pd/gain/survivors-before.tsv ]]; then
  avail=$(( avail + $(grep -vc '^#' "$pd/gain/survivors-before.tsv" || true) ))
fi
complete=''
if (( avail > 0 )) && jq -e '[.nodes[] | select(.id == "framer-run")] | length > 0' "$plan" >/dev/null; then
  share=${share:-30}
  # Count distinct, real, open targets, not beads (testFramer-6ew.5). A bead
  # counts only for a target no earlier bead named, a target two beads name
  # fails the plan, and a probe or survivor that isn't open in checked's
  # results or the survivors file fails it too. Otherwise 30% of the beads
  # could all name one probe and pass.
  open_ids=$(mktemp) && trap 'rm -f "$open_ids"' EXIT
  if [[ -s $pd/checked/results.json ]]; then
    jq -r '.[] | select(.after == "unchecked" or .after == "not reached") | "probe \(.id)"' "$pd/checked/results.json" >> "$open_ids" 2>/dev/null || true
  fi
  if [[ -s $pd/gain/survivors-before.tsv ]]; then
    awk -F'\t' '!/^#/ && $1 != "" { print "survivor " $1 }' "$pd/gain/survivors-before.tsv" >> "$open_ids"
  fi
  targets=$(jq -r '
    def lines: (.description // "") | split("\n");
    def driver: [lines[] | select(startswith("Driver:"))] | first // "";
    .nodes[] | select(.status != "deferred" and .type != "epic" and .id != "framer-run" and ((.id // "") | startswith("framer-cap-") | not))
    | .id as $id | driver | sub("^Driver:\\s*"; "") | split(",")[] | gsub("^\\s+|\\s+$"; "")
    | select(test("^(probe|survivor) [^ ]+$")) | "\($id)\t\(.)"' "$plan")
  ntests=$(jq '[.nodes[] | select(.status != "deferred" and .type != "epic" and .id != "framer-run" and ((.id // "") | startswith("framer-cap-") | not))] | length' "$plan")
  read -r ncomp tprob < <(awk -F'\t' -v open="$open_ids" '
    BEGIN { while ((getline l < open) > 0) ok[l] = 1 }
    {
      if (!($2 in ok)) { bad = bad sprintf("%s: %s is not an open target in checked results or survivors\n", $1, $2); next }
      if ($2 in owner) { dup = dup sprintf("%s and %s both target %s\n", owner[$2], $1, $2); next }
      owner[$2] = $1
      if (!($1 in counted)) { counted[$1] = 1; n++ }
    }
    END { printf "%d %s\n", n + 0, (bad dup == "" ? "-" : "x"); printf "%s%s", bad, dup > "/dev/stderr" }' <<< "$targets" 2> "$open_ids.prob")
  if [[ $tprob == x ]]; then
    while IFS= read -r l; do [[ -n $l ]] && problems+="${problems:+$'\n'}$l"; done < "$open_ids.prob"
  fi
  rm -f "$open_ids.prob"
  need=$(( (share * ntests + 99) / 100 ))
  (( need <= avail )) || need=$avail
  complete=", completeness $ncomp of $ntests, share $share%"
  if (( ncomp < need )); then
    problems+="${problems:+$'\n'}completeness share: $ncomp of $ntests test and reserve beads target a probe or survivor, and COMPLETENESS_SHARE $share% needs $need. Draft them with writer.py pick (framer-plan step 4)"
  fi
fi

if [[ -n $problems ]]; then
  printf '%s\n' "$problems"
  exit 1
fi

counts=$(jq -r --arg def "${LINE_BUDGET:-}" '
  def cap: .id | startswith("framer-cap-");
  def budget: [(.description // "") | split("\n")[] | select(startswith("Budget:")) | sub("^Budget:\\s*"; "")] | first;
  def reserve: (.labels // []) | index("reserve") != null;
  [.nodes[] | select(.status == "deferred")] as $d
  | [.nodes[] | select(.status != "deferred" and .type != "epic" and .id != "framer-run")] as $live
  | [$live[] | select(reserve)] as $r
  | "ok: \(.nodes | length) nodes, \([$live[] | select(cap)] | length) capability, \([$live[] | select((cap or reserve) | not)] | length) test"
    + (if ($r | length) > 0 then ", \($r | length) reserve" else "" end) + ", \($d | length) deferred"
    + (if $def == "" then "" else ", budget \([$live[] | (budget // $def) | tonumber] | add // 0) lines" end)
' "$plan")
if [[ -n $strategy ]]; then
  counts+=", strategy $strategy"
  [[ $strategy != gaps || -z $gaps ]] || counts+=", $cited of $listed targets cited"
fi
counts+=$complete
if [[ -n $chain ]]; then
  ((merges == 1)) && unit=merge || unit=merges
  counts+=". first test $first after $merges $unit: $order"
fi
printf '%s\n' "$counts"

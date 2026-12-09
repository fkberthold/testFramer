#!/usr/bin/env bash
# Upgrade the tests a char entry backs once Frank answers its intent pick
# (testFramer-own.171). The planner asks a plan question when a cut item
# has no oracle, builds on a char entry from a real run, and defaults the
# pick to char so the build doesn't wait. His answer states the intent, so
# each test whose Oracle cites that entry becomes Kind spec, with the pick
# on its Driver. An open bead is rewritten in place. A merged one gets a
# small test bead that re-routes the file's provenance block.
# usage: upgrade.sh intent-<entry id>
set -euo pipefail

usage() { echo "usage: upgrade.sh intent-<entry id>" >&2; exit 2; }
[[ $# -eq 1 && $1 == intent-?* ]] || usage
key=$1 entry=${1#intent-}
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
FR=$ROOT/.framer
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"

pick=$(KEY=$key awk '/^## / { cur = $2 }
  cur == ENVIRON["KEY"] && /^Pick:/ { sub(/^Pick:[[:space:]]*/, ""); print; exit }' "$FR/picks.md" 2>/dev/null || true)
word=${pick%% *}
if [[ $pick != *"[frank]" ]]; then
  echo "upgrade.sh: Frank hasn't answered $key, so its tests stay characterization"
  exit 0
fi
case $word in
  ask) echo "upgrade.sh: $key answered ask, so no test pins it until Frank settles it"; exit 0 ;;
  char) echo "upgrade.sh: $key answered char, so its tests stay characterization"; exit 0 ;;
esac
answer=${pick% \[frank\]}

# Test and reserve beads whose Oracle cites the entry and whose Kind is
# still characterization.
beads=$(bd list --all --limit 0 --json </dev/null | jq -c --arg e "$entry" '
  def field($n): [(.description // "") | split("\n")[] | select(startswith($n + ":")) | sub("^[A-Za-z]+:\\s*"; "")] | first // "";
  .[] | select(((.labels // []) | index("test") or index("reserve")))
  | select(field("Kind") == "characterization")
  | select(field("Oracle") | split(",") | map(gsub("^\\s+|\\s+$"; "")) | index($e))
  | {id, status, title, description, labels}')

# A title loses its characterization label once the test is spec.
spec_title() {
  sed -E 's/ ?\((characterization|Characterization)\)//; s/ characterization:/:/; s/^Characterization: //; s/ characterization$//' <<<"$1"
}

# The description with Kind spec and the pick added to Driver.
spec_desc() {
  K=$key awk '
    /^Kind:[[:space:]]*characterization[[:space:]]*$/ { print "Kind: spec"; next }
    /^Driver:/ && index($0, "pick " ENVIRON["K"]) == 0 { print $0 ", pick " ENVIRON["K"]; next }
    { print }' <<<"$1"
}

n=0
while IFS= read -r b; do
  [[ -n $b ]] || continue
  id=$(jq -r .id <<<"$b") st=$(jq -r .status <<<"$b")
  title=$(jq -r .title <<<"$b") desc=$(jq -r .description <<<"$b")
  if [[ $st != closed ]]; then
    bd update "$id" --title "$(spec_title "$title")" --body-file - \
      --append-notes "[frank] $key: $answer. Kind is spec now, so the test holds that answer and its provenance block says Kind: spec with pick $key on Driver." \
      >/dev/null <<<"$(spec_desc "$desc")"
    echo "$id: Kind spec, Driver names pick $key"
    n=$((n + 1))
    continue
  fi
  new=$id-spec
  if bd show "$new" --json </dev/null >/dev/null 2>&1; then continue; fi
  layer=$(jq -r '[.labels[] | select(startswith("layer:"))] | first // ""' <<<"$b")
  files=$(sed -n 's/^Files:[[:space:]]*//p' <<<"$desc" | head -1)
  driver=$(spec_desc "$desc" | sed -n 's/^Driver:[[:space:]]*//p' | head -1)
  oracle=$(sed -n 's/^Oracle:[[:space:]]*//p' <<<"$desc" | head -1)
  mkdir -p "$FR/beads"
  graph=$FR/beads/upgrade-$id.json
  body="Re-routes the provenance of $id, merged on $entry as characterization, to spec. Frank answered $key: $answer [frank]."
  body+=" The test's provenance block gets Kind: spec and pick $key on Driver. Where his answer differs from $entry's Claim,"
  body+=" the test holds his answer, with the layer's strict expected-failure marker and \"real bug\" in the reason when the code disagrees."
  body+=$'\n\n'"Driver: $driver"$'\n'"Oracle: $oracle"$'\n'"Kind: spec"$'\n'"Files: $files"$'\n'
  body+="Proof: change the value the test asserts to one Frank's answer rules out, watch it fail, revert"
  jq -n --arg id "$new" --arg t "Spec: $(spec_title "$title")" --arg layer "$layer" --arg d "$body" '
    {nodes: [{key: "up", id: $id, title: $t, labels: (["test"] + (if $layer == "" then [] else [$layer] end)),
      priority: 1, description: $d}],
     edges: [{from_key: "up", to_id: "framer-run", type: "parent-child"},
             {from_key: "up", to_id: "framer-cap-entry", type: "blocks"}]}' > "$graph"
  if ! out=$(bash "$HERE/check-plan.sh" "$graph" "$FR/expectations.md" 2>&1); then
    echo "upgrade.sh: check-plan refused $new: $out" >&2
    exit 1
  fi
  bd create --graph "$graph" </dev/null >/dev/null
  echo "$new filed: re-routes $id's provenance to spec, ready for dispatch"
  n=$((n + 1))
done <<<"$beads"

(( n > 0 )) || echo "upgrade.sh: $key answered, nothing left to upgrade"

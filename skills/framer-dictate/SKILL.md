---
name: framer-dictate
description: Records Frank's walkthrough of the running SUT as rank 1 dict entries in .framer/expectations.md, then creates the framer-e2e bead from them. Use only when framer-run directs it or Frank asks to dictate.
---

# framer-dictate

Frank walks through the running SUT and tells you each step: what he does and
what he expects to see. You turn each step into a `dict` entry, read it back,
and append it once he accepts it. These entries rank 1, the top of the oracle,
and the run's one E2E test is built from them. His words are the spec. Read
every gap back to him and never fill one yourself.

## 1. Start

Each Bash call starts a fresh shell, so every snippet here sets `ROOT` first.
This one lists earlier `dict` entries and prints the URL for Frank's browser:

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
awk '/^### /{p = ($2 ~ /^dict-/)} p' "$ROOT/.framer/expectations.md" 2>/dev/null
bash "$ROOT/.claude/skills/framer-run/framer.sh" url || echo "no URL yet"
```

`framer.sh url` adds `FRAMER_PORT_OFFSET` to the standup lane's URL.

This one prints the clock line:

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
. "$ROOT/.framer/run.env"
now=$(date +%s)
if [ -n "${BUILD_START:-}" ]; then echo "T+$(( (now - BUILD_START) / 60 ))"; else echo "pre+$(( (now - ${RUN_START:-$now}) / 60 ))"; fi
```

1. Start each message to Frank with the clock line.
2. If `dict` entries exist, show their Claim lines. Ask whether to go on from
   the last step or correct one. Numbering continues either way.
3. Print the URL for Frank's browser. Never open a browser. With no URL yet,
   Frank can dictate from memory, the docs, or what the interviewers tell him.
4. Ask him to walk the path one step at a time, saying what he does and sees.
   He says "done" at the end.

## 2. Each step

1. Restate the step as one entry. Keep his words. Change only order and
   punctuation.
2. Find the gaps listed below. Write one question per gap, quoting his words.
3. Send the entry and its questions in one message.
4. When he answers, put the answer in the Claim in his words and read it back.
5. When he accepts, append the entry tagged `[agreed]`.
6. If he moves on with a question unsettled, append the entry tagged
   `[frank]`, with an `Open:` line holding the question.

A gap is any of these:

- a value he didn't give: item, count, total, user
- a vague check: "works", "looks right", "shows the order"
- an element that could be one of several
- format or units: currency, dates, rounding, case
- timing: "after a bit", "eventually"
- a step the app may need that he skipped, such as login
- an existing `doc` or `char` entry that disagrees

Never fill a gap. Don't invent a value, choose between two readings, add a
step or a check, or copy an expectation from the docs into his entry. Don't
test his claim against the app either. His value stands, and a disagreement
becomes a finding when the test runs. If he says "you pick", propose one value
from what he has said or the recon evidence. Label it as your proposal and
record it only on his yes. When a `doc` or `char` entry disagrees and he keeps
his version, add `Conflict: <id> says <its claim> [claude]`.

```
### dict-4 (rank 1) [agreed]
Claim: Step 4. Submit the order form with 2 widgets. The confirmation page shows "Order placed" and a total of $30.00.
Source: walkthrough 14:12, /orders/new
Layer: e2e
```

- `Claim:` starts `Step <k>.`, or `Throughout.` for a check on every step.
- `Source:` is `walkthrough <HH:MM>, <page>`.
- From interviewers, it's `interviewers via Frank <HH:MM>`.
- Without the app, it's `dictated without the app <HH:MM>`.
- A correction is a new entry with `Supersedes: dict-<n>`.
- A correction keeps the old step number.

Print the next number first:

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
echo "dict next $(( $(sed -nE 's/^### dict-([0-9]+) .*/\1/p' "$ROOT/.framer/expectations.md" 2>/dev/null | sort -n | tail -1) + 1 ))"
```

Then append the whole entry with one quoted heredoc, with the ID written in
literally. framer-docs appends to the same file at the same time, and one
command per entry keeps the two from mixing. The quotes keep a `$` in the
claim literal.

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
cat >> "$ROOT/.framer/expectations.md" <<'EOF'

### dict-4 (rank 1) [agreed]
Claim: Step 4. Submit the order form with 2 widgets. The confirmation page shows "Order placed" and a total of $30.00.
Source: walkthrough 14:12, /orders/new
Layer: e2e
EOF
```

## 3. Done

When Frank says done:

1. Read back the whole path, each Claim in step order. List every entry still
   `Open:`. Ask him once whether anything is missing.
2. Ask him to settle each `Open:` entry. Each answer is a new entry with
   `Supersedes:`.
3. Run `bd show framer-run`. If it fails, framer-plan will create `framer-e2e`
   from these entries later. Tell Frank in one line and stop.
4. Run `bd show framer-e2e`. If it succeeds, the bead already exists. Run
   `bd update framer-e2e --append-notes "[frank] dictation added dict-7, dict-8"`
   with the new IDs, and stop.
5. Otherwise write `.framer/beads/framer-e2e.json`, check it and create it.

```json
{"nodes": [
  {"key": "e2e", "id": "framer-e2e", "title": "E2E: place an order and see it confirmed",
   "labels": ["test", "layer:e2e"], "priority": 1,
   "description": "The one end-to-end test, dictated by Frank while he walked the running app. It places an order and checks the confirmation and total, which covers his first stake. Where the app disagrees, the test keeps his value and the worker reports a finding.\n\nOracle: dict-1, dict-2, dict-3, dict-4\nFiles: harness/e2e/\nProof: change one dictated expected value, watch the test fail on that entry, revert",
   "acceptance_criteria": "harness/run e2e performs every Oracle step in order against the running SUT."}],
 "edges": [
  {"from_key": "e2e", "to_id": "framer-run", "type": "parent-child"},
  {"from_key": "e2e", "to_id": "framer-cap-entry", "type": "blocks"}]}
```

Cite only current entries. Skip any that a later entry supersedes, and leave
out any still `Open:`. Name each one left out in the node's `notes` as
`[claude] dict-4 left out, Open: <question>`. Add a `blocks` edge to each
existing capability the path needs. `bd list --label capability --all` lists
them.

```bash
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
bash "$ROOT/.claude/skills/framer-plan/check-plan.sh" "$ROOT/.framer/beads/framer-e2e.json" "$ROOT/.framer/expectations.md" &&
  bd create --graph "$ROOT/.framer/beads/framer-e2e.json"
```

The create runs only when the check prints `ok:`. Otherwise fix every line
it prints and run it again. If the create says the ID
exists, an earlier pass made the bead. Tell Frank in one line which entries
the bead cites. Then return to framer-run if it sent you.

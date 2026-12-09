# Harness guide

<!--
Format. The orchestrator rewrites this file after every merge, and no one
else writes it. Frank reads it while workers run and presents from it, so
each section opens with its conclusion. Name every merged bead by id (the
gate's docs-stale check looks for each one). Point at code as path:line.
Give counts, not adjectives. Tag a claim no file backs [claude]. Keep this
comment, and replace each <angle> line below.
-->

Updated: <T+mm> after <bead id>, <n> of <m> beads merged

## Architecture

<One paragraph. What the SUT is, how harness/run reaches it, which layers
exist and why the cut fell where it did. Name the capabilities every test
shares.>

## Layer map

| Layer | Tool | Directory | Tests | Oracle |
|---|---|---|---|---|
| <layer> | <tool> | harness/<layer>/ | <n>, <bead ids> | <entry ids> |

## Capabilities

| Capability | Provides | Code |
|---|---|---|
| <bead id> | <what tests get, one line> | <path:line> |

## How to run

```
harness/run              # every layer
harness/run <layer>      # one layer
```

<What a run needs first (the SUT up, env from a capability), where results
land, and what exit 0 means.>

## How to add a test

<Numbered steps a newcomer follows: copy the layer's pattern file, cite an
expectation entry in the test's name or docstring, take setup only from a
capability, show it fails, run harness/run <layer>.>

## Known gaps and deliberate skips

- <a skipped bead or open gap, and why>

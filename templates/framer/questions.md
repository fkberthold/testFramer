# Likely questions

<!--
Format. The orchestrator updates this file after every merge, and no one
else writes it. Each entry is a probe an interviewer would make about the
harness, with a short answer Frank can give and the code that backs it.
Keep the four groups. Add, revise or drop entries as the harness changes,
so every answer is true of main now. An answer points at code as path:line
or at an expectation entry by id. Tag a claim no file backs [claude].
The Updated line names every merged bead by id, since the gate's
docs-stale check looks for each one. Keep this comment, and fill in the
Updated line's <angle> parts.

    ### Why does the orders test trust the docs over the code?
    A: doc-12 ranks above characterization, and the code's default is the
    finding. Test: harness/api/test_orders.py:14. Entry: doc-12.
-->

Updated: <T+mm> after <bead id>. Merged: <every merged bead id>

## Why this oracle

## What isn't covered

## Failure modes

## How to extend

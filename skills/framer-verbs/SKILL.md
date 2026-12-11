---
name: framer-verbs
description: The run's standard verb scripts under .framer/scripts, one per action (install deps, run a layer or the suite, measure coverage, list, run or apply mutants, invoke the SUT). Use only when a framer agent is about to take one of those actions, to find and call the verb instead of composing a command.
---

# framer-verbs

Every action a run takes on the SUT or the harness has one verb. Read
`VERBS.md` beside this file for the twelve contracts, then
`.framer/scripts/INDEX.md` in the working repo for this run's scripts:
which are present, which are missing and why.

- Call `.framer/scripts/<verb>` with the call INDEX.md shows. Never call the
  tool behind it.
- A missing verb exits 2 with `not measured: <why>`. Carry that line into
  what you write. Don't work around it.
- An action with no verb, or a verb that fails in a way its contract
  doesn't cover: raise a block naming the action
  (`bash .claude/skills/framer-run/framer.sh block raise ...`). Never write a
  script that does a verb's job.

Recon writes the scripts with `verbs.sh` (`ship`, `new`, `missing`,
`manifest`, `index`, `check`) and proves each with `<verb> --self-test`.

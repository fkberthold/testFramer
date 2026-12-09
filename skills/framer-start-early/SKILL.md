---
name: framer-start-early
description: Unattended framer entry, started during the introduction. Records MODE=early and runs framer-run, so recon is done before the build clock starts.
disable-model-invocation: true
argument-hint: [unattended]
---

# framer-start-early

Frank is in the introduction and is not watching. Ask nothing and wait for no
one until `BUILD_START` is set. A failure goes in its lane file and the status
line, and the rest carries on.

1. Record the mode. RUN_START is written once, so a restart keeps it.

   ```bash start
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   echo "MODE=early" >> "$ROOT/.framer/run.env"
   grep -q '^RUN_START=' "$ROOT/.framer/run.env" || echo "RUN_START=$(date +%s)" >> "$ROOT/.framer/run.env"
   bash "$ROOT/.claude/skills/framer-run/framer.sh" status "early run started"
   ```

2. Print one line for Frank to find later, starting with the clock from that status line:
   `pre+0 early run. Type stakes into .framer/stakes.md any time. Your first message here starts the build clock.`
   If the clock reads `T+`, the build has started, so end the line after the stakes sentence.
3. If this skill started with the argument `unattended`, run the Unattended snippet below. Then invoke framer-run with the Skill tool. If that fails, read `.claude/skills/framer-run/SKILL.md` and follow it.

## Unattended

If this skill started with the argument `unattended`, as in
`/framer-start-early unattended`, nobody will be at the gate. Step 3 runs this. It
appends `UNATTENDED=1` once, so framer-gate merges a capability whose
checks pass on its own and logs it, as it always does for a test. Every
stop reason still sends a bead to the live read, where it waits. Nothing
else changes. Without the argument the gate is attended.

```bash unattended
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
grep -q '^UNATTENDED=1$' "$ROOT/.framer/run.env" || echo "UNATTENDED=1" >> "$ROOT/.framer/run.env"
```

## Frank's first message

His first message in this session starts the build clock. Run this before
anything else. It does nothing once the clock has started. A command from
the page counts as his first message. framer-run's inbox watcher starts the
clock itself when it prints one, so never tell him to type here instead.

```bash first-reply
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
grep -q '^BUILD_START=' "$ROOT/.framer/run.env" || echo "BUILD_START=$(date +%s)" >> "$ROOT/.framer/run.env"
```

Skip it if he says the build has not started. If he gives a start time, use
framer-run's "clock started" line instead. From then on the run is attended.
Go back to framer-run's loop.

During the build Frank can say `hold` to stop reserve pulls, `hold
survivors` to stop only survivor beads, `resume` to undo either, or `pull
<bead-id>` to pull that reserve bead next. framer-run's Reserve section
defines all four. He can say `read <id>` to see a merged bead from BUILD.md's
read queue, or `rework <id> <why>` to open a fix bead for it.
framer-gate's Read queue section defines both. Offer no other command.

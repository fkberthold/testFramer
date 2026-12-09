---
name: framer-start-late
description: Attended framer entry at the start of the build. Records MODE=late, starts the build clock, asks Frank for stakes while recon runs, and runs framer-run.
disable-model-invocation: true
argument-hint: [unattended]
---

# framer-start-late

Frank is here and the build clock starts now. Recon comes out of build time,
so it ends at CHECK_STANDUP, minute 15 by default.

1. Record the mode and start the clock. RUN_START and BUILD_START are written once, so a restart keeps them.
   A restart of an early run before the build keeps MODE=early and leaves the clock alone. It prints `KEPT EARLY`.

   ```bash start
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   E="$ROOT/.framer/run.env"
   if [ "$(grep '^MODE=' "$E" | tail -1)" = MODE=early ] && ! grep -q '^BUILD_START=' "$E"; then
     bash "$ROOT/.claude/skills/framer-run/framer.sh" status "early run resumed, build clock not started"
     echo "KEPT EARLY"
   else
     echo "MODE=late" >> "$E"
     grep -q '^RUN_START=' "$E" || echo "RUN_START=$(date +%s)" >> "$E"
     grep -q '^BUILD_START=' "$E" || echo "BUILD_START=$(date +%s)" >> "$E"
     bash "$ROOT/.claude/skills/framer-run/framer.sh" status "late run started"
   fi
   ```

   On `KEPT EARLY`, print one line starting with the clock from that status line:
   `pre+N resumed the early run. Has the build started? Say yes to start the clock now.`
   Do not wait for the answer. Skip step 2 and go on to step 3. Handle his reply by the
   "Frank's first message" section of `.claude/skills/framer-start-early/SKILL.md`.

2. Check for stakes. This succeeds once `.framer/stakes.md` holds a line from Frank.

   ```bash stakes
   ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
   grep -v '^#' "$ROOT/.framer/stakes.md" | grep -q '[^[:space:]]'
   ```

   If it fails, print `T+0 What matters most in this system? One line each.` Do not wait for the answer. Go on to step 3.
3. If this skill started with the argument `unattended`, run the Unattended snippet below. Then invoke framer-run with the Skill tool. If that fails, read `.claude/skills/framer-run/SKILL.md` and follow it.

## Unattended

If this skill started with the argument `unattended`, as in
`/framer-start-late unattended`, nobody will be at the gate. Step 3 runs this. It
appends `UNATTENDED=1` once, so framer-gate merges a capability whose
checks pass on its own and logs it, as it always does for a test. Every
stop reason still sends a bead to the live read, where it waits. Nothing
else changes. Without the argument the gate is attended.

```bash unattended
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
grep -q '^UNATTENDED=1$' "$ROOT/.framer/run.env" || echo "UNATTENDED=1" >> "$ROOT/.framer/run.env"
```

## While the run goes on

When Frank answers the stakes question, append his lines in his words:

```bash stakes-add
ROOT=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
cat >> "$ROOT/.framer/stakes.md" <<'EOF'
<his lines, one per line>
EOF
```

framer-recon rereads the file on its next report rewrite and shows each
determination as its evidence lands. Record each answer with framer-run's
`framer.sh pick`. Frank can say "dictate" at any time to start framer-dictate.
framer-run also offers it once the SUT is up.

During the build Frank can say `hold` to stop reserve pulls, `hold
survivors` to stop only survivor beads, `resume` to undo either, or `pull
<bead-id>` to pull that reserve bead next. framer-run's Reserve section
defines all four. He can say `read <id>` to see a merged bead from BUILD.md's
read queue, or `rework <id> <why>` to open a fix bead for it.
framer-gate's Read queue section defines both. Offer no other command.

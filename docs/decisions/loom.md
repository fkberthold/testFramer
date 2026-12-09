# testFramer and loom

Status: decided 2026-11-29. Revisit after rehearsal 3 (`testFramer-own.32`).

## Decision

testFramer stays a standalone rig for now [frank]. It doesn't become a
special case of `~/repos/loom` until rehearsals 1 to 3 pass. Until then the
two repos may share conventions, but not code.

## Why

Loom is mid-rebuild. Its install setup was removed on purpose, and the new
plugin starts with no checks and no skills. It had 8 open P1 bugs on
2026-11-29, one of them a red test suite on main. testFramer would have no
stable place to put its skills.

The configs conflict. testFramer turns superpowers off and hides the user
`CLAUDE.md` in rig sessions (`config-isolation.md`). Loom turns superpowers
and beadpowers on in every repo that adopts it. I suspect a loom-hosted rig
would undo its own isolation.

Timing decides the rest. Only one full run exists, with an agent playing
Frank. A merge now would void the smoke-run evidence while loom changes
underneath it.

## Overlap

Both repos do these, in similar but not identical code:

- split a plan into beads
- run workers in worktrees
- use a `Files:` line to decide what runs in parallel
- prove a test fails before it passes

The gates differ in kind. Loom's gates are hooks that block an agent.
testFramer's gate is Frank reading each bead before it merges, under a cap.

These testFramer parts have no loom counterpart: the VM, the clock, recon
lanes, picks, dictation, profiles, the SUT snapshot, and the guide and
questions files.

## Options for later

1. **Share conventions (allowed now).** Agree on the `Files:` format, bead
   labels and brief fields. Hours of work.
2. **Shared core library.** Move the bead and worktree helpers into one
   package both repos use. About a week, since both need new tests.
3. **testFramer as a loom mode.** A few days, plus reversing the isolation
   decision and testing loom's hooks in the VM.

The effort figures are estimates from the research, not measured.

## What would change this

- A rehearsal fails on worktree or merge bugs loom already fixed. That
  points to option 2.
- Loom ships skills again, its tests go green, and a loom repo passes
  testFramer's isolation checks in the VM. That points to option 3.

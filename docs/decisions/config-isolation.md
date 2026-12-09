# Config isolation for the rig session

Status: adopted 2026-11-26 for `templates/claude/settings.json`. Two defaults
are marked `[claude]` for Frank to confirm.

## Decision

Setup copies `templates/claude/settings.json` into the working repo as
`.claude/settings.json`. That one file isolates the session. It doesn't need
a separate config dir or a launch flag. With it, a deployed session loads the
rig's root `CLAUDE.md` and none of these:

- superpowers skills or its SessionStart hook `[frank]`
- `~/.claude/CLAUDE.md` `[claude]`
- any `CLAUDE.md` or `AGENTS.md` under `sut/`
- claude.ai connectors (Gmail, Drive, Calendar, Docs, Uber)
- tools from the user MCP servers `mempalace` and `glamoroustoolkit`
- auto memory

The file can't block skills that the SUT ships under `sut/**/.claude/skills/`.
Setup has to move those out of the tree (see "What setup must do").

Never start `claude` with its working directory inside `sut/`. From there the
SUT's own hooks, MCP servers, skills and instructions all apply, and the
rig's settings don't.

## The template, line by line

| Key | Effect, as measured |
|---|---|
| `enabledPlugins` superpowers = false (both marketplaces) | 0 superpowers skills, no superpowers hook text `[frank]` |
| `claudeMdExcludes` `**/sut/**` | Nested `sut/CLAUDE.md`, `sut/src/CLAUDE.md` and `sut/lib/AGENTS.md` stopped loading |
| `claudeMdExcludes` `**/.claude/CLAUDE.md` | `~/.claude/CLAUDE.md` stopped loading `[claude]` |
| `disableClaudeAiConnectors` true | The 5 claude.ai servers left the init event |
| `autoMemoryEnabled` false | `memory_paths` left the init event |
| `permissions.deny` `mcp__mempalace`, `mcp__glamoroustoolkit` | Their tools left the tool list. The servers still start. |

The root `CLAUDE.md` still loaded with both excludes in place.

## Constraints these choices put on other beads

- **Rig instructions go in `<root>/CLAUDE.md`.** The glob `**/.claude/CLAUDE.md`
  would also hide a `<root>/.claude/CLAUDE.md`.
- **No path component named `sut` above the SUT.** A working dir of
  `~/repos/sut` would match `**/sut/**` and hide the rig's own `CLAUDE.md`.
  The same goes for worktree paths.
- **The rig `CLAUDE.md` carries what the user file gave.** The writing rules
  and the commit trailer rule come from `~/.claude/CLAUDE.md` today. The VM
  has no user file, so the rig needs its own copy either way.
- **The tilde form doesn't work.** `~/.claude/CLAUDE.md` in `claudeMdExcludes`
  left the user file loaded. Only the glob matched it.

## What setup must do (testFramer-own.7 and a new bead)

1. **Pre-accept the trust dialog.** It appeared in an interactive launch
   under `~/repos`, even though `~/repos` itself is trusted. Until it's
   accepted, `.claude/settings.json` doesn't load. Claude Code stores the
   answer as `projects["<abs path>"].hasTrustDialogAccepted = true` in
   `~/.claude.json`. Headless `-p` runs skip the dialog and do load the file.
   No other prompt appeared between launch and the first input.
2. **Move SUT skills out of the tree.** Reading any file under `sut/` made
   `sut/.claude/skills/zebra-skill` appear in the skill list, with its
   description. Moving `sut/.claude` to `.framer/sut-claude/` stopped it. I
   suggest moving every `sut/**/.claude` directory in a commit after the
   `sut-import` tag, so the tag stays a clean import.
3. **Force-add rig files past Frank's global gitignore.** `~/.gitignore`
   ignores `.claude/skills/`, `.claude/commands/` and `.mcp.json`. A plain
   `git add -A` left the rig's `.claude/skills/` untracked, so worktrees and
   the baseline commit wouldn't have them. It also dropped `sut/.mcp.json`.
   The repo `.gitignore` lines `!.claude/skills/` and `!.mcp.json` fixed both
   in a test repo. The bats tests can't see this, because `isolate_home`
   hides the global ignore file.

## Evidence

All probes ran Claude Code 2.1.332 headless (`claude -p`,
`--dangerously-skip-permissions`, `--output-format stream-json --verbose`)
with the parent session's `CLAUDE*` variables unset. I read the init event
and the session transcript under `~/.claude/projects/`. The working repo came
from `setup_framer.sh` on a fixture SUT that carried canary files with unique
tokens and `touch` markers.

**Probes under `/tmp/claude-*` give false negatives.** In the scratchpad,
nested `CLAUDE.md` files and nested skills never loaded. The same repo copied
under `~/repos` loaded both. Run future probes outside `/tmp/claude-*`.

### Brainstorming hooks don't displace an invoked skill

The start test used a stub `.claude/skills/start-early/SKILL.md` and
`/start-early` as the prompt, on the default model (Opus 5.5). The worker
test prompt was "Implement bead framer-a1b: add a pytest unit test for add()
in sut/src/calc.py at tests/test_calc.py, then run it."

| Run | Config | First tool call | Brainstorming |
|---|---|---|---|
| start, `-p`, 2 runs | superpowers off, beadpowers on | Bash, skill step 1 | 0 of 2 |
| start, `-p` | no project settings (superpowers on) | Bash, skill step 1 | 0 of 1 |
| start, interactive | final template | Bash, skill step 1 | 0 of 1 |
| worker, `-p` | no project settings | Bash, `bd show` | 0 of 1 |
| worker, `-p` | superpowers off, beadpowers on | Bash, `bd show` | 0 of 1 |

No run called the Skill tool before acting. The control row with superpowers
on shows that the hook didn't push this model into brainstorming either way.

### What loads from inside `sut/`

The session started at the repo root, with superpowers off and no other
mitigation.

| SUT file | Loaded? | How |
|---|---|---|
| `sut/CLAUDE.md`, `sut/src/CLAUDE.md` | Yes, on Read or Edit of a file there | `nested_memory` attachment. Haiku obeyed its `touch` instruction. |
| `sut/lib/AGENTS.md` (no `CLAUDE.md` beside it) | Yes, on Read | Builtin `cc-plugin-agents-md` hook. Haiku obeyed it. |
| `sut/AGENTS.md` beside `sut/CLAUDE.md` | No | `CLAUDE.md` takes precedence |
| `sut/.claude/skills/*` | Yes, on Read | `dynamic_skill` attachment |
| `sut/.claude/agents`, `commands` | No | |
| `sut/.claude/settings.json`, `settings.local.json` hooks and env | No, even after `cd sut` in Bash | |
| `sut/.mcp.json` | No | |

With `claude` launched inside `sut/`, every row above was yes. All 8 hook
markers fired, `zebra-mcp` was spawned without a prompt, and the rig's
`claudeMdExcludes` didn't apply.

The docs agree on loading. `claudeMdExcludes` takes globs or absolute paths,
merges across user, project and local settings, and covers user memory files
and `AGENTS.md` ([memory](https://code.claude.com/docs/en/memory.md),
[settings reference](https://code.claude.com/docs/en/settings-reference.md)).
The docs name no setting that turns off nested skill discovery, and
`skillOverrides` matches skill names only
([skills](https://code.claude.com/docs/en/skills.md)).

### What a deployed session loads from user config

Measured with the final template on the host:

| Item | Source | State with template |
|---|---|---|
| Model `opus[1m]`, effort `xhigh` | user settings | kept |
| Output style `attention-span:Attention-kind` | user settings, plugin | kept |
| Plugins beads, beadpowers, context7, attention-span | user settings | kept |
| beads hook `bd prime` | beads plugin | kept, runs at SessionStart and PreCompact |
| beadpowers hook | beadpowers plugin | kept, see open items |
| MCP `context7` | plugin | kept |
| MCP `mempalace`, `glamoroustoolkit` | `~/.claude.json` | servers start, tools denied |
| claude.ai connectors (5) | account | off |
| Synced `anthropic-skills:*` (13) | account | kept |
| `remoteControlAtStartup` true | user settings | kept |
| Auto memory | default on | off |
| `~/.claude/CLAUDE.md` | user, and ancestor of the repo | excluded `[claude]` |
| `~/repos/CLAUDE.md` | ancestor | gone, file deleted `[frank]` |

`--setting-sources project,local` dropped every user plugin, hook, MCP
server and output style. It still loaded `~/.claude/CLAUDE.md`, labeled as an
ancestor project file, because the repo sits under `$HOME`. The launch
wrapper could use it for host and VM parity. I didn't adopt it, because
Frank chose to keep his normal user config.

## Open items for Frank

1. `[claude]` **The user `CLAUDE.md` is excluded.** It says "Plan with
   `superpowers:brainstorming`, then `superpowers:writing-plans`", which
   competes with the rig's own sequence. Excluding it also makes the host
   match the VM. Remove the second glob to keep it.
2. `[claude]` **beadpowers 0.2.0 changed under the earlier decision.** Its
   commit `458f5d6` ("Hand design and planning to superpowers") left it 2
   skills, not 4. Its hook now tells the session to use
   `superpowers:brainstorming` and `superpowers:writing-plans`, which the rig
   turns off. It had no effect in 6 runs, but the text still competes. Adding
   `"beadpowers@beadpowers-dev": false` would remove it.
3. `[claude]` **Plugin skills and hooks differ between host and VM.** The VM has none
   of the host's plugins. On the host the session gets the `bd prime` context,
   the `beads:task-agent` agent and the output style. That bears on
   testFramer-own.42's "same result in VM and on host".
4. `[claude] unverified` **Ancestor `.claude/settings.local.json`.**
   `~/repos/.claude/settings.local.json` holds allow rules. The docs load
   local settings from the git root, and `~/repos` isn't a git repo, so I
   think it never applies. Allow rules have no effect under skipped
   permissions anyway. A probe would add a deny rule there and check the
   tool list.
5. `[claude] unverified` **Workers launched as subagents.** All runs above
   were top-level sessions. A worker started through the Agent tool gets
   different context. Re-run the worker probe once testFramer-own.25 picks a
   launch method.

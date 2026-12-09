# Sandbox boundary for --dangerously-skip-permissions

Status: adopted 2026-11-25. VM by default, `--host` as fallback, pre-warm
before the day. Hardened and given a launch wrapper on 2026-11-26. Pre-warm
script, nix-ld, first-run settings and an 80 GB disk added the same day.
VS Code over Remote-SSH added 2026-11-29. Guest DNS fixed 2026-11-30.

## Recommendation

I think the rig should run inside the NixOS VM in `vm/` by default, with a
one-command fallback to the host. The VM stood up all three test SUTs. It was
about 1.4 times slower on cold runs and about the same on warm runs. It blocks
the host's loopback services and, since the hardening, the LAN. Host Docker
can do neither.

## How to run it

`framer` at the repo root runs `setup_framer.sh` in the VM, or on the host
with `--host`. Switching is one flag.

```
framer ~/repos/work github.com/owner/repo          # in the VM
framer --host ~/repos/work github.com/owner/repo   # on the host
framer ssh ~/repos/work                            # shell in the VM there
```

Other commands are `up`, `down`, `status`, `ports`, `login` and `code`.
Run `framer` with no arguments for the list.

- A VM working dir keeps its path relative to home.
- `~/repos/work` on the host means `~/repos/work` in the VM.
- A VM working dir outside your home is refused.
- SUT ports answer on the host at guest port + 10000.
- The guest firewall opens each port in `vm/ports`.
- Forwards bind 127.0.0.1 only. `framer ports` lists them.
- The guest ports are in `vm/ports`, one per line.
- Options after the SUT pass through to `setup_framer.sh`.

`setup_framer.sh` and the skills run unchanged in both places. The wrapper
needs one thing from `setup_framer.sh`: options it adds later must work
after the two positional arguments.

Run `prewarm.sh` once before the day, and again after a rig change. See
Pre-warm below.

## Getting the rig into the VM

The wrapper copies the rig into `~/testFramer` in the VM on every `up` and
every setup. It sends the files git tracks or would track, as they are on the
host disk, plus `.git`. Ignored files such as `vm/state` and the SSH key stay
behind. Each copy replaces the last, so deleted files go too.

A copy beats a clone here. Rehearsals change the rig between runs, and a clone
would carry only commits. The VM also has no GitHub key. Copying `.git` keeps
HEAD and `git status` the same as on the host.

A local SUT path goes in as a git bundle. The wrapper rebuilds it as a repo
at `~/.framer/suts/<name>` with every branch and tag. The import commit then
names that path, not the host path. Everything else in the working repo
matches.

## Claude Code login in the VM

`framer login` runs `claude auth login` in the VM over SSH. It prints a URL.
Frank opens it in the host browser, signs in, and pastes the code back. This
gives the VM its own session. No host token or credentials file goes into
the VM, so the host login isn't shared and can't be logged out by it.

- Verified: the flow reaches the paste prompt over SSH.
- Verified: `claude auth status --text` reports "Not logged in" before.
- [claude] unverified: the paste step and a working session after it.
- [claude] unverified: the login survives a reboot.

### First-run screens: none left before the skill

A `--go early` run in the VM now starts the entry skill with no screen
first. Before the changes it showed four screens.

| Screen | Before | After |
|---|---|---|
| Theme picker | shown | gone |
| Security notes | shown | gone |
| Trust this folder | shown | gone |
| Bypass Permissions warning | shown | gone |

Two settings in `vm/flake.nix` do it:

- `/etc/claude-code/managed-settings.json` sets `skipDangerousModePermissionPrompt`.
- A boot service sets `hasCompletedOnboarding` and `theme` in `~/.claude.json`.

The managed file is one nothing else in the VM writes, so plugin installs
can't drop the key. The boot service sets each key only when it's unset.

The probe drove `setup_framer.sh ... --go early` over `ssh -t` from a pty
script on the host, on Claude Code 2.1.330. With no login in the VM, it ran
Claude on a copy of the VM's config with a dummy API key that was already
approved. The skill was submitted right after the trust answer and failed
with "Invalid API key", as expected. A real login may add a screen of its
own. `testFramer-own.52` step 4 checks that.

`framer` pre-accepts the trust dialog for VM runs [frank]. Trust is keyed on
the git root, and a trusted parent folder doesn't count (Claude Code
permissions docs, read 2026-11-26). Before a VM `--go`, `framer` runs
`vm/trust.sh`, which sets `projects["<dir>"].hasTrustDialogAccepted` in the
VM's `~/.claude.json`. It waits for Claude's own lock on that file and
writes a temp file, then renames it. Setup never writes the file on the
host, since other sessions write it there.

A pty probe of the real `framer ... --go early` submitted the skill with no
dialog. The same launch without the pre-accept showed the dialog with "No,
exit" selected. The probe used a placeholder API key, so a run on the real
login is still to be seen (`testFramer-own.41`).

The credentials should land in `~/.claude/.credentials.json` on the VM disk.
That disk persists, so one login before the day should do. If it doesn't,
`claude setup-token` in the VM and a `CLAUDE_CODE_OAUTH_TOKEN` line in the
VM's `~/.profile` is the documented fallback. [claude] unverified.

## What else the wrapper sets up

- The host's git name and email, so commits match.
- The plugins enabled on the host, mirrored once per change.

Plugin installs need no login. They come from each marketplace's GitHub repo
over https. A plugin that fails is reported once, then skipped until the host
list changes. On 2026-11-26 `context7-plugin` failed this way. Its
marketplace no longer lists it, so a fresh host install would fail too.

The VM does not get the host's user-level `CLAUDE.md`, settings, hooks or
output style. Those can name host paths that don't exist in the VM. Bead
`testFramer-own.2` owns the call on user config. [claude]

## Measured on 2026-11-26

Host has 16 cores and 23 GB. The VM has 6 cores and 6 GB.

| Step | VM | Host |
|---|---|---|
| Build after a flake change | 28 s | |
| `framer up` from cold, to SSH | 12 to 19 s | |
| `framer up` with the VM already up | 0.8 s | |
| Guest reboot, to SSH | 25 s | |
| `framer down` | 3.3 s | |
| `setup_framer.sh`, octocat/Hello-World | 3.9 s | 2.3 s |
| `framer` setup end to end, Hello-World | 5.0 s | 2.7 s |
| `framer` setup end to end, spring-petclinic | 5.5 s | 2.9 s |
| First `devbox run` in a new working repo | 15.6 s | 0.5 s |
| Same, second time | 0.03 s | 0.03 s |

The cold boot range includes about 3 s of `nix build` evaluation. Inside
`setup_framer.sh` the gap is `bd init`, at 3.2 s in the VM and 1.8 s on the
host.

The rig copy was 66 MB, almost all of it untracked files under
`profiles/samples/csharp/tools/` that git doesn't ignore. It still took 0.25
to 0.5 s. Gzip made it 2.8 s, so the copy is uncompressed.

The first `devbox run` in the VM downloads nixpkgs and the base packages.
Pre-warm now does that before the day.

## Pre-warm

`prewarm.sh` fills the VM before the day, then proves the fill with the
network off. After it, every profile sample installed and passed its tests
from the caches alone. The only gap left is the Claude login. A first pass
took about 42 minutes, and a re-run with no sample changes about 5.

```
./prewarm.sh                    # every stage, then shut the VM down
./prewarm.sh --only java,scala  # limit devbox, samples and offline to these
./prewarm.sh --force            # run every check.sh again
./prewarm.sh --keep-up          # leave the VM running at the end
./prewarm.sh --sut github.com/owner/repo   # also fetch what one SUT needs
```

`--sut` adds the sut stage for a SUT named before the day
(testFramer-own.201). It clones the SUT in the VM and runs each build tool's
dependency step in a throwaway copy, as `sut_steps` in `lib/prewarm.sh` lists
them. It also pulls the images the SUT's CI and compose files name. The
offline stage then builds a fresh copy from the caches. For an sbt SUT, a
second step adds the scala profile's plugins from `vm/sut-extras/sbt/`, since
scoverage's compiler plugin is built per exact Scala version. A CI image
named through a variable is a gap to pull by hand. Only the sbt steps have
run against a real SUT.

It exits 1 when it finds a gap and lists each one last. The full log goes to
`vm/state/prewarm.log`, and each `check.sh` log to `~/.framer/prewarm/logs/`
in the VM.

### Stages, timed on 2026-11-26

| Stage | What it does | First pass | Re-run |
|---|---|---|---|
| login | `claude auth status`. It never signs in. | 0 s | 1 s |
| images | pulls the 24 images in `vm/images` | 153 s | 10 to 12 s |
| devbox | one devbox project per profile from its `devbox:` front matter, plus the template | 228 s | 20 to 38 s |
| sut | with `--sut`, a SUT's dependencies and CI images (added 2026-12-08). An sbt SUT of 48k lines took 157 s. | 157 s | not measured |
| samples | runs each sample's `check.sh` once | 1,905 s | 1 s when no sample changed |
| vscode | VS Code server for the host's commit, plus extensions (added 2026-11-29) | 13 s | 0.1 s |
| offline | network off, then installs and tests from the caches | 160 to 190 s | same |
| report | sizes of what's cached | 25 s | same |

Boot and shutdown add about 25 s. The first pass ran as two runs, because
the 40 GB disk filled during the Java check (see Other changes to the VM).
Its figure is the sum of the stages. The re-run took 449 s in all, 174 s of
it rerunning the LLM check, because another agent had changed that sample.

Each check's time in the VM, first run:

| Sample | Seconds | Unexpected |
|---|---|---|
| api | 124 | 0 |
| browser | 140 | 0 |
| chaos | 35 | 0 |
| csharp | 443 | 1 |
| data | 18 | 0 |
| java | 346 | 1 |
| js | 216 | 1 |
| llm | 208 | 0 |
| python | 105 | 0 |
| scala | 272 | 0 |

None of the three unexpected results is a cache problem. The csharp and
java scripts each run `python3` outside devbox to edit a copy, and the VM
has no `python3`. The js one is a host record that expects the host's
`node` once the nodejs package is gone. The VM has no host tools, so it
fails there, as `js.md` suspected.

### What it caches

| Where | Size |
|---|---|
| Nix store, VM layer | 22 GB |
| Docker images, 25 | 13.4 GB |
| `~/.nuget/packages` | 2.3 GB |
| `~/.cache/coursier` | 1.6 GB |
| `~/.cache/uv` | 926 MB |
| `~/.cache/yarn` | 859 MB |
| `~/.m2` | 432 MB |
| `~/.npm` | 309 MB |
| `~/.gradle` | 269 MB |
| `~/.cache/ms-playwright` | 266 MB |
| other caches, 7 | about 1 GB |

The VM's disk held 44 GB after the re-run, and the qcow2 file took 47 GB on
the host. The image list in `vm/images` is my guess at common tags, and it
costs 13.4 GB. Trim it if disk matters more than a cold pull. [claude]

### The network-off check

The offline stage loads an nftables table in the guest. It rejects new
outbound connections on the uplink, from the VM and from its containers.
SSH in keeps working, since its packets belong to a connection that came in.
The stage stops with a gap unless both cache.nixos.org and DNS fail first.
It lifts the block when it ends, and `tests/prewarm_vm.bats` checks both.

Then it starts the VS Code server headless and asks for its version. Then,
for each profile:

1. `devbox install` from a copy of its devbox project, in an empty directory.
2. In a copy of its sample, with only the files git tracks or would track:
   `devbox install`, then the install-from-cache commands from the
   profile's Pre-warm section, each followed by a test run.

All 11 profiles and the template passed on 2026-11-26. Each sample command
took 0.3 to 28 s with the network off. Examples:

- Python: `uv sync --locked --offline` then pytest, 5.2 s.
- Java: `mvn -B -o test`, 17 s, then `gradle --offline test`, 28 s.
- Java's and C#'s suites each start a Testcontainers PostgreSQL from the pulled images.
- Scala: offline sbt test, 14 s, then offline Mill test, 18 s.
- C#: `dotnet restore --source ~/.nuget/packages` then test, 23 s.

A profile project used `devbox run -- true` at first. Python's failed even
with the network on, because devbox's poetry plugin needs a
`pyproject.toml`. `devbox install` replaced it.

### What a re-run fetches

- Image pulls fetch only changed layers.
- Devbox projects resolve each `@latest` again.
- Store paths already on disk aren't fetched.
- A `check.sh` reruns when its sample's files change.
- A `check.sh` that stopped early reruns.

Each devbox project starts over on every run, which is what makes an
`@latest` resolve again. A sample's files are the ones git tracks or would
track, hashed. Build servers (Gradle, Mill, sbt, Kotlin, MSBuild nodes and
the C# compiler) are stopped after each check. Stopping them freed 0.1 to
0.8 GB of the VM's memory each time.

### Gaps that remain

1. The Claude login needs a person at a browser: `framer login`.
2. `devbox add` on the day still needs the network to resolve a version.
3. An `@latest` that moves after pre-warm downloads on the day.
4. The VM runs devbox 0.22.0 from nixpkgs. Profile records name 0.17.2.

## Editing in VS Code: Remote-SSH, no shared folder

Frank edits a VM working repo from VS Code on the host over Remote-SSH
[frank]. The VS Code server, extensions, language servers, terminals and
tasks run in the VM. Nothing from the VM's disk is mounted on the host, so
untrusted SUT files can't reach host tools. `framer code [dir]` opens it.
The manual's section 8 has the steps and the GUI check.

### SSH settings: a file of their own plus one Include line

`framer code` writes `~/.ssh/framer_config` each run. It defines host
`framer-vm` with the settings `vm_ssh_opts` uses: port 2222, the rig's key,
`IdentitiesOnly`, no agent, no X11, no host key records. `~/.ssh/config`
needs `Include ~/.ssh/framer_config` at its top. A missing file is created
with that one line. An existing one is never edited. framer prints the line
and exits 1.

I chose this over VS Code's `remote.SSH.configFile` setting for two reasons.
That setting replaces `~/.ssh/config` for every Remote-SSH host, not only the
VM, and it would mean writing VS Code's settings file. An Include at the top
also wins over a later `Host *`, since ssh takes the first value it finds.
`ssh framer-vm` through the real `~/.ssh/config` reached the VM on
2026-11-29. [claude]

One gap remains. `RemoteForward` adds up rather than taking the first value,
so a future `Host *` with one would forward into the VM too.
`ClearAllForwardings` would stop it, but it also clears the forward VS Code
connects through.

### Remote-SSH on the host

`code --install-extension ms-vscode-remote.remote-ssh` installed 0.124.0 on
2026-11-29, with Remote - SSH: Editing 0.87.0 and Remote Explorer 0.5.0. VS
Code 1.119.0 is from nixpkgs, but its extensions live in a writable
`~/.vscode/extensions` with no home-manager, so the command works.

### The server in the VM

Remote-SSH 0.124 bootstraps with the VS Code CLI, then has the CLI start the
server. Its installer script and the CLI's log name both paths:

- CLI: `~/.vscode-server/code-<commit>`, from `cli-alpine-x64`.
- Server: `~/.vscode-server/cli/servers/Stable-<commit>/server`, from `server-linux-x64`.

Both download from `update.code.visualstudio.com/commit:<commit>/<artifact>/stable`.
The pre-warm `vscode` stage fetches them for the host's commit (1.7 s and
3.1 s), then installs the extensions in `vm/vscode-extensions` (8.3 s for
`ms-python.python`, which brings Pylance, debugpy and Python Environments). A
re-run fetches nothing.

The server's `node` is a generic Linux binary, so it needs nix-ld. With
nix-ld on, `code-server --version` printed the commit.

With the network blocked by pre-warm's nftables table:

- The server started headless and answered `/version` in 0.2 s.
- A probe drove the CLI the way Remote-SSH does, with challenge then `serve`.
- The CLI started the pre-placed server in 86 ms, with no download.

The probe was a throwaway script and isn't in the rig. It used the server's
own `vsda` module for the challenge and the RPC names from Remote-SSH's code.
Pre-warm's offline stage runs the headless check, and
`tests/prewarm_vm.bats` runs it against the real VM.

If the server is missing, Remote-SSH downloads it in the VM, then falls back
to downloading on the host and copying it over (`remote.SSH.localServerDownload`
is `auto`). A host VS Code update changes the commit, so pre-warm has to run
again after one. `framer code` warns when the VM lacks the host's server.

### Language servers

Pylance won't start outside VS Code. Run by hand on 2026-11-29, it printed its
license terms and exited. Jedi's server from the Python extension started
with `~/repos/test-procrastinate/.venv/bin/python` and resolved `procrastinate`
to `sut/procrastinate/__init__.py`. That venv is devbox's, at the working repo
root, where the Python extension looks first. Pylance in a real window is
Frank's GUI check.

### Workspace trust

A SUT's `.vscode/` sits in `sut/`, and VS Code reads `.vscode/` only at the
folder it opens. Frank opens the working repo root. Even in a trusted
folder, tasks run in the VM. VS Code 1.119's defaults, read from its bundle:

- `task.allowAutomaticTasks` is `off`, application scope, restricted.
- A trusted folder with a run-on-open task then shows an allow prompt.
- Restricted Mode turns off tasks, debugging and most source control.

A canary folder, `~/trust-canary` in the VM, holds a run-on-open task. The
manual's GUI check opens it untrusted, then trusted with automatic tasks
refused. [claude] unverified until Frank runs it.

### What the window lets through

The VS Code window is a channel from the VM to the host. Anything in the VM
can write `~/.vscode-server/extensions`, and those extensions run when a
window connects. I think such an extension can read the host clipboard,
open URLs and ask for sign-ins after a prompt, and forward VM ports to host
127.0.0.1. Workspace trust doesn't cover extensions already installed. This
is much narrower than a shared folder, where host tools would open SUT
files. Turning off `remote.autoForwardPorts` and closing VM windows when not
reading code narrows it more. [claude]

## Hardening results

### Writable Nix store on disk: done

`virtualisation.writableStoreUseTmpfs = false` puts the store's writable
layer on the VM disk. A `devbox add figlet` package landed in
`/nix/.rw-store/upper`. After a guest reboot it was still valid in the Nix
database and ran in 0.4 s with no download. The host store had no figlet, so
it came from the VM's own layer.

### nix-ld: on, to match the host

The VM runs nix-ld with the default libraries, the same set the host has.
Without it, three binaries that SUT tools download wouldn't start.

| Binary | Without nix-ld | With nix-ld |
|---|---|---|
| Mill's native launcher, `./mill` 1.1.8 | exit 127, NixOS stub-ld refused it | `Mill Build Tool version 1.1.8` |
| Zulu JDK that Mill downloads | Mill daemon died at startup | `openjdk version "25.0.3"` |
| Node inside the Playwright 1.63.0 wheel | exit 127, stub-ld refused it | `v24.21.0` |

The workarounds were `PLAYWRIGHT_NODEJS_PATH` and `//| mill-jvm-version:
system`. The second edits the SUT, so it would cost a call from Frank on the
clock. Gradle's toolchain downloads and npm packages with prebuilt binaries
hit the same wall, so I think one switch beats a workaround per tool.
`PLAYWRIGHT_NODEJS_PATH` stays in `browser.md`, since it does no harm.

The browser sample's `check.sh` then ran in the VM with 0 unexpected, the
`env -u PLAYWRIGHT_NODEJS_PATH` records included. Checked 2026-11-26.

### LAN blocking: done without root

The launcher runs QEMU and passt inside a user and network namespace made by
pasta. Before QEMU starts, it loads nftables rules into that namespace. The
rules reject TCP and UDP to private, shared and link-local ranges. Guest DNS
goes through a fixed address, covered in the next section. The guest can't touch the rules,
because they live in the host kernel. Neither sudo nor a host config change
was needed.

Checked from inside the VM:

- Router 10.0.0.1 ports 53, 80, 443: refused.
- 10.0.2.2 and the router on 11434, 8384: closed.
- GitHub 200, Docker Hub 401, DNS working.

The guest takes the host's own addresses, and both passt and pasta run with
`--no-map-gw`. No guest address leads to the host. A pasta namespace without
the rules reached the router on 80 and 443, so the rules do the blocking.

Checked from the host:

- 10.0.0.127:2222, the LAN side: closed.
- 127.0.0.1:2222: open.

`tests/framer_vm.bats` checks the gateway again on each run. The rule text
comes from `vm/lan-block.sh`, which `tests/framer_lan.bats` covers.

Known limits of the block:

- ICMP to the LAN still passes.
- Unprivileged user namespaces must stay enabled.

### Guest DNS: one fixed address, sent on to the host's resolver

The guest's only name server is 192.0.2.53, an address no network uses. A
dnat rule in the LAN block's namespace sends it to the host's current
resolver. The filter lets port 53 through only for traffic first sent to
192.0.2.53. A LAN resolver works that way, but the guest still can't reach
it, or anything else on the LAN, by its own address. Fixed 2026-11-30,
`testFramer-own.89`.

The bug: the guest took the host's resolver over DHCP at boot, and the rules
allowed that one address. The VM booted on 2026-11-29 on a network whose
resolver was 192.168.1.1. The host then moved to a network with resolver
75.75.75.75 and gateway 10.0.0.1. The guest kept asking 192.168.1.1, which
no longer existed, so Claude in the VM couldn't reach the API. Public
resolvers still answered.

The launcher now rereads the host's resolver every 2 s and reloads the rules
when it changes. The guest keeps 192.0.2.53 throughout, so it needs no new
lease. The resolver is the first IPv4 name server off loopback in
`/etc/resolv.conf`. When that file names only a loopback stub, the launcher
tries `/run/systemd/resolve/resolv.conf`, where systemd-resolved lists its
upstreams. With neither, it uses 1.1.1.1 and prints a warning to the console
log.

I chose the host's resolver over fixed public resolvers in the guest. Some
venue networks block outbound DNS to anything but their own resolver, and a
captive portal answers only through it. The host's resolver works wherever
the host's own lookups work. Fixed public resolvers would fail on such a
network with no fallback that keeps the LAN closed. [claude]

pasta's and passt's own `--dns-forward` read the host's resolver once at
start, so they'd go stale the same way. That's why the rules do the mapping.

Checked on 2026-11-30 in a pasta namespace built like the launcher's, with
the router 10.0.0.1 named as the resolver:

| Probe | Result |
|---|---|
| `dig @192.0.2.53 api.anthropic.com`, UDP and TCP | answered |
| `dig @10.0.0.1`, UDP and TCP | refused |
| `dig @1.1.1.1` | answered |
| router port 80 | refused |
| `https://github.com/` | 200 |

The same namespace started with a stale resolver, 192.168.77.1, and lookups
timed out. The file then changed to 10.0.0.1. Within 4 s the rules followed
and lookups answered.

After a VM restart the same day, from inside the guest:

- `/etc/resolv.conf` named 192.0.2.53 first.
- `getent hosts api.anthropic.com` answered.
- `https://api.anthropic.com/` gave 404, GitHub 200.
- `claude -p "say ok"` answered `ok`.
- Router 10.0.0.1 ports 53 and 80: refused.

The guest still gets the host's IPv6 resolvers from passt after 192.0.2.53.
passt's `--dns` replaces resolv.conf per address family, and no v6 address
was given. glibc tries 192.0.2.53 first, so they only matter when it fails.
A LAN IPv6 resolver is rejected by the rules. `testFramer-own.90` tracks it.

If user namespaces are ever turned off, the fallback needs root on the host.
Run passt as its own user from a system service, point QEMU at its socket,
and match that user in a host rule. A sketch for the NixOS host config,
[claude] untested:

```nix
users.users.framer-net = { isSystemUser = true; group = "framer-net"; };
users.groups.framer-net = { };
networking.nftables.enable = true;
networking.nftables.tables.framer-lan = {
  family = "inet";
  content = ''
    chain out {
      type filter hook output priority filter; policy accept;
      meta skuid != "framer-net" accept
      meta l4proto { tcp, udp } th dport 53 accept
      meta l4proto { tcp, udp } ip daddr { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 } reject
      meta l4proto { tcp, udp } ip6 daddr { fc00::/7, fe80::/10 } reject
    }
  '';
};
```

That route also needs a passt service and a QEMU `-netdev stream` change in
`vm/flake.nix`. I haven't written either.

### RAM: known limit, still 6 GB

No rehearsal has run yet, so there are no rehearsal peaks to size from. The
spike's SUTs peaked at 170 to 570 MB of container memory, and the VM never
dropped below 3.7 GB available. After the fixture runs here the VM used
583 MB. The host had 8 to 10 GB available during this work.

To change it, edit `memorySize` in `vm/flake.nix` and run `framer down` then
`framer up`. The rebuild takes about 30 s. Re-size after rehearsal 1
(`testFramer-own.30`).

QEMU now has a balloon device with free page reporting, so pages the guest
frees go back to the host. It returns less than I hoped. During pre-warm
QEMU's RSS on the host reached 6.2 GB. Dropping the guest's page cache freed
3.3 GB inside the VM, but RSS fell only 0.7 GB, to 5.5 GB. I suspect the
freed cache pages were too scattered to form the 2 MB blocks it reports.
Memory a process frees in one piece, such as a stopped Gradle daemon, should
come back whole, [claude] unverified. Pre-warm stops build servers after
each check for that reason.

### Other changes to the VM

- `beads` from nixpkgs, 1.3.4. The host has 1.3.0.
- SSH-style GitHub URLs fetch over https.
- Terminfo for kitty, ghostty and similar terminals.
- 15 SUT ports forwarded, up from 6.
- nix-ld, see above.
- Claude Code first-run settings, see the login section.
- `nftables`, for pre-warm's network-off check.
- An 80 GB disk, up from 40 GB.
- Guest firewall opens the `vm/ports` list (2026-11-30).

Before that change the guest firewall dropped every forwarded port but 22.
A SUT page or the doc viewer on 8888 never reached the host. A hand-added
nft rule worked until the next reboot.

Pre-warm filled the 40 GB disk before its checks were done. At that point
the VM's Nix store layer held 19 GB, Docker 13.4 GB and the package caches
5.5 GB. The launcher now grows an older, smaller image to `diskSize` before
boot, and `autoResize` grows the guest's filesystem to match. The existing
image went from 40 to 80 GB that way on 2026-11-26, with its contents kept.
The qcow2 file only takes the space the guest has written.

The https rewrite covers a SUT given as `git@github.com:...` and its
submodules. `tests/framer_vm.bats` clones octocat/Hello-World that way.

## Why a boundary at all

Host Docker runs as root and Frank is in the `docker` group. Any SUT script
running as Frank can therefore get root on the laptop. Skipped permissions
let agents run SUT install scripts and act on SUT docs without a prompt. A
separate Linux user doesn't fix this unless it also gets rootless Docker.

## Spike results, 2026-11-25

Same script (`vm/standup.sh`) in both places. Seconds until the SUT's page
answered with its own content.

| SUT | Kind | VM cold | Host cold | VM warm | Host warm |
|---|---|---|---|---|---|
| example-voting-app | 5 services, compose build | 49 | 32 | 13 | 10 |
| full-stack-fastapi-template | backend, Postgres, Traefik | 92 to 105 | 72 | not run | not run |
| spring-petclinic | devbox JDK 21, Maven | about 80 * | 58 | 15 | 14 |

\* The first VM petclinic run failed at 81 seconds for a reason that also
applies on the host (see F13 below). Its Maven downloads were done by then.

The VM had 6 cores and the host has 16. I suspect that and the network path
explain most of the cold gap, but I didn't measure them apart.

Boundary checks from the spike:

- Default QEMU networking let `10.0.2.2` reach host loopback services.
- passt with `--no-map-gw` blocks that.
- The guest sees the host Nix store read only.
- It also sees `vm/state/tmp`, which is empty.

## Rig lessons found by the spike

These hold in both places, so they go into the rig either way.

- **F13. Keep devbox out of the SUT tree.** Inside it, petclinic's NoHttp
  check scanned `.devbox/` man pages and failed the build. Run devbox with
  `-c <working dir>`.
- **F14. Read the dev docs before trusting compose.** The current FastAPI
  template runs its frontend with Bun outside compose (`development.md`).
- **F15. A 200 isn't proof the SUT is up.** A leftover Adminer container on
  8080 answered for petclinic. Check the port is free first, and match the
  page content.

## Open items

1. Re-size RAM after rehearsal 1.
2. A SUT whose build expects the git root (`testFramer-own.37`).
3. Run `prewarm.sh` again after any change to a profile sample.

## Files

- `framer`: the wrapper.
- `lib/vm.sh`: VM control the wrapper sources.
- `vm/flake.nix`: the VM and its launcher.
- `vm/launch.sh`: pasta namespace, rules, then QEMU.
- `vm/lan-block.sh`: prints the nftables rules, guest DNS included.
- `vm/trust.sh`: pre-accepts the trust dialog for a VM working dir.
- `vm/vscode-extensions`: VS Code extensions pre-warm installs in the VM.
- `vm/ports`: guest ports to forward.
- `vm/images`: Docker images pre-warm pulls.
- `vm/state/`: disk image, console log, pid file, `prewarm.log`.
- `prewarm.sh`: fills the VM's caches, host side.
- `lib/prewarm.sh`: the pre-warm stages, run inside the VM.

Run the wrapper rather than the bare `run-framer-vm` script. That script
binds its forwards on every host address and skips the LAN block.

## Host side effects

From the spike: base images in host Docker, petclinic's Maven dependencies in
`~/.m2`, and JDK 21 and passt in the host Nix store. From the hardening: a
6.8 MB `busybox:1.37` image in host Docker, used by `tests/framer_vm.bats`.
The spike's 21 GB disk image sits at `vm/state/framer.qcow2.spike`. None of
it is needed now.

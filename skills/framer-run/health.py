"""Health checks that raise and clear blocks (testFramer-6w8.6).

usage: health.py check <root>

The desk runs this every 30 s. Each check owns one kind of block, raises
it through blocks.py while its cause holds and clears it once the cause is
gone. It prints one line a change, "raised <id> <kind>" or "cleared <id>",
and nothing when nothing changed. A check that fails says so on stderr,
and the rest still run. It always exits 0 after a check.

Checks, each with its threshold from the environment:
- session: logs/session.pid names a pid that isn't a live stream-json
  session (framer.sh session).
- api-error: the session log's last FRAMER_HEALTH_LOG_LINES lines (40),
  after its last session-start line, end on a rate limit, overload or auth
  error.
- stale-status: progress.json says build and hasn't changed in
  FRAMER_HEALTH_STALE_MIN minutes (10).
- dead-job: a framer.sh job's logs/jobs/<name>.pid names a pid that's gone,
  or alive without the exact field rig-job:<name> on its command line, with
  no <name>.rc and no <name>.stopped. Also measures --run's checked
  decisions run, gone with no checked.json newer than its start.
- silent-worker: a claimed bead's worktree, wt/<id>, has no change in
  FRAMER_HEALTH_SILENT_MIN minutes (20).
- disk-full: the run's filesystem is over FRAMER_HEALTH_DISK_PCT percent
  full (90).
- needs-frank: each blocked bead labelled needs-frank shows as a block with
  its question, source bead:<id>, which the page answers with answer or drop.
- watch: the measure watch (watch.py, testFramer-6w8.24), when watch.due
  says a merge landed, an input changed or a fault waits. A dead
  mutinc-wrap, trace-wrap or watch-* job is the watch's, so dead-job
  leaves it alone.
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import blocks  # noqa: E402

FRAMER_SH = os.path.join(HERE, "framer.sh")


def env_num(name, default):
    try:
        return float(os.environ.get(name, "") or default)
    except ValueError:
        return float(default)


def cmdline(pid):
    """The pid's command line fields, or None when it isn't running."""
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            raw = f.read()
    except (OSError, ValueError):
        return None
    if not raw:
        return None
    return [a.decode("utf-8", "replace") for a in raw.rstrip(b"\0").split(b"\0")]


def read_pid(path):
    try:
        return int(open(path).read().strip())
    except (OSError, ValueError):
        return None


def mtime(path):
    try:
        return os.path.getmtime(path)
    except OSError:
        return None


class Check:
    """Raise and clear blocks for one pass, and print what changed."""

    def __init__(self, root):
        self.root = root
        self.fr = os.path.join(root, ".framer")
        self.logs = os.path.join(self.fr, "logs")

    def up(self, kind, source, text, options=None, retry=None):
        bid, what = blocks.raise_block(self.root, kind, text, options, source, retry)
        if what == "raised":
            print("raised %s %s" % (bid, kind))

    def down(self, kind, source):
        for bid in blocks.clear(self.root, kind=kind, source=source):
            print("cleared %s" % bid)

    def unopened(self, kind, keep):
        """Clear each block of kind whose source isn't in keep."""
        for r in blocks.read_rows(self.root):
            if r["kind"] == kind and r["state"] != "cleared" and r["source"] not in keep:
                self.down(kind, r["source"])

    def bd(self, *args):
        """bd's JSON list, or None when bd can't answer."""
        if not os.path.isdir(os.path.join(self.root, ".beads")):
            return None
        try:
            p = subprocess.run(["bd"] + list(args) + ["--limit", "0", "--json"], cwd=self.root,
                               stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
            if p.returncode != 0:
                return None
            out = json.loads(p.stdout or "[]")
            return out if isinstance(out, list) else None
        except (OSError, ValueError, subprocess.TimeoutExpired):
            return None

    # ---- the checks ----

    def session(self):
        pf = os.path.join(self.logs, "session.pid")
        pid = read_pid(pf)
        if not os.path.exists(pf):
            self.down("session", "session")
            return
        args = cmdline(pid) if pid else None
        if args and any("stream-json" in a for a in args):
            self.down("session", "session")
            return
        # A session that's starting is still session.sh's shell for a moment.
        if args and time.time() - (mtime(pf) or 0) < 15:
            return
        self.up("session", "session", "The run's session stopped (pid %s). Restart brings it back at the stage it reached."
                % (pid or "unknown"), ["restart", "skip"])

    def api(self):
        n = int(env_num("FRAMER_HEALTH_LOG_LINES", 40))
        try:
            with open(os.path.join(self.logs, "session.jsonl"), encoding="utf-8", errors="replace") as f:
                lines = f.readlines()[-n:]
        except OSError:
            lines = []
        found = None
        for line in reversed(lines):
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            if not isinstance(ev, dict):
                continue
            t = ev.get("type")
            if t == "framer" and ev.get("subtype") == "session-start":
                break
            what, text = api_error(ev)
            if what:
                found = (what, text)
                break
            if t in ("result", "assistant"):
                break
        if not found:
            self.down("api-error", "session-log")
            return
        self.up("api-error", "session-log", "The run's session hit %s: %s" % (found[0], blocks.flat(found[1], 200)),
                ["restart", "skip"])

    def stale(self):
        limit = env_num("FRAMER_HEALTH_STALE_MIN", 10)
        try:
            prog = json.load(open(os.path.join(self.fr, "progress.json"), encoding="utf-8"))
            step, updated = prog.get("step"), float(prog.get("updated"))
        except (OSError, ValueError, TypeError, AttributeError):
            step, updated = None, None
        mins = (time.time() - updated) / 60 if updated else 0
        if step == "build" and mins > limit:
            self.up("stale-status", "status", "No status update for %d min during the build. The session may be stuck. "
                    "Restart resumes it." % mins, ["restart", "skip"])
        else:
            self.down("stale-status", "status")

    def jobs(self):
        dead = set()
        for name in dead_jobs(self.logs):
            # The measure watch restarts its own once, then blocks.
            if watched_job(name):
                continue
            dead.add("job:" + name)
            retry = " ".join(shlex.quote(a) for a in ["bash", FRAMER_SH, "job", "start", name, "--again"])
            self.up("dead-job", "job:" + name, "The background job %s stopped with no result. Retry runs it again." % name,
                    retry=retry)
        # measures --run's own pid and result (framer.sh cmd_measures).
        ck = os.path.join(self.fr, "checked")
        pid = read_pid(os.path.join(ck, "run.pid"))
        if pid and cmdline(pid) is None:
            res, start = mtime(os.path.join(ck, "checked.json")), mtime(os.path.join(ck, "run.started"))
            if res is None or (start is not None and res < start):
                dead.add("measures-run")
                retry = " ".join(shlex.quote(a) for a in ["bash", FRAMER_SH, "measures", "--run"])
                self.up("dead-job", "measures-run", "The checked decisions run stopped with no result. Retry runs it again.",
                        retry=retry)
        self.unopened("dead-job", dead)

    def workers(self):
        beads = self.bd("list", "--status", "in_progress", "--label-any", "capability,test")
        if beads is None:
            return
        limit = env_num("FRAMER_HEALTH_SILENT_MIN", 20)
        silent = set()
        for b in beads:
            bid = b.get("id") if isinstance(b, dict) else None
            if not isinstance(bid, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,119}", bid):
                continue
            if "awaiting-read" in (b.get("labels") or []):
                continue
            wt = os.path.join(self.fr, "wt", bid)
            if not os.path.isdir(wt):
                continue
            mins = (time.time() - last_change(wt)) / 60
            if mins > limit:
                silent.add("worker:" + bid)
                self.up("silent-worker", "worker:" + bid, "The worker on %s hasn't changed a file in %d min." % (bid, mins))
        self.unopened("silent-worker", silent)

    def disk(self):
        try:
            u = shutil.disk_usage(self.fr)
        except OSError:
            return
        pct = 100.0 * u.used / ((u.used + u.free) or 1)
        if pct > env_num("FRAMER_HEALTH_DISK_PCT", 90):
            self.up("disk-full", "disk", "The disk holding the run is %d%% full, %.1f GB free." % (pct, u.free / 1e9))
        else:
            self.down("disk-full", "disk")

    def questions(self):
        beads = self.bd("list", "--label", "needs-frank")
        if beads is None:
            return
        keep = set()
        for b in beads:
            # Only a blocked bead waits on an answer, and the desk answers
            # only that. A bead wrap deferred asks nothing (testFramer-6w8.23).
            if not isinstance(b, dict) or b.get("status") != "blocked":
                continue
            bid = b.get("id")
            if not isinstance(bid, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,119}", bid):
                continue
            notes = [x for x in str(b.get("notes") or "").split("\n") if x.strip()]
            q = notes[-1].strip() if notes else (b.get("title") or "a question")
            keep.add("bead:" + bid)
            self.up("needs-frank", "bead:" + bid, "%s asks: %s" % (bid, blocks.flat(str(q), 300)), ["answer", "drop"])
        self.unopened("needs-frank", keep)

    def watch(self):
        import watch  # watch.py imports this module, so it loads here
        if watch.due(self.root):
            watch.check(self.root)


# Measure jobs the watch (watch.py) owns, besides its own watch-* repairs.
WATCHED_JOBS = ("mutinc-wrap", "trace-wrap")


def watched_job(name):
    return name in WATCHED_JOBS or name.startswith("watch-")


def dead_jobs(logs):
    """Each framer.sh job whose pid file names a pid that's gone, or alive without
    the field rig-job:<name> on its command line, with no exit code and no stop."""
    jd = os.path.join(logs, "jobs")
    try:
        names = sorted(f[:-4] for f in os.listdir(jd) if f.endswith(".pid"))
    except OSError:
        names = []
    out = []
    for name in names:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,79}", name):
            continue
        base = os.path.join(jd, name)
        if os.path.exists(base + ".rc") or os.path.exists(base + ".stopped"):
            continue
        pid = read_pid(base + ".pid")
        args = cmdline(pid) if pid else None
        if args and ("rig-job:" + name) in args:
            continue
        out.append(name)
    return out


def api_error(ev):
    """(what, text) when a session log event is a rate limit, overload or auth error, else (None, None)."""
    t = ev.get("type")
    text = ""
    if t == "result" and ev.get("is_error"):
        text = str(ev.get("result") or ev.get("subtype") or "")
    elif t == "assistant" and ev.get("error"):
        msg = ev.get("message") if isinstance(ev.get("message"), dict) else {}
        parts = [c.get("text", "") for c in msg.get("content") or [] if isinstance(c, dict)]
        text = "%s %s" % (ev.get("error"), " ".join(parts))
    elif t == "system" and re.search(r"error|retry", str(ev.get("subtype") or "")):
        text = "%s %s" % (ev.get("subtype"), json.dumps(ev.get("error") or ev.get("message") or ""))
    if not text:
        return None, None
    low = text.lower()
    if re.search(r"rate.?limit|usage limit|too many requests|\b429\b", low):
        return "a rate limit", text
    if re.search(r"overload|\b529\b|\b503\b", low):
        return "an overload", text
    if re.search(r"auth|\b401\b|\b403\b|api key|/login|oauth|credit balance", low):
        return "an auth error", text
    return None, None


def last_change(wt):
    """The newest of the worktree's own mtime, its HEAD commit and each file git status lists."""
    times = [mtime(wt) or 0]
    try:
        p = subprocess.run(["git", "-C", wt, "log", "-1", "--format=%ct"], capture_output=True, text=True, timeout=30)
        if p.returncode == 0 and p.stdout.strip().isdigit():
            times.append(int(p.stdout.strip()))
        p = subprocess.run(["git", "-C", wt, "status", "--porcelain", "-z", "--untracked-files=all"],
                           capture_output=True, text=True, timeout=30)
        for entry in p.stdout.split("\0"):
            if len(entry) > 3:
                t = mtime(os.path.join(wt, entry[3:]))
                if t:
                    times.append(t)
    except (OSError, subprocess.TimeoutExpired):
        pass
    return max(times)


def main(argv):
    if len(argv) != 2 or argv[0] != "check":
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    root = os.path.abspath(argv[1])
    if not os.path.isdir(os.path.join(root, ".framer")):
        print("health.py: no .framer under %s" % root, file=sys.stderr)
        return 2
    c = Check(root)
    for name in ("session", "api", "stale", "jobs", "workers", "disk", "questions", "watch"):
        try:
            getattr(c, name)()
        except Exception as e:  # one broken check never stops the rest
            print("health.py: %s check failed: %s" % (name, e), file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

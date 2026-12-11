#!/usr/bin/env python3
"""The run's desk (testFramer-6w8.1): page commands get handled while the
orchestrator is busy.

usage: desk.py run <root>
       desk.py route <root> <target> <command...>

run is the loop. framer.sh desk start starts it detached, one per run, its
pid in .framer/logs/desk.pid. Every FRAMER_DESK_POLL seconds (default 2) it
reads the new lines of .framer/inbox.tsv, which viewer-serve.py appends as
"<id> TAB <time> TAB <target> TAB <command>". It routes each line, then
takes it: under logs/inbox.lock, which framer.sh's inbox_take holds too, it
checks the line has no state in inbox-state.tsv and appends the route as
its state. Then it acts on the route:

- apply: the mechanical words. It runs the lines the orchestrator ran
  (framer-run's SKILL.md, Frank's page), replies with framer.sh inbox
  done and logs an applied event with framer.sh event (testFramer-6w8.3).
  handback starts framer.sh handback start, a job (testFramer-6w8.16).
- steward: say, edit and rework on a merged bead go to steward.py submit,
  which replies itself, and a steward event logs the hand-off. Without
  steward.py, edit and rework stay the orchestrator's, and say gets a
  reply that no one takes it.
- queued: the rest is the orchestrator's. A queued event carries the line
  as "inbox <id> <target> <command>", and framer.sh events wait wakes the
  orchestrator on it.

logs/desk.offset holds how many inbox lines it has read, so a restart
reads on after them. A line whose last state is apply when the desk starts
was cut off mid-apply, so it gets a reply that says so, never a second
apply. A queued line with no queued event gets its event then. Every FRAMER_DESK_HEALTH seconds (default 30) it runs health.py
check when that file exists. It shells out to steward.py, blocks.py and
health.py and never imports them. It ends when its pid file names another
process or the run's .framer is gone.

route prints the route a command would take, and the handler for apply.
"""
import fcntl
import json
import os
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMER_SH = os.path.join(HERE, "framer.sh")

# The words the desk applies whatever their target. pick: answers and the
# needs-frank answer and drop are decided by target below.
APPLY_WORDS = {"go", "hold", "resume", "cap", "extend", "propose", "stop", "handback"}
# framer-gate's words. On the bead under read they're the orchestrator's.
GATE_WORDS = {"accept", "rework", "drop", "diff", "lines", "ask"}
# Handlers that only reply, so the status line needs no refresh after them.
QUIET = {"say-back", "noquestion", "missing"}


def now_hms():
    return time.strftime("%H:%M:%S")


def first_line(*texts):
    for t in texts:
        for line in (t or "").splitlines():
            if line.strip():
                return line.strip()
    return ""


class Desk:
    def __init__(self, root):
        self.root = os.path.abspath(root)
        self.fr = os.path.join(self.root, ".framer")
        self.logs = os.path.join(self.fr, "logs")
        self.inbox = os.path.join(self.fr, "inbox.tsv")
        self.state = os.path.join(self.fr, "inbox-state.tsv")
        self.pidf = os.path.join(self.logs, "desk.pid")
        self.offf = os.path.join(self.logs, "desk.offset")
        self.stopping = False
        self.health = None

    # ---- shell ----

    def sh(self, args, stdin=None, timeout=120):
        """(exit code, stdout, stderr) of args run in the root. A timeout is 124."""
        try:
            r = subprocess.run(args, cwd=self.root, input=stdin, capture_output=True, text=True,
                               stdin=None if stdin is not None else subprocess.DEVNULL, timeout=timeout)
            return r.returncode, r.stdout, r.stderr
        except subprocess.TimeoutExpired:
            return 124, "", "timed out after %d s" % timeout
        except OSError as e:
            return 127, "", str(e)

    def fr_sh(self, *args, stdin=None, timeout=120):
        return self.sh(["bash", FRAMER_SH, *args], stdin=stdin, timeout=timeout)

    def has(self, name):
        return os.path.isfile(os.path.join(HERE, name))

    def log(self, msg):
        print("%s %s" % (now_hms(), msg), flush=True)

    # ---- files ----

    def lines(self):
        """The inbox's lines as (id, time, target, command)."""
        out = []
        try:
            with open(self.inbox, encoding="utf-8", errors="replace") as f:
                for raw in f:
                    p = raw.rstrip("\n").split("\t", 3)
                    out.append(tuple(p) if len(p) == 4 and p[0] else None)
        except FileNotFoundError:
            pass
        return out

    def states(self):
        """The last state of each inbox id."""
        out = {}
        try:
            with open(self.state, encoding="utf-8", errors="replace") as f:
                for raw in f:
                    p = raw.rstrip("\n").split("\t")
                    if len(p) >= 2 and p[0]:
                        out[p[0]] = p[1]
        except FileNotFoundError:
            pass
        return out

    def mark(self, cid, state):
        with open(self.state, "a", encoding="utf-8") as f:
            f.write("%s\t%s\t%s\t\n" % (cid, state, now_hms()))

    def take(self, cid, route):
        """Append route as cid's state unless it has one. True when this desk took it."""
        os.makedirs(self.logs, exist_ok=True)
        with open(os.path.join(self.logs, "inbox.lock"), "a") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            if cid in self.states():
                return False
            self.mark(cid, route)
            return True

    def offset(self):
        try:
            with open(self.offf) as f:
                return max(0, int(f.read().strip() or 0))
        except (OSError, ValueError):
            return 0

    def set_offset(self, n):
        tmp = self.offf + ".tmp"
        with open(tmp, "w") as f:
            f.write("%d\n" % n)
        os.replace(tmp, self.offf)

    def picks_block(self, key):
        """The fields of picks.md's "## key" block, first line of each, or None."""
        try:
            with open(os.path.join(self.fr, "picks.md"), encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            return None
        fields, on = None, False
        for line in text.split("\n"):
            if line.startswith("## "):
                if on:
                    break
                on = line[3:].split()[:1] == [key]
                if on:
                    fields = {}
                continue
            if on and ":" in line:
                k, v = line.split(":", 1)
                if k and " " not in k and k not in fields:
                    fields[k] = v.strip()
        return fields

    def bead(self, bid):
        """(status, labels) of a bead, or None when bd can't say."""
        rc, out, _ = self.sh(["bd", "show", bid, "--json"], timeout=60)
        if rc != 0:
            return None
        try:
            b = json.loads(out)[0]
            return b.get("status") or "", b.get("labels") or []
        except (ValueError, IndexError, KeyError, TypeError, AttributeError):
            return None

    def answer_check(self, target, bid):
        """(True, line) when the target names the bead under read, else (False, the refusal)."""
        rc, out, err = self.fr_sh("answer-check", target, bid or "-", timeout=60)
        line = first_line(out, err)
        if line.startswith("refused:"):
            return False, line
        return True, line

    # ---- routes ----

    def classify(self, target, cmd):
        """(route, handler, arg): route is apply, steward or queued."""
        words = cmd.split()
        word = words[0] if words else ""
        if target.startswith("pick:"):
            key = target[5:]
            # A failing test's fix starts an agent, which is the orchestrator's.
            if key.startswith("fail-") and word == "fix":
                return "queued", None, None
            return "apply", "pick", key
        if word == "block":
            return ("apply", "block", None) if self.has("blocks.py") else ("apply", "missing", "blocks")
        if word == "say":
            return ("steward", None, None) if self.has("steward.py") else ("apply", "missing", "steward")
        if word == "edit":
            return ("steward" if self.has("steward.py") else "queued"), None, None
        if word in APPLY_WORDS:
            return "apply", word, None
        if target.startswith("bead:"):
            bid = target[5:]
            if word in ("answer", "drop", "rework"):
                info = self.bead(bid)
                if info is None:
                    return "queued", None, None
                st, labels = info
                needs = st == "blocked" and "needs-frank" in labels
                if word == "answer":
                    return ("apply", "answer", bid) if needs else ("apply", "noquestion", bid)
                if word == "drop" and needs:
                    return "apply", "drop-blocked", bid
                if word == "rework" and st == "closed":
                    return ("steward" if self.has("steward.py") else "queued"), None, None
            # A drop on a bead awaiting read that isn't live: the orchestrator
            # shows that bead first and takes the drop as the answer.
            if word in GATE_WORDS and word != "drop":
                ok, line = self.answer_check(target, bid)
                return ("queued", None, None) if ok else ("apply", "say-back", line)
            return "queued", None, None
        if word in GATE_WORDS:
            _, line = self.answer_check("-", "-")
            return "apply", "say-back", line
        return "queued", None, None

    # ---- acting ----

    def reply(self, cid, text):
        rc, out, err = self.fr_sh("inbox", "done", cid, stdin=(text or "done") + "\n", timeout=60)
        if rc != 0:
            self.log("inbox done %s failed: %s" % (cid, first_line(err, out)))

    def event(self, kind, text):
        rc, out, err = self.fr_sh("event", kind, text, timeout=30)
        if rc != 0:
            self.log("event %s failed: %s" % (kind, first_line(err, out)))

    @staticmethod
    def label(cid, target, cmd):
        return "%s %s" % (cid, cmd) if target == "-" else "%s %s %s" % (cid, target, cmd)

    # The orchestrator takes a queued event's text as it took an inbox line.
    def queue(self, cid, target, cmd):
        self.event("queued", "inbox %s %s %s" % (cid, target, cmd))

    def handle(self, line):
        cid, _, target, cmd = line
        route, handler, arg = self.classify(target, cmd)
        fn = getattr(self, "do_" + handler.replace("-", "_"), None) if route == "apply" else None
        if route == "apply" and fn is None:
            route = "queued"
        if not self.take(cid, route):
            return
        self.log("%s %s %s: %s%s" % (cid, target, cmd, route, " " + handler if route == "apply" else ""))
        _, out, _ = self.fr_sh("desk", "clock", cid, timeout=30)
        if first_line(out):
            self.event("applied", "%s %s" % (cid, first_line(out)))
        if route == "apply":
            try:
                text = fn(cid, target, cmd, arg)
            except Exception as e:  # a handler's bug must not stop the desk
                text = "Nothing done: the desk failed on this (%s). Send it again, or tell the run." % type(e).__name__
                self.log("%s handler %s raised %r" % (cid, handler, e))
            self.reply(cid, text)
            self.event("applied", "%s: %s" % (self.label(cid, target, cmd), text))
            # The status line and the page's bar follow the change, even
            # while the orchestrator is busy (testFramer-own.263).
            if handler not in QUIET:
                self.fr_sh("status", timeout=120)
        elif route == "steward":
            self.to_steward(cid, target, cmd)
        else:
            self.queue(cid, target, cmd)

    def to_steward(self, cid, target, cmd):
        rc, out, err = self.sh(["python3", os.path.join(HERE, "steward.py"), "submit", self.root, cid, target, *cmd.split()],
                               timeout=30)
        if rc == 0:
            self.event("steward", "%s: with the steward" % self.label(cid, target, cmd))
            return
        self.log("%s steward.py submit exited %d: %s" % (cid, rc, first_line(err, out)))
        if cmd.split()[0] == "say":
            text = "Nothing done: the steward couldn't take it (%s)." % (first_line(err, out) or "exit %d" % rc)
            self.reply(cid, text)
            self.event("applied", "%s: %s" % (self.label(cid, target, cmd), text))
        else:
            self.mark(cid, "queued")
            self.queue(cid, target, cmd)

    # ---- handlers: each returns the one-line reply ----

    def env(self, key):
        """A run.env value, as framer.sh reads it: sourced, the last line wins."""
        rc, out, _ = self.sh(["bash", "-c", '. "$1/.framer/run.env" >/dev/null 2>&1; printf %s "${!2}"', "_",
                              self.root, key], timeout=30)
        return out.strip() if rc == 0 else ""

    def rest(self, cmd):
        """The words after the command's first."""
        parts = cmd.split(" ", 1)
        return parts[1].strip() if len(parts) > 1 else ""

    def plain(self, out, word):
        """framer.sh's first line, its "word: " prefix gone and its first letter a capital."""
        line = first_line(out)
        if line.startswith(word + ": "):
            line = line[len(word) + 2:]
        return line[:1].upper() + line[1:]

    def failed(self, what, rc, out, err):
        return "Nothing done: %s failed (%s)." % (what, first_line(err, out) or "exit %d" % rc)

    def do_say_back(self, cid, target, cmd, line):
        return line

    def do_noquestion(self, cid, target, cmd, bid):
        info = self.bead(bid)
        st = info[0] if info else "unknown"
        return "Nothing done: %s has no open question now. It's %s." % (bid, st)

    # framer-run's unblock-frank line, with the user's words.
    def do_answer(self, cid, target, cmd, bid):
        rc, out, err = self.sh(["bd", "update", bid, "--status", "open", "--remove-label", "needs-frank",
                                "--append-notes", "[frank] " + self.rest(cmd)], timeout=60)
        if rc != 0:
            return self.failed("bd update", rc, out, err)
        return "Answered %s. It goes back into the build." % bid

    # framer-run's drop-blocked line. The worktree stays.
    def do_drop_blocked(self, cid, target, cmd, bid):
        rc, out, err = self.sh(["bd", "update", bid, "--status", "deferred", "--remove-label", "needs-frank",
                                "--append-notes", "[frank] dropped: " + self.rest(cmd)], timeout=60)
        if rc != 0:
            return self.failed("bd update", rc, out, err)
        return "Dropped %s. It won't run, and its work so far is kept." % bid

    # framer-run's approve step: go, then record approve. The orchestrator
    # dispatches the workers at its next step.
    def do_go(self, cid, target, cmd, _):
        before = self.env("PLAN_GO")
        rc, out, err = self.fr_sh("go")
        if rc != 0:
            why = " ".join(l.strip() for l in out.splitlines() if l.strip()) or first_line(err)
            return "Not approved: " + why
        if before:
            return "The plan was approved already. Nothing changed."
        rc, out, err = self.fr_sh("record", "approve")
        if rc != 0:
            return "Plan approved, but its record commit failed (%s). Workers start at the run's next step." % first_line(err, out)
        return "Plan approved. Workers start at the run's next step."

    def do_hold(self, cid, target, cmd, _):
        rc, out, err = self.fr_sh("hold", *cmd.split()[1:])
        return self.plain(out, "hold") if rc == 0 else self.failed("hold", rc, out, err)

    def do_resume(self, cid, target, cmd, _):
        rc, out, err = self.fr_sh("unhold")
        return self.plain(out, "resume") if rc == 0 else self.failed("resume", rc, out, err)

    # framer-run's cap line.
    def do_cap(self, cid, target, cmd, _):
        n = self.rest(cmd)
        if not n.isdigit():
            return "Nothing done: cap takes a number."
        with open(os.path.join(self.fr, "run.env"), "a") as f:
            f.write("UNREAD_CAP=%d\n" % int(n))
        return "The unread cap is %d now." % int(n)

    # framer-run's extend line.
    def do_extend(self, cid, target, cmd, _):
        n = self.rest(cmd)
        if not n.isdigit():
            return "Nothing done: extend takes a number of minutes."
        rc, out, err = self.sh(["bash", "-c", '. "$1/.framer/run.env" && echo "CHECK_STOP=$((CHECK_STOP + $2))" >> "$1/.framer/run.env"',
                                "_", self.root, str(int(n))], timeout=30)
        if rc != 0:
            return self.failed("extend", rc, out, err)
        return "The build's stop moved %d minutes later, to T+%s." % (int(n), self.env("CHECK_STOP"))

    # framer-run's propose line, the words on stdin.
    def do_propose(self, cid, target, cmd, _):
        rc, out, err = self.fr_sh("propose", stdin=self.rest(cmd) + "\n")
        return first_line(out) if rc == 0 and first_line(out) else self.failed("propose", rc, out, err)

    def do_stop(self, cid, target, cmd, _):
        when = self.rest(cmd)
        arg = "now" if when == "now" else when.replace("at T+", "", 1).strip()
        rc, out, err = self.fr_sh("stop-at", arg)
        return self.plain(out, "stop") if rc == 0 else "Nothing done: " + (first_line(err, out) or "exit %d" % rc).replace("framer.sh: ", "")

    # The hand-back runs their whole suite in a clone, so it goes as a job
    # and the page shows its SUMMARY.md when it ends (testFramer-6w8.16).
    def do_handback(self, cid, target, cmd, _):
        rc, out, err = self.fr_sh("handback", "start", timeout=60)
        if rc == 0:
            return "Hand-back started. The page shows it when it's done."
        if "running" in first_line(out):
            return "A hand-back is running already. The page shows it when it's done."
        return self.failed("handback", rc, out, err)

    def do_block(self, cid, target, cmd, _):
        words = cmd.split()
        if len(words) < 2:
            return "Nothing done: block takes the block's id and your words."
        # --inbox lets the steward reply to this command when the words go to it.
        rc, out, err = self.sh(["python3", os.path.join(HERE, "blocks.py"), "answer", self.root, words[1],
                                "--inbox", cid, *words[2:]],
                               timeout=60)
        if rc != 0:
            return self.failed("blocks.py answer", rc, out, err)
        return first_line(out) or "Done."

    def do_missing(self, cid, target, cmd, what):
        if what == "steward":
            return "Nothing done: the steward isn't installed in this run, so no one takes typed words."
        return "Nothing done: answering blocks isn't installed in this run."

    def do_pick(self, cid, target, cmd, key):
        ans = cmd.strip()
        blk = self.picks_block(key)
        if ans in ("ok", "rec") and blk is not None:
            rec = (blk.get("Rec") or "").split()
            if not rec:
                return "Not recorded: %s has no recommended option, so %s names none. Pick an option." % (key, ans)
            ans = rec[0]
        rc, out, err = self.fr_sh("pick", key, stdin=ans + "\n")
        if rc != 0:
            return "Not recorded: " + (first_line(err, out) or "framer.sh pick exited %d" % rc)
        reply = "Recorded %s for %s." % (ans, key)
        # A plan question's answer upgrades the tests its char entry backs.
        asked = (blk or {}).get("Asked-by", "")
        if key.startswith("intent-") and blk is not None and ("Level" in blk or asked.startswith("framer-plan")):
            rc, out, err = self.sh(["bash", os.path.join(HERE, "..", "framer-plan", "upgrade.sh"), key])
            more = first_line(out, err)
            if more:
                reply += " " + more
        return reply

    # ---- the loop ----

    def recover(self):
        """Mend what the last desk left half done: a line cut off mid-apply gets
        a reply that says so, and a queued line with no queued event gets one."""
        lines = {l[0]: l for l in self.lines() if l is not None}
        queued = set()
        try:
            with open(os.path.join(self.fr, "events.tsv"), encoding="utf-8", errors="replace") as f:
                for raw in f:
                    p = raw.rstrip("\n").split("\t")
                    w = p[3].split(" ") if len(p) >= 4 else []
                    if p[2:3] == ["queued"] and len(w) > 1:
                        queued.add(w[1])
        except FileNotFoundError:
            pass
        for cid, st in self.states().items():
            line = lines.get(cid)
            if st == "apply":
                self.log("%s was cut off mid-apply" % cid)
                text = ("The desk restarted while applying this, so it may not have taken effect. "
                        "Check, and send it again if it didn't.")
                self.reply(cid, text)
                if line:
                    self.event("applied", "%s: %s" % (self.label(cid, line[2], line[3]), text))
            elif st == "queued" and cid not in queued and line:
                self.log("%s was queued with no event, so it gets one" % cid)
                self.queue(cid, line[2], line[3])

    def poll(self):
        lines = self.lines()
        off = self.offset()
        if off > len(lines):
            off = 0
        seen = self.states()
        for i in range(off, len(lines)):
            if self.stopping:
                return
            line = lines[i]
            if line is not None and line[0] not in seen:
                self.handle(line)
            self.set_offset(i + 1)

    def health_tick(self):
        if self.health is not None and self.health.poll() is None:
            return
        self.health = None
        if not self.has("health.py"):
            return
        with open(os.path.join(self.logs, "health.log"), "a") as out:
            self.health = subprocess.Popen(["python3", os.path.join(HERE, "health.py"), "check", self.root],
                                           cwd=self.root, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT)

    def mine(self):
        try:
            with open(self.pidf) as f:
                return f.read().strip() == str(os.getpid())
        except OSError:
            return False

    def claim_pidfile(self):
        """framer.sh desk start writes the pid. A desk started by hand, or one
        whose pid file names a dead process, writes its own. One naming a live
        process is left, and the loop ends this desk unless that's this one."""
        try:
            with open(self.pidf) as f:
                cur = f.read().strip()
        except OSError:
            cur = ""
        if cur.isdigit():
            try:
                os.kill(int(cur), 0)
                return
            except PermissionError:
                return
            except ProcessLookupError:
                pass
        with open(self.pidf, "w") as f:
            f.write("%d\n" % os.getpid())

    def run(self):
        poll = float(os.environ.get("FRAMER_DESK_POLL") or 2)
        every = float(os.environ.get("FRAMER_DESK_HEALTH") or 30)
        # A desk never makes a run's .framer, so one started as its run went
        # away doesn't bring it back.
        if not os.path.isdir(self.fr):
            self.log("no run at %s, so no desk" % self.fr)
            return 1
        os.makedirs(self.logs, exist_ok=True)
        self.claim_pidfile()

        def stop(*_):
            self.stopping = True
        signal.signal(signal.SIGTERM, stop)
        signal.signal(signal.SIGINT, stop)
        self.log("desk %d up for %s, poll %ss" % (os.getpid(), self.root, poll))
        self.recover()
        last = 0.0
        while not self.stopping:
            if not os.path.isdir(self.fr):
                self.log("the run's .framer is gone, so the desk ends")
                return 0
            if not self.mine():
                self.log("logs/desk.pid names another process, so this desk ends")
                return 0
            with open(os.path.join(self.logs, "desk.beat"), "w") as f:
                f.write("%d\n" % time.time())
            try:
                self.poll()
            except OSError as e:
                self.log("poll failed, trying again: %s" % e)
            if time.monotonic() - last >= every:
                last = time.monotonic()
                try:
                    self.health_tick()
                except OSError as e:
                    self.log("health.py check failed to start: %s" % e)
            end = time.monotonic() + poll
            while not self.stopping and time.monotonic() < end:
                time.sleep(min(0.1, poll))
        self.log("desk %d stopped" % os.getpid())
        return 0


def main(argv):
    if len(argv) == 3 and argv[1] == "run":
        return Desk(argv[2]).run()
    if len(argv) >= 5 and argv[1] == "route":
        route, handler, _ = Desk(argv[2]).classify(argv[3], " ".join(argv[4:]))
        print(route + (" " + handler if route == "apply" else ""))
        return 0
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))

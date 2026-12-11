"""The steward (testFramer-6w8.4): a headless session that takes the user's judgment words from the page.

usage: steward.py submit <root> <inbox-id> <target> <command...>  hand a page command to the steward, start it if it isn't running
       steward.py act <verb> [<args>...]      the steward session's one command (see VERBS)
       steward.py argv <root>                 the session's claude command line, one arg a line
       steward.py status <root>               whether the steward runs, the request in hand and the queue
       steward.py stop <root>                 stop the steward and its session
       steward.py totals <root>               requests handled and their cost, from logs/steward.log
       steward.py daemon <root>               the steward itself, which submit starts detached
       steward.py replan <root>               framer-plan after a plan edit at approve, which act plan-edit starts detached

The desk sends the words that need judgment here: say <words>, edit
<words>, and rework <id> <why> on a merged bead. submit appends the request
to logs/steward-queue.tsv and returns at once. One steward runs per run,
detached, its pid in logs/steward.pid. It owns one claude -p stream-json
session, started on its first request, and takes requests one at a time,
in order. While it works on one, inbox-state.tsv holds
"<id> TAB steward TAB HH:MM:SS TAB", so the page can say "With the steward
since HH:MM". The reply goes through framer.sh inbox done. The steward
stops after FRAMER_STEWARD_IDLE seconds (default 7200) with no request, and
the next submit starts another.

The session reads the working repo with Read, Grep and Glob. Its one Bash
command is "python3 .claude/skills/framer-run/steward.py act ...", and
--permission-mode dontAsk refuses every other call. Each act verb runs the
rig's own line under logs/apply.lock and appends an event to events.tsv.
A verb whose line lives in a SKILL.md reads it from that file, so the line
has one home.

The session uses whatever login claude has where it runs, as the rig's own
sessions do. This file never reads or passes a credential.
"""
import fcntl
import json
import os
import queue
import re
import signal
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMER_SH = os.path.join(HERE, "framer.sh")
sys.path.insert(0, HERE)
# No __pycache__ under .claude/skills, so a record commits only the run's files.
sys.dont_write_bytecode = True
import ask  # noqa: E402  why_text, PROPOSE and the run-file readers

ID = ask.ID
# block:<id> comes from blocks.py, for words typed on a block (testFramer-6w8.5).
TARGET = r"-|(bead|pick|block):" + ID
CMD_MAX = 400

STEWARD_CMD = "python3 .claude/skills/framer-run/steward.py act"
TOOLS = "Read,Grep,Glob,Bash"
ALLOWED = ["Bash(" + STEWARD_CMD + " *)"]

STOPPED = "The steward stopped before it finished this. Send it again if it still matters."
LOG_HEAD = "# time\tid\tstatus\tseconds\tinput_tokens\toutput_tokens\tcache_read\tcache_write\tcost_usd\tcommand\n"
PLAN_PROMPT = ("/framer-plan The user edited the plan at the approval pause. Revise .framer/plan.json against "
               "every line in .framer/plan-edits.md and create the graph again.")

env_num = ask.env_num
read_text = ask.read_text


# ---- the run's files ----

def fr(root, *p):
    return os.path.join(root, ".framer", *p)


def logs(root, *p):
    return os.path.join(root, ".framer", "logs", *p)


class Lock:
    """An flock on path, waiting up to timeout seconds (None: forever)."""

    def __init__(self, path, timeout=None):
        self.path, self.timeout, self.f = path, timeout, None

    def __enter__(self):
        self.f = open(self.path, "a")
        end = None if self.timeout is None else time.time() + self.timeout
        while True:
            try:
                fcntl.flock(self.f, fcntl.LOCK_EX | (fcntl.LOCK_NB if end else 0))
                return self
            except BlockingIOError:
                if time.time() >= end:
                    self.f.close()
                    raise TimeoutError(self.path)
                time.sleep(0.1)

    def __exit__(self, *exc):
        fcntl.flock(self.f, fcntl.LOCK_UN)
        self.f.close()


def append(path, text):
    """One append, which the kernel keeps whole for a short line."""
    fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
    try:
        os.write(fd, text.encode("utf-8"))
    finally:
        os.close(fd)


def states(root):
    """The last state of each page command in inbox-state.tsv, as {id: (state, time, reply)}."""
    out = {}
    for line in (read_text(fr(root, "inbox-state.tsv")) or "").splitlines():
        f = line.split("\t") + ["", "", ""]
        if f[0]:
            out[f[0]] = (f[1], f[2], f[3])
    return out


def replied(root, rid):
    return states(root).get(rid, ("",))[0] == "done"


def queued(root):
    """Each request submit queued, as (id, epoch, target, command)."""
    out = []
    for line in (read_text(logs(root, "steward-queue.tsv")) or "").splitlines():
        f = line.split("\t")
        if len(f) == 4 and f[0]:
            out.append(tuple(f))
    return out


def log_rows(root):
    return [line.split("\t") for line in (read_text(logs(root, "steward.log")) or "").splitlines()
            if line and not line.startswith("#")]


def pending(root):
    done = {r[1] for r in log_rows(root) if len(r) > 1}
    return [q for q in queued(root) if q[0] not in done]


def totals(root):
    n, cost, toks = 0, 0.0, 0
    for f in log_rows(root):
        if len(f) < 10:
            continue
        n += 1
        try:
            cost += float(f[8])
            toks += int(f[4]) + int(f[5]) + int(f[6]) + int(f[7])
        except ValueError:
            pass
    return {"requests": n, "cost_usd": round(cost, 4), "tokens": toks}


def log_request(root, rid, res, cmd):
    path = logs(root, "steward.log")
    new = not os.path.exists(path)
    u = res.get("usage") or {}
    append(path, (LOG_HEAD if new else "") + "%s\t%s\t%s\t%.1f\t%d\t%d\t%d\t%d\t%.6f\t%s\n" % (
        time.strftime("%Y-%m-%dT%H:%M:%S"), rid, res.get("status"), res.get("seconds", 0),
        u.get("input_tokens", 0), u.get("output_tokens", 0), u.get("cache_read_input_tokens", 0),
        u.get("cache_creation_input_tokens", 0), res.get("cost", 0.0), re.sub(r"\s+", " ", cmd)[:200]))


def current(root):
    """The request the steward has in hand, as (id, target, command), or None."""
    f = (read_text(logs(root, "steward.current")) or "").rstrip("\n").split("\t")
    return tuple(f) if len(f) == 3 and f[0] else None


def reply_text(s):
    """A reply on one line, at most 300 bytes, cut at a word, since framer.sh inbox done keeps 300."""
    s = re.sub(r"\s+", " ", re.sub(r"[\x00-\x08\x0b-\x1f\x7f]", " ", s or "")).strip()
    if len(s.encode("utf-8")) > 300:
        s = s.encode("utf-8")[:292].decode("utf-8", "ignore").rsplit(" ", 1)[0] + " ..."
    return s


def framer(root, *args, stdin=None, timeout=180):
    """framer.sh beside this file, run from the root, as (code, stdout, stderr)."""
    try:
        r = subprocess.run(["bash", FRAMER_SH] + list(args), cwd=root, input=stdin,
                           stdin=None if stdin is not None else subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "", "framer.sh %s took over %d s" % (args[0], timeout)
    return r.returncode, r.stdout.strip(), r.stderr.strip()


def has_sub(word):
    """Whether framer.sh dispatches word, from its case line."""
    text = read_text(FRAMER_SH) or ""
    return re.search(r"^\s*(?:[\w-]+\|)*" + re.escape(word) + r"(?:\|[\w-]+)*\)", text, re.M) is not None


def inbox_done(root, rid, text):
    code, out, err = framer(root, "inbox", "done", rid, stdin=reply_text(text) + "\n", timeout=60)
    return code == 0, err or out


def event(root, kind, text):
    """One events.tsv line: framer.sh event once the desk adds it, else the same line here."""
    text = re.sub(r"\s+", " ", text).strip()[:400]
    if has_sub("event") and framer(root, "event", kind, text, timeout=30)[0] == 0:
        return
    path = fr(root, "events.tsv")
    with Lock(path):
        n = len((read_text(path) or "").splitlines()) + 1
        append(path, "%d\te%d\t%s\t%s\n" % (time.time(), n, kind, text))


def run_state(root):
    """A line on where the run is, from progress.json, for the prompt."""
    p = ask.load_json(fr(root, "progress.json"))
    if not isinstance(p, dict):
        return "Run state: .framer/progress.json isn't written yet."
    s = "Run state from .framer/progress.json: stage %s" % str(p.get("step") or p.get("stage"))[:20]
    if isinstance(p.get("t"), int):
        s += ", T+%d of %s" % (p["t"], p.get("stop"))
    if p.get("status"):
        s += ", status: %s" % str(p["status"])[:300]
    aw = [str(x)[:80] for x in p.get("awaiting") or [] if isinstance(x, str)]
    if aw:
        s += ". Awaiting read: %s" % ", ".join(aw[:10])
    qs = [str(q.get("id"))[:80] for q in p.get("questions") or [] if isinstance(q, dict)]
    if qs:
        s += ". Waiting on the user's answer: %s" % ", ".join(qs[:10])
    return s + "."


def prompt(root, req):
    rid, epoch, target, cmd = req
    try:
        when = time.strftime("%H:%M", time.localtime(float(epoch)))
    except ValueError:
        when = "?"
    kind, _, what = target.partition(":")
    about = {"bead": "about bead " + what, "pick": "about pick " + what}.get(kind, "about the run")
    return ("The user wrote this on the run's page at %s (request %s, %s):\n\n%s\n\n%s\n\n"
            "Read what you need, change the run only through steward.py act, and end with one act reply."
            % (when, rid, about, cmd, run_state(root)))


# ---- the session ----

def system_prompt():
    """steward.md, or the file FRAMER_STEWARD_SYSTEM names."""
    return read_text(os.environ.get("FRAMER_STEWARD_SYSTEM") or os.path.join(HERE, "steward.md")) or ""


def argv(root):
    """The session's command line. FRAMER_STEWARD_CLAUDE names another claude, as tests do."""
    return [os.environ.get("FRAMER_STEWARD_CLAUDE", "claude"), "-p",
            "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--model", os.environ.get("FRAMER_STEWARD_MODEL", "sonnet"),
            "--tools", TOOLS, "--allowedTools"] + ALLOWED + [
            "--permission-mode", "dontAsk",
            "--setting-sources", "project", "--strict-mcp-config",
            "--no-session-persistence",
            "--max-budget-usd", "%.2f" % env_num("FRAMER_STEWARD_SESSION_BUDGET", 2.0),
            "--append-system-prompt", system_prompt()]


def child_env(root, **extra):
    """This environment, less what marks a parent Claude session, plus extra."""
    env = {k: v for k, v in os.environ.items()
           if k not in ("CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SSE_PORT")}
    env.update(extra)
    return env


class Session:
    """The steward's one claude session, started on its first request."""

    def __init__(self, root):
        self.root = root
        self.proc = None
        self.lines = None
        self.last_total = 0.0
        self.err = None

    def alive(self):
        return self.proc is not None and self.proc.poll() is None

    def start(self):
        self.err = open(logs(self.root, "steward-session.err"), "a", encoding="utf-8")
        # Each act call checks STEWARD_DAEMON, so a session that outlives
        # its steward changes nothing.
        self.proc = subprocess.Popen(argv(self.root), cwd=self.root,
                                     env=child_env(self.root, STEWARD_ROOT=self.root, STEWARD_DAEMON=str(os.getpid())),
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.err, text=True,
                                     bufsize=1, start_new_session=True)
        self.lines = queue.Queue()
        self.last_total = 0.0
        proc, lines = self.proc, self.lines

        def pump():
            for line in proc.stdout:
                lines.put(line)
            lines.put(None)
        threading.Thread(target=pump, daemon=True).start()

    def stop(self, grace=5):
        if self.proc is None:
            return
        try:
            self.proc.stdin.close()
        except OSError:
            pass
        try:
            self.proc.wait(timeout=grace)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=5)
        self.proc = None

    def send(self, obj):
        self.proc.stdin.write(json.dumps(obj) + "\n")
        self.proc.stdin.flush()

    def interrupt(self):
        try:
            self.send({"type": "control_request", "request_id": "steward-%d" % time.time(),
                       "request": {"subtype": "interrupt"}})
        except (OSError, ValueError):
            pass

    def turn(self, text, note):
        """Send one request and wait for its result, under the time and token caps. Returns the summary."""
        secs = env_num("FRAMER_STEWARD_SECONDS", 240)
        cap = env_num("FRAMER_STEWARD_TOKENS", 8000, int)
        grace = env_num("FRAMER_STEWARD_GRACE", 15)
        t0 = time.time()
        if not self.alive():
            self.start()
        self.send({"type": "user", "message": {"role": "user", "content": text}})
        out_tokens, status, result, interrupted_at = {}, "ok", None, None
        while True:
            now = time.time()
            wait = (interrupted_at + grace if interrupted_at else t0 + secs) - now
            if wait <= 0:
                if interrupted_at:
                    break
                status = "capped: %d s" % secs
                self.interrupt()
                interrupted_at = now
                continue
            try:
                line = self.lines.get(timeout=min(wait, 1.0))
            except queue.Empty:
                continue
            if line is None:
                status = "error: the session exited" if status == "ok" else status
                break
            try:
                ev = json.loads(line)
            except ValueError:
                continue
            kind = ev.get("type")
            if kind == "assistant":
                msg = ev.get("message") or {}
                u = msg.get("usage") or {}
                out_tokens[msg.get("id", "")] = max(out_tokens.get(msg.get("id", ""), 0), u.get("output_tokens") or 0)
                for b in msg.get("content") or []:
                    if b.get("type") == "tool_use":
                        inp = b.get("input") or {}
                        note("tool %s: %s" % (str(b.get("name"))[:40], str(
                            inp.get("command") or inp.get("file_path") or inp.get("pattern") or "")[:300]))
                if sum(out_tokens.values()) > cap and not interrupted_at:
                    status = "capped: %d output tokens" % cap
                    self.interrupt()
                    interrupted_at = time.time()
            elif kind == "result":
                result = ev
                break
        if result is None and self.alive():
            # No result after the interrupt: end this session. The next
            # request starts another.
            self.proc.kill()
            self.proc = None
        r = result or {}
        total = float(r.get("total_cost_usd") or 0.0)
        cost = total - self.last_total if total >= self.last_total else total
        self.last_total = total
        if r.get("is_error") and status == "ok":
            status = "error: " + str(r.get("subtype"))[:60]
            # A spent session budget or a failed turn: start fresh next time.
            self.stop(grace=2)
        denied = [str(d.get("tool_name")) for d in r.get("permission_denials") or []]
        if denied:
            note("refused: " + ", ".join(denied))
        return {"answer": r.get("result") or "", "status": status, "usage": r.get("usage") or {},
                "cost": max(cost, 0.0), "seconds": round(time.time() - t0, 1), "denied": denied}


# ---- the steward ----

def fallback(status):
    """The page's reply when the session gave none."""
    if status.startswith("capped: "):
        return "The steward stopped at its %s limit before it finished. Send it again in fewer words." % status[8:]
    if status.startswith("error: "):
        return "The steward hit an error (%s) and didn't finish. Send it again." % status[7:]
    return "The steward finished without a reply."


def handle(root, sess, req):
    """Take one request: mark it, run the session's turn, make sure it has a reply, log it."""
    rid, _, target, cmd = req
    append(fr(root, "inbox-state.tsv"), "%s\tsteward\t%s\t\n" % (rid, time.strftime("%H:%M:%S")))
    with open(logs(root, "steward.current"), "w", encoding="utf-8") as f:
        f.write("%s\t%s\t%s\n" % (rid, target, cmd))
    turns = open(logs(root, "steward-turns.log"), "a", encoding="utf-8")

    def note(s):
        turns.write("  %s\n" % s)
        turns.flush()
    note("== %s %s %s: %s" % (time.strftime("%H:%M:%S"), rid, target, cmd))
    res = dict(answer="", status="ok", usage={}, cost=0.0, seconds=0)
    try:
        budget = env_num("FRAMER_STEWARD_BUDGET", 5.0)
        if totals(root)["cost_usd"] >= budget:
            res["status"] = "budget"
            res["answer"] = ("The steward's budget of $%.2f for this run is spent, so it can't take this. "
                             "Tell the orchestrator instead, or raise FRAMER_STEWARD_BUDGET." % budget)
        else:
            try:
                res = sess.turn(prompt(root, req), note)
            except (OSError, ValueError) as e:
                sess.proc = None
                res = dict(res, status="error: %s" % str(e)[:120])
        note("result %s, $%.4f: %s" % (res["status"], res.get("cost", 0.0), reply_text(res["answer"])))
        if not replied(root, rid):
            text = reply_text(res["answer"]) or fallback(res["status"])
            ok, msg = inbox_done(root, rid, text)
            if ok:
                event(root, "steward", "%s reply: %s" % (rid, text))
            else:
                note("inbox done failed: " + msg)
    except SystemExit:
        # Stopped mid-request: say so on the page, as a later steward would.
        res = dict(res, status="error: the steward stopped")
        if not replied(root, rid):
            inbox_done(root, rid, STOPPED)
        raise
    finally:
        log_request(root, rid, res, cmd)
        turns.close()
        try:
            os.remove(logs(root, "steward.current"))
        except OSError:
            pass


def next_request(root):
    """The oldest request with no log line. One already done elsewhere is logged as skipped."""
    st = states(root)
    for req in pending(root):
        if st.get(req[0], ("",))[0] == "done":
            log_request(root, req[0], {"status": "skipped: done already"}, req[3])
            continue
        return req
    return None


def recover(root):
    """The request an earlier steward had in hand and never logged gets a reply that says it stopped.

    Only steward.current names it. The desk writes "steward" as a command's
    state when it routes it, so that state alone means a request not yet
    taken (smoke run cc-smoke-2 lost its first request that way)."""
    cur = current(root)
    if cur:
        for req in pending(root):
            if req[0] == cur[0]:
                inbox_done(root, req[0], STOPPED)
                log_request(root, req[0], {"status": "error: the steward stopped"}, req[3])
    try:
        os.remove(logs(root, "steward.current"))
    except OSError:
        pass


def say(msg):
    print("%s %s" % (time.strftime("%H:%M:%S"), msg), flush=True)


def running(root):
    """The pid of this run's live steward, or None."""
    try:
        pid = int((read_text(logs(root, "steward.pid")) or "").strip())
    except ValueError:
        return None
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            args = [a.decode("utf-8", "replace") for a in f.read().split(b"\0")]
    except OSError:
        r = subprocess.run(["ps", "-o", "args=", "-p", str(pid)], capture_output=True, text=True)
        args = r.stdout.split()
    if not any(a.endswith("steward.py") for a in args) or "daemon" not in args or os.path.abspath(root) not in args:
        return None
    return pid


def alive(pid):
    """Whether pid runs, a zombie counting as gone."""
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except (OSError, IndexError):
        try:
            os.kill(pid, 0)
            return True
        except OSError:
            return False


def drop_pid(root, pid):
    path = logs(root, "steward.pid")
    if (read_text(path) or "").strip() == str(pid):
        os.remove(path)


def cmd_daemon(root):
    root = os.path.abspath(root)
    os.makedirs(logs(root), exist_ok=True)
    # Only stewards take this lock, so a second one started at once gives way.
    lock = open(logs(root, "steward.daemon.lock"), "a")
    end = time.time() + 2
    while True:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            if time.time() >= end:
                say("steward %d: another steward runs, so this one stops" % os.getpid())
                return 0
            time.sleep(0.05)
    pid = os.getpid()
    with open(logs(root, "steward.pid.tmp"), "w") as f:
        f.write("%d\n" % pid)
    os.replace(logs(root, "steward.pid.tmp"), logs(root, "steward.pid"))

    def term(*_):
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, term)
    say("steward %d started" % pid)
    sess = Session(root)
    try:
        recover(root)
        idle = env_num("FRAMER_STEWARD_IDLE", 7200)
        poll = env_num("FRAMER_STEWARD_POLL", 0.5)
        last = time.time()
        while os.path.isdir(fr(root)):
            req = next_request(root)
            if req:
                handle(root, sess, req)
                last = time.time()
                continue
            if time.time() - last >= idle:
                # Under submit's lock, so a request queued now either shows
                # here or finds no steward and starts one.
                with Lock(logs(root, "steward.lock")):
                    if next_request(root) is None:
                        drop_pid(root, pid)
                        say("steward %d idle for %d s, stopping" % (pid, idle))
                        break
                continue
            time.sleep(poll)
    finally:
        sess.stop(grace=2)
        drop_pid(root, pid)
        say("steward %d stopped" % pid)
    return 0


def usage(msg):
    print("steward.py: " + msg, file=sys.stderr)
    return 2


def cmd_submit(root, rid, target, words):
    if not os.path.isdir(fr(root)):
        return usage("%s has no .framer, so it isn't a run" % root)
    cmd = " ".join(words).strip()
    if not re.fullmatch(ID, rid):
        return usage("not a page command id: %s" % rid)
    if not re.fullmatch(TARGET, target):
        return usage("a target is -, bead:<id>, pick:<id> or block:<id>, not %s" % target)
    if not cmd or len(cmd) > CMD_MAX or re.search(r"[\x00-\x1f\x7f]", cmd):
        return usage("a command is one line of at most %d characters" % CMD_MAX)
    root = os.path.abspath(root)
    os.makedirs(logs(root), exist_ok=True)
    started = None
    with Lock(logs(root, "steward.lock")):
        append(logs(root, "steward-queue.tsv"), "%s\t%d\t%s\t%s\n" % (rid, time.time(), target, cmd))
        if running(root) is None:
            err = open(logs(root, "steward.err"), "a")
            subprocess.Popen([sys.executable, os.path.abspath(__file__), "daemon", root], cwd=root,
                             stdin=subprocess.DEVNULL, stdout=err, stderr=err, start_new_session=True)
            end = time.time() + 5
            while time.time() < end and running(root) is None:
                time.sleep(0.05)
            started = running(root)
    print("%s is with the steward%s" % (rid, ", started as pid %d" % started if started else ""))
    return 0


def cmd_status(root):
    pid = running(root)
    cur = current(root)
    n = len([q for q in pending(root) if not cur or q[0] != cur[0]])
    if not pid:
        print("steward not running, %d queued" % n)
        return 0
    on = "idle"
    if cur:
        on = "on %s since %s" % (cur[0], states(root).get(cur[0], ("", "?"))[1])
    print("steward running, pid %d, %s, %d queued" % (pid, on, n))
    return 0


def cmd_stop(root):
    pid = running(root)
    if not pid:
        try:
            os.remove(logs(root, "steward.pid"))
        except OSError:
            pass
        print("steward not running")
        return 0
    os.kill(pid, signal.SIGTERM)
    end = time.time() + 10
    while time.time() < end and alive(pid):
        time.sleep(0.1)
    if alive(pid):
        os.kill(pid, signal.SIGKILL)
    drop_pid(root, pid)
    print("steward %d stopped" % pid)
    return 0


# ---- act: the session's one command ----

def act_root():
    r = os.environ.get("STEWARD_ROOT")
    if r and os.path.isdir(fr(r)):
        return r
    try:
        return ask.root_of()
    except (subprocess.CalledProcessError, OSError):
        return None


def request_id(root):
    cur = current(root)
    return cur[0] if cur else "-"


def snippet(skill, name):
    """The fenced "```bash <name>" block in a SKILL.md beside this skill, its list indent removed."""
    on, ind, out = False, 0, []
    for line in (read_text(os.path.join(HERE, "..", skill, "SKILL.md")) or "").splitlines():
        t = line.lstrip(" ")
        if not on:
            if t == "```bash " + name:
                on, ind = True, len(line) - len(t)
            continue
        if t == "```":
            break
        out.append(line[ind:])
    if not on:
        raise RuntimeError("no %s line in %s/SKILL.md" % (name, skill))
    return "\n".join(out) + "\n"


def fill(code, **subs):
    for k, v in subs.items():
        # A line of just EOF would end the snippet's quoted heredoc early.
        code = code.replace("<%s>" % k, v + "." if v.strip() == "EOF" else v)
    return code


def run_line(root, code, **env):
    try:
        r = subprocess.run(["bash", "-c", code], cwd=root, env=dict(os.environ, **env), stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=180)
    except subprocess.TimeoutExpired:
        return 124, "", "the line took over 180 s"
    return r.returncode, r.stdout.strip(), r.stderr.strip()


def bead(root, bid):
    """(status, labels) of a bead, or None when bd has no such bead."""
    r = subprocess.run(["bd", "show", bid, "--json"], cwd=root, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    try:
        b = json.loads(r.stdout)[0] if r.returncode == 0 else None
    except (ValueError, IndexError, KeyError):
        b = None
    return (b.get("status"), b.get("labels") or []) if isinstance(b, dict) else None


def last_line(*texts):
    for t in texts:
        lines = [x for x in (t or "").splitlines() if x.strip()]
        if lines:
            return lines[-1][:300]
    return ""


def applied(root, verb, what, summary):
    event(root, "steward", "%s %s%s: %s" % (request_id(root), verb, " " + what if what else "", summary))
    print(summary)
    return 0


def refused(verb, msg):
    print("act %s: %s" % (verb, msg))
    return 1


def needs_frank(root, verb, args, line, key, say_done):
    if len(args) < 2 or not re.fullmatch(ID, args[0]):
        return usage("act %s takes a bead id and words" % verb)
    bid, text = args[0], ask.why_text(args[1:])
    if not text:
        return usage("act %s needs words after the bead id" % verb)
    b = bead(root, bid)
    if b is None:
        return refused(verb, "no bead %s, so nothing changed" % bid)
    if "needs-frank" not in b[1]:
        return refused(verb, "%s isn't waiting on an answer from the user, so nothing changed" % bid)
    code, out, err = run_line(root, fill(snippet("framer-run", line), id=bid, **{key: text}))
    if code:
        return refused(verb, "the rig's %s line failed: %s" % (line, last_line(err, out)))
    return applied(root, verb, bid, say_done % (bid, text))


def act_answer(root, args):
    return needs_frank(root, "answer", args, "unblock-frank", "answer", "%s is open again with the user's answer: %s")


def act_drop(root, args):
    return needs_frank(root, "drop", args, "drop-blocked", "why", "%s is dropped, deferred with its worktree kept: %s")


def act_rework_merged(root, args):
    if len(args) < 2 or not re.fullmatch(ID, args[0]):
        return usage("act rework-merged takes a bead id and a why")
    bid, why = args[0], ask.why_text(args[1:])
    if not why:
        return usage("act rework-merged needs a why after the bead id")
    b = bead(root, bid)
    if b is None:
        return refused("rework-merged", "no bead %s, so nothing changed" % bid)
    if b[0] != "closed":
        return refused("rework-merged", "%s isn't merged, so the gate takes rework with a why as its live answer. "
                       "Nothing changed." % bid)
    code, out, err = run_line(root, fill(snippet("framer-gate", "rework-merged"), why=why),
                              ID=bid, ROOT=root, T=str(ask.minutes_since_build(root)))
    fix = last_line(out)
    if code or not re.fullmatch(ID, fix):
        return refused("rework-merged", "the rig's rework-merged line failed: %s" % last_line(err, out))
    return applied(root, "rework-merged", bid, "opened %s for %s: %s. Main keeps %s until it merges." % (fix, bid, why, bid))


def act_propose(root, args):
    if len(args) < 3:
        return usage("act propose takes test <mutant> <why>, drop <test> <why> or reclass <mutant> <class> <why>")
    head = args[:3] if args[0] == "reclass" else args[:2]
    words = head + [ask.why_text(args[len(head):])]
    if not re.fullmatch(ask.PROPOSE, " ".join(["propose"] + words)):
        return usage("act propose takes test <mutant> <why>, drop <test> <why> or reclass <mutant> <class> <why>")
    code, out, err = framer(root, "propose", stdin=" ".join(words) + "\n")
    if code:
        return refused("propose", "framer.sh propose failed: %s" % last_line(err, out))
    return applied(root, "propose", "", last_line(out))


def act_hold(root, args):
    if args not in ([], ["survivors"], ["off"]):
        return usage("act hold takes nothing, survivors or off")
    code, out, err = framer(root, *(["unhold"] if args == ["off"] else ["hold"] + args))
    if code:
        return refused("hold", "framer.sh failed: %s" % last_line(err, out))
    return applied(root, "hold", " ".join(args), last_line(out))


def act_stop_at(root, args):
    if len(args) != 1 or not re.fullmatch(r"[1-9][0-9]{0,2}", args[0]):
        return usage("act stop-at takes the minute to stop the build at, 1 to 999")
    if not has_sub("stop-at"):
        return refused("stop-at", "stop-at isn't installed in this rig yet, so nothing changed. "
                       "The user can say stop at T+%s to the orchestrator." % args[0])
    code, out, err = framer(root, "stop-at", args[0])
    if code:
        return refused("stop-at", "framer.sh stop-at failed: %s" % last_line(err, out))
    return applied(root, "stop-at", args[0], last_line(out) or "the build stops at T+%s" % args[0])


def act_block_clear(root, args):
    if len(args) != 1 or not re.fullmatch(ID, args[0]):
        return usage("act block-clear takes a block id")
    if not has_sub("block"):
        return refused("block-clear", "block clear isn't installed in this rig yet, so nothing changed")
    code, out, err = framer(root, "block", "clear", args[0])
    if code:
        return refused("block-clear", "framer.sh block clear failed: %s" % last_line(err, out))
    return applied(root, "block-clear", args[0], last_line(out) or "block %s cleared" % args[0])


def act_handback(root, args):
    """framer.sh handback start: the tests back in the project's own layout, as a job (testFramer-6w8.16)."""
    if args:
        return usage("act handback takes nothing")
    if not has_sub("handback"):
        return refused("handback", "the hand-back isn't installed in this rig, so nothing changed")
    code, out, err = framer(root, "handback", "start", timeout=60)
    if code and "running" in last_line(out):
        return refused("handback", "a hand-back is running already. The page shows it when it's done")
    if code:
        return refused("handback", "framer.sh handback start failed: %s" % last_line(err, out))
    return applied(root, "handback", "", "hand-back started. It runs their tests in a clone, and the page shows "
                   ".framer/handback/SUMMARY.md when it's done")


def replanning(root):
    try:
        pid = int((read_text(logs(root, "steward-replan.pid")) or "").strip())
        os.kill(pid, 0)
        return pid
    except (ValueError, OSError):
        return None


def act_plan_edit(root, args):
    words = ask.why_text(args)
    if not words:
        return usage("act plan-edit takes the user's words")
    path = fr(root, "plan-edits.md")
    append(path, ("" if (read_text(path) or "\n").endswith("\n") else "\n") + "[frank] %s\n" % words)
    if replanning(root):
        return applied(root, "plan-edit", "", "saved. A replan is running now and may miss it. If the new graph "
                       "doesn't show it, say edit again before go.")
    stage = framer(root, "stage", timeout=120)[1]
    if stage == "approve":
        code, out, err = framer(root, "unplan", timeout=300)
        if code:
            return refused("plan-edit", "saved, but the graph can't be made again: %s" % last_line(err, out))
        log = open(logs(root, "steward-replan.log"), "a")
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "replan", root], cwd=root,
                         stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
        return applied(root, "plan-edit", "", "saved, replanning. The planner is building the graph again with it, "
                       "in the background. The plan panel shows the new graph when it's done.")
    when = {"plan": "saved. The planner reads plan-edits.md when it builds the graph. If the graph is already up "
                    "without it, say edit again before go.",
            "build": "saved, but the plan is approved, so it won't change the graph. Ask for a test with propose, "
                     "or rework a merged bead.",
            }
    when["wrap"] = when["done"] = when["build"]
    return applied(root, "plan-edit", "", when.get(stage, "saved in plan-edits.md, and the planner reads it when it "
                                                          "builds the plan after the picks."))


def act_reply(root, args):
    text = reply_text(" ".join(args))
    if not text:
        return usage("act reply takes the reply's words")
    cur = current(root)
    if not cur:
        return refused("reply", "no request is in hand, so there's no one to reply to")
    if replied(root, cur[0]):
        return refused("reply", "%s has its reply already" % cur[0])
    ok, msg = inbox_done(root, cur[0], text)
    if not ok:
        return refused("reply", "framer.sh inbox done failed: %s" % msg)
    event(root, "steward", "%s reply: %s" % (cur[0], text))
    print("replied to %s" % cur[0])
    return 0


VERBS = {
    "propose": act_propose, "rework-merged": act_rework_merged, "answer": act_answer, "drop": act_drop,
    "hold": act_hold, "stop-at": act_stop_at, "plan-edit": act_plan_edit, "block-clear": act_block_clear,
    "handback": act_handback, "reply": act_reply,
}


def cmd_act(args):
    if not args or args[0] not in VERBS:
        return usage("act takes one of %s" % ", ".join(VERBS))
    root = act_root()
    if not root:
        return usage("act runs inside a run, or with STEWARD_ROOT set")
    want = os.environ.get("STEWARD_DAEMON")
    if want and str(running(root)) != want:
        return refused(args[0], "this session's steward has stopped, so nothing changed")
    if args[0] == "reply":
        return act_reply(root, args[1:])
    os.makedirs(logs(root), exist_ok=True)
    try:
        with Lock(logs(root, "apply.lock"), timeout=env_num("FRAMER_APPLY_LOCK_SECONDS", 60)):
            return VERBS[args[0]](root, args[1:])
    except TimeoutError:
        return refused(args[0], "the run is busy with another change, so nothing changed. Try again.")


def cmd_replan(root):
    """framer-plan headless, then record plan, then an event either way."""
    root = os.path.abspath(root)
    pidf = logs(root, "steward-replan.pid")
    with open(pidf, "w") as f:
        f.write("%d\n" % os.getpid())
    try:
        claude = os.environ.get("FRAMER_STEWARD_PLAN_CLAUDE") or os.environ.get("FRAMER_CLAUDE") or "claude"
        say("replan: %s -p /framer-plan" % claude)
        try:
            r = subprocess.run([claude, "-p", "--dangerously-skip-permissions", "--fallback-model", "sonnet", PLAN_PROMPT],
                               cwd=root, env=child_env(root), stdin=subprocess.DEVNULL,
                               timeout=env_num("FRAMER_STEWARD_PLAN_SECONDS", 1800))
            say("replan: the planner exited %d" % r.returncode)
        except (OSError, subprocess.TimeoutExpired) as e:
            say("replan: the planner failed: %s" % e)
        code, out, err = framer(root, "record", "plan", timeout=300)
        say("replan: record plan exited %d %s" % (code, last_line(err, out)))
        if bead(root, "framer-run") is not None:
            event(root, "steward", "replan done: the new graph waits for go")
        else:
            event(root, "steward", "replan failed: no graph. See .framer/logs/steward-replan.log")
    finally:
        try:
            os.remove(pidf)
        except OSError:
            pass
    return 0


def main(av):
    if len(av) >= 2 and av[1] == "act":
        return cmd_act(av[2:])
    if len(av) >= 5 and av[1] == "submit":
        return cmd_submit(av[2], av[3], av[4], av[5:])
    if len(av) == 3 and av[1] in ("argv", "status", "stop", "totals", "daemon", "replan"):
        if av[1] == "argv":
            print("\n".join(argv(av[2])))
            return 0
        if av[1] == "totals":
            print(json.dumps(totals(av[2])))
            return 0
        if not os.path.isdir(fr(av[2])):
            return usage("%s has no .framer, so it isn't a run" % av[2])
        return {"status": cmd_status, "stop": cmd_stop, "daemon": cmd_daemon, "replan": cmd_replan}[av[1]](av[2])
    print(__doc__.split("\n\n")[0], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))

"""Serve a directory as python -m http.server does, but no response is cached.

usage: viewer-serve.py <port> <bind address> <directory>
       viewer-serve.py --commands

Every run's viewer uses the same port, so a browser that cached one run's
viewer showed it again in the next. Cache-Control: no-store on every
response makes the browser fetch the current files each time.

POST /.framer/inbox takes one of Frank's commands from the page
(testFramer-own.128) and appends it to <directory>/.framer/inbox.tsv as
"<id> TAB <time> TAB <target> TAB <command>". It's the one path this server
writes. A request must carry the viewer token from .framer/logs/viewer.token
in X-Framer-Token, an Origin and Host of localhost or 127.0.0.1 on this
port or the port plus FRAMER_PORT_OFFSET, and a JSON body of {"cmd": ...}
with an optional "pick" or "bead". The command must be a word from the
contract's "Frank says" table with arguments that pass the checks below.
A gate word (accept, rework, drop, diff, lines, ask) and answer need
"bead": the bead the page showed. The server refuses one without it, and
the gate refuses one whose bead isn't under read (testFramer-own.230).
--commands prints the words, so a test can hold them to the table.

POST /.framer/ask takes a question from the page's Ask panel
(testFramer-own.136) under the same token, Origin and Host checks, as
{"q": ..., "view": {"hash", "mutant", "doc", "row"}}, at most ASK_BODY
bytes. ask.py adds the view's context and sends it to the run's analyst
session. The answer streams back as one JSON event a line. One question
runs at a time, and a second gets 409. It writes no file but
.framer/logs/ask.log and the analyst's stderr log.
"""
import fcntl
import functools
import threading
import http.server
import json
import os
import re
import sys
import time

MAX_BODY = 2048
ASK_BODY = 6144
ID = r"[A-Za-z0-9][A-Za-z0-9._-]{0,119}"
# A mutant id, as ask.py's MUTANT: mutmut puts U+01C1 around a method's
# class (testFramer-own.166). No other non-ASCII letter passes.
MUTANT = "[A-Za-z0-9][A-Za-z0-9._\u01c1-]{0,199}"
# Free text from Frank: letters, digits, spaces and plain punctuation. No
# quote, backslash, dollar, backtick, bracket, redirect, pipe, semicolon or
# ampersand, so no shell, heredoc or markdown reading of it can do harm.
TEXT = r"[A-Za-z0-9][A-Za-z0-9 .,:'?!/_+=@%#-]{0,299}"

# Frank's words, from the "Frank says" table in docs/design/skills.md
# section 3. Each maps to the pattern its whole command must match. A pick
# answer (ok, rec, an option or longer words) needs "pick" and is checked
# as TEXT on its own.
COMMANDS = {
    "ok": r"ok",
    "rec": r"rec",
    "dictate": r"dictate",
    "go": r"go",
    "edit": r"edit " + TEXT,
    "diff": r"diff",
    "lines": r"lines",
    "done": r"done",
    "accept": r"accept",
    "rework": r"rework " + TEXT,
    "drop": r"drop " + TEXT,
    "ask": r"ask " + TEXT,
    "read": r"read " + ID,
    "cap": r"cap [0-9]{1,2}",
    "extend": r"extend [0-9]{1,3}",
    # Ends the build early without moving BUILD_START (testFramer-vs7).
    "stop": r"stop (now|at T\+[0-9]{1,3})",
    "clock": r"clock started ([01][0-9]|2[0-3]):[0-5][0-9]",
    "hold": r"hold( survivors)?",
    "resume": r"resume",
    "pull": r"pull " + ID,
    "answer": r"answer " + TEXT,
    # An answer to a block on the page's strip (testFramer-6w8.5): retry,
    # skip, restart or words for the steward. blocks.py reads its retry
    # command from its own file, so the page never sends one.
    "block": r"block [A-Za-z0-9_-]{1,40} " + TEXT,
    # An Ask panel proposal (testFramer-own.136): ask.py's PROPOSE, kept
    # here so the server checks it without importing ask.py.
    "propose": r"propose (test " + MUTANT + r"|drop [A-Za-z0-9_][A-Za-z0-9._/:-]{0,199}|reclass " + MUTANT +
               r" (behavior|documented-message|wording-only|equivalent)) " + TEXT,
    "say": r"say " + TEXT,  # the user's plain words for the steward (testFramer-6w8.4)
    "handback": r"handback",  # the tests back in the project's own layout (testFramer-6w8.16)
}

# Words that only make sense aimed at one bead. An answer goes to that
# bead's needs-frank question (testFramer-own.141). A gate word carries the
# bead the page showed, and the gate refuses it when that bead isn't the
# one under read. In run auto-scala-1 a bare accept merged a rework Frank
# hadn't read (testFramer-own.230).
NEEDS_BEAD = {"answer"}
GATE_WORDS = {"accept", "rework", "drop", "diff", "lines", "ask"}


def check(body):
    """The (target, command) a request body asks for, or raise ValueError."""
    try:
        data = json.loads(body)
    except ValueError:
        raise ValueError("body isn't JSON")
    if not isinstance(data, dict) or set(data) - {"cmd", "pick", "bead"}:
        raise ValueError("body takes cmd and one of pick or bead")
    cmd, pick, bead = data.get("cmd"), data.get("pick"), data.get("bead")
    if not isinstance(cmd, str) or (pick is not None and bead is not None):
        raise ValueError("body takes cmd and one of pick or bead")
    for v in (pick, bead):
        if v is not None and not (isinstance(v, str) and re.fullmatch(ID, v)):
            raise ValueError("pick or bead isn't an id")
    if cmd.strip() == "EOF":
        raise ValueError("command not allowed")
    if pick is not None:
        if not re.fullmatch(TEXT, cmd):
            raise ValueError("pick answer has characters the page doesn't send")
        return "pick:" + pick, cmd
    word = cmd.split(" ", 1)[0]
    if word not in COMMANDS:
        raise ValueError("not one of Frank's commands")
    if not re.fullmatch(COMMANDS[word], cmd):
        raise ValueError("%s takes other arguments" % word)
    if word in NEEDS_BEAD and not bead:
        raise ValueError("%s needs the bead whose question it answers" % word)
    if word in GATE_WORDS and not bead:
        raise ValueError("%s needs the bead the page showed" % word)
    return ("bead:" + bead) if bead else "-", cmd


class NoStoreHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def reply(self, code, obj):
        out = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def ports(self):
        port = self.server.server_address[1]
        off = os.environ.get("FRAMER_PORT_OFFSET", "")
        return {port} | ({port + int(off)} if off.isdigit() else set())

    def local(self, value, scheme):
        hosts = {"%s%s:%d" % (scheme, h, p) for h in ("localhost", "127.0.0.1") for p in self.ports()}
        return value in hosts

    def token(self):
        try:
            with open(os.path.join(self.directory, ".framer", "logs", "viewer.token"), encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            return ""

    def guard(self, limit):
        """The request body when the token, Origin, Host, type and length pass, else None after a reply."""
        want = self.token()
        if not want or self.headers.get("X-Framer-Token", "") != want:
            return self.reply(403, {"error": "missing or wrong token"})
        if not self.local(self.headers.get("Origin", ""), "http://"):
            return self.reply(403, {"error": "origin not allowed"})
        if not self.local(self.headers.get("Host", ""), ""):
            return self.reply(403, {"error": "host not allowed"})
        if (self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json"):
            return self.reply(415, {"error": "send application/json"})
        try:
            n = int(self.headers.get("Content-Length", ""))
        except ValueError:
            return self.reply(411, {"error": "length required"})
        if n < 0 or n > limit:
            return self.reply(413, {"error": "body too large"})
        try:
            return self.rfile.read(n).decode("utf-8")
        except UnicodeDecodeError:
            return self.reply(400, {"error": "body isn't UTF-8"})

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == "/.framer/ask":
            return self.ask()
        if path != "/.framer/inbox":
            return self.reply(404, {"error": "no such endpoint"})
        body = self.guard(MAX_BODY)
        if body is None:
            return
        try:
            target, cmd = check(body)
        except ValueError as e:
            return self.reply(400, {"error": str(e)})
        path = os.path.join(self.directory, ".framer", "inbox.tsv")
        try:
            fd = os.open(path, os.O_RDWR | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW, 0o644)
        except OSError:
            return self.reply(500, {"error": "inbox not writable"})
        with os.fdopen(fd, "r+", encoding="utf-8") as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            f.seek(0)
            cid = "c%d" % (sum(1 for _ in f) + 1)
            line = "%s\t%s\t%s\t%s\n" % (cid, time.strftime("%Y-%m-%dT%H:%M:%S"), target, cmd)
            f.write(line)
            f.flush()
        return self.reply(200, {"id": cid, "line": line.rstrip("\n")})

    def ask(self):
        body = self.guard(ASK_BODY)
        if body is None:
            return
        ask = ask_module()
        try:
            q, view = ask.parse_request(json.loads(body))
        except ValueError as e:
            return self.reply(400, {"error": str(e)})
        analyst = ANALYST.get(self.directory)
        if not analyst.lock.acquire(blocking=False):
            return self.reply(409, {"error": "the analyst is answering another question"})
        try:
            self.send_response(200)
            self.send_header("Content-Type", "application/x-ndjson")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()

            def emit(ev):
                try:
                    self.wfile.write((json.dumps(ev) + "\n").encode())
                    self.wfile.flush()
                except OSError:
                    pass
            ask.handle(self.directory, analyst, q, view, emit)
        finally:
            analyst.lock.release()


def ask_module():
    """ask.py beside this file, loaded on the first question."""
    if "ask" not in sys.modules:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import ask
    return ask


class Analysts:
    """One analyst per served root, so one per run."""

    def __init__(self):
        self.lock = threading.Lock()
        self.by_root = {}

    def get(self, root):
        with self.lock:
            if root not in self.by_root:
                self.by_root[root] = ask_module().Analyst(root)
            return self.by_root[root]


ANALYST = Analysts()


if __name__ == "__main__":
    if sys.argv[1:] == ["--commands"]:
        print("\n".join(COMMANDS))
        sys.exit(0)
    if len(sys.argv) != 4:
        sys.exit(__doc__.split("\n\n")[1])
    port, bind, root = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    http.server.test(
        HandlerClass=functools.partial(NoStoreHandler, directory=root),
        port=port,
        bind=bind,
    )

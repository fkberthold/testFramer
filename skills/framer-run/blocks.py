"""Blocks: one list of what's stuck, answered from the page (testFramer-6w8.5).

usage: blocks.py raise <root> <kind> <text...> [--options a,b] [--source s] [--retry CMD]
       blocks.py clear <root> <id> | --kind K [--source S]
       blocks.py list <root> [--all]
       blocks.py answer <root> <block-id> [--inbox ID] <words...>
       blocks.py event <root> <kind> <text...>

.framer/blocks.tsv holds one row per block:
"<id> TAB <epoch> TAB <source> TAB <kind> TAB <state> TAB <options> TAB <text>",
options comma-separated, state open, answered, cleared or skipped. This
file is its one writer. framer.sh block calls it, and health.py imports it.
Each change rewrites the file whole under logs/blocks.lock and moves it
into place, so the page never reads half a file.

A raise is idempotent per kind and source. The same open block gets its
new text, not a new row. A skipped one stays skipped until its cause
clears. An answered one holds a new raise while its retry runs, or for
FRAMER_BLOCK_GRACE seconds (default 300) after the answer, so a restart or
a rerun has time to land. A retry command, from rig scripts only, goes to
logs/blocks/<id>.retry. The page sends only the word retry, never a
command.

A source of bead:<id> marks the question a needs-frank bead asks. health.py
mirrors each one, and the page answers it with answer or drop aimed at
that bead, so it goes through the desk's own answer and drop. Other
sources must not start with bead:.

answer takes the page's words for one block and prints one reply line. It
always exits 0, since the desk shows the line as the reply. retry reruns
the stored command detached from the root, skip hides the block, restart
runs framer.sh session restart, and other words go to the steward,
steward.py submit, when it's installed.
"""
import fcntl
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
KIND = re.compile(r"[a-z][a-z0-9-]{0,39}")
SOURCE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]{0,119}")
OPTION = re.compile(r"[a-z][a-z0-9-]{0,19}")
ID = re.compile(r"[A-Za-z0-9_-]{1,40}")
STATES = ("open", "answered", "cleared", "skipped")
COLS = ("id", "epoch", "source", "kind", "state", "options", "text")


class Usage(Exception):
    pass


def framer(root):
    return os.path.join(root, ".framer")


def path(root, *parts):
    return os.path.join(framer(root), *parts)


def flat(text, n=400):
    """One line of at most n characters: no tab, newline or carriage return."""
    return re.sub(r"[\t\r\n]+", " ", text).strip()[:n]


def read_rows(root):
    rows = []
    try:
        with open(path(root, "blocks.tsv"), encoding="utf-8") as f:
            for line in f:
                cells = line.rstrip("\n").split("\t")
                if len(cells) == len(COLS):
                    rows.append(dict(zip(COLS, cells)))
    except OSError:
        pass
    return rows


def write_rows(root, rows):
    tmp = path(root, "blocks.tsv.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        for r in rows:
            f.write("\t".join(r[c] for c in COLS) + "\n")
    os.replace(tmp, path(root, "blocks.tsv"))


class Locked:
    """The rows under logs/blocks.lock. save() writes them back."""

    def __init__(self, root):
        self.root = root

    def __enter__(self):
        os.makedirs(path(self.root, "logs", "blocks"), exist_ok=True)
        self.fd = open(path(self.root, "logs", "blocks.lock"), "a")
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        self.rows = read_rows(self.root)
        return self

    def save(self):
        write_rows(self.root, self.rows)

    def __exit__(self, *exc):
        self.fd.close()


def block_file(root, bid, ext):
    return path(root, "logs", "blocks", "%s.%s" % (bid, ext))


def pid_alive(pid_file):
    try:
        pid = int(open(pid_file).read().strip())
        os.kill(pid, 0)
        return True
    except (OSError, ValueError):
        return False


def event(root, kind, text):
    """Append one line to events.tsv: framer.sh event once it has one, else the same line here."""
    sh = os.path.join(HERE, "framer.sh")
    try:
        has = "\n  event) " in open(sh, encoding="utf-8").read()
    except OSError:
        has = False
    if has:
        subprocess.run(["bash", sh, "event", kind, text], cwd=root, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=30, check=False)
        return
    # The desk's line format, "<epoch> TAB <event-id> TAB <kind> TAB <text>".
    fd = os.open(path(root, "events.tsv"), os.O_RDWR | os.O_APPEND | os.O_CREAT, 0o644)
    with os.fdopen(fd, "r+", encoding="utf-8") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        n = sum(1 for _ in f) + 1
        f.write("%d\te%d\t%s\t%s\n" % (time.time(), n, kind, flat(text, 300)))


def latest(rows, kind, source):
    for r in reversed(rows):
        if r["kind"] == kind and r["source"] == source:
            return r
    return None


def held(root, r):
    """Why an answered row holds a new raise, or None."""
    if pid_alive(block_file(root, r["id"], "pid")):
        return "retrying"
    try:
        age = time.time() - os.path.getmtime(block_file(root, r["id"], "answer"))
    except OSError:
        return None
    grace = float(os.environ.get("FRAMER_BLOCK_GRACE", "300") or 0)
    return "answered" if age < grace else None


def raise_block(root, kind, text, options=None, source="rig", retry=None):
    """Raise or update one block. Returns (id, what): raised, updated, unchanged, skipped, retrying or answered."""
    if not KIND.fullmatch(kind or ""):
        raise Usage("kind must be lower-case letters, digits and dashes: %r" % kind)
    if not SOURCE.fullmatch(source or ""):
        raise Usage("source must be letters, digits and ._:/-: %r" % source)
    text = flat(text or "")
    if not text:
        raise Usage("a block needs text")
    if options is None:
        options = ["retry", "skip"] if retry else ["skip"]
    if not options or len(options) > 6 or not all(OPTION.fullmatch(o) for o in options):
        raise Usage("options must be up to 6 lower-case words: %r" % ",".join(options))
    opts = ",".join(options)
    with Locked(root) as lk:
        r = latest(lk.rows, kind, source)
        if r and r["state"] == "skipped":
            return r["id"], "skipped"
        if r and r["state"] == "answered":
            why = held(root, r)
            if why:
                return r["id"], why
            r = None
        if r and r["state"] == "open":
            changed = (r["text"], r["options"]) != (text, opts)
            r["text"], r["options"] = text, opts
            put_retry(root, r["id"], retry)
            if changed:
                lk.save()
            return r["id"], "updated" if changed else "unchanged"
        n = max([int(x["id"][1:]) for x in lk.rows if re.fullmatch(r"b\d+", x["id"])] or [0]) + 1
        bid = "b%d" % n
        lk.rows.append({"id": bid, "epoch": "%d" % time.time(), "source": source, "kind": kind,
                        "state": "open", "options": opts, "text": text})
        put_retry(root, bid, retry)
        lk.save()
    event(root, "block-raised", "%s %s: %s" % (bid, kind, text))
    return bid, "raised"


def put_retry(root, bid, retry):
    f = block_file(root, bid, "retry")
    if retry:
        with open(f, "w", encoding="utf-8") as out:
            out.write(retry.rstrip("\n") + "\n")
    elif os.path.exists(f):
        os.remove(f)


def clear(root, bid=None, kind=None, source=None):
    """Clear the block bid, or every block of kind (and source) not yet cleared. Returns the ids cleared."""
    done = []
    with Locked(root) as lk:
        for r in lk.rows:
            if r["state"] == "cleared":
                continue
            if bid is not None and r["id"] != bid:
                continue
            if bid is None and (r["kind"] != kind or (source is not None and r["source"] != source)):
                continue
            r["state"] = "cleared"
            done.append(r)
        if done:
            lk.save()
    for r in done:
        event(root, "block-cleared", "%s %s" % (r["id"], r["kind"]))
    return [r["id"] for r in done]


def open_rows(root):
    return [r for r in read_rows(root) if r["state"] == "open"]


def mark(root, bid, state, words):
    with Locked(root) as lk:
        for r in lk.rows:
            if r["id"] == bid:
                r["state"] = state
        lk.save()
    with open(block_file(root, bid, "answer"), "w", encoding="utf-8") as f:
        f.write(words + "\n")


def answer(root, bid, words, inbox="-"):
    """The one reply line for the page's words on block bid."""
    r = None
    if ID.fullmatch(bid):
        r = next((x for x in read_rows(root) if x["id"] == bid), None)
    if r is None:
        return "No block %s. Nothing done." % bid
    if r["state"] != "open":
        return "%s is already %s. Nothing done." % (bid, r["state"])
    said = flat(" ".join(words), 300)
    if not said:
        return "%s: say retry, skip, restart or what the run should do." % bid
    if r["kind"] == "needs-frank":
        bead = r["source"].split(":", 1)[-1]
        return "%s is a question for %s. Use its Answer or Drop box, which goes to that bead." % (bid, bead)
    if said == "retry":
        try:
            cmd = open(block_file(root, bid, "retry"), encoding="utf-8").read().strip()
        except OSError:
            cmd = ""
        if not cmd:
            return "%s has no retry. Press skip, or type what the run should do." % bid
        with open(block_file(root, bid, "log"), "a") as log:
            p = subprocess.Popen(["bash", "-c", cmd], cwd=root, stdin=subprocess.DEVNULL, stdout=log,
                                 stderr=subprocess.STDOUT, start_new_session=True)
        with open(block_file(root, bid, "pid"), "w") as f:
            f.write("%d\n" % p.pid)
        mark(root, bid, "answered", said)
        event(root, "block-answered", "%s retry" % bid)
        return "Retrying %s: %s. Its log is .framer/logs/blocks/%s.log" % (bid, flat(cmd, 160), bid)
    if said == "skip":
        mark(root, bid, "skipped", said)
        event(root, "block-answered", "%s skip" % bid)
        return "Skipped %s. It comes back only if its cause clears and returns." % bid
    if said == "restart":
        try:
            p = subprocess.run(["bash", os.path.join(HERE, "framer.sh"), "session", "restart"], cwd=root,
                               stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120)
            # Its last stdout line, so a warning on stderr never becomes the reply.
            out = p.stdout.strip().splitlines() or p.stderr.strip().splitlines()
            rc = p.returncode
        except subprocess.TimeoutExpired:
            out, rc = ["no answer in 120 s"], 1
        last = re.sub(r"^session: ", "", flat(out[-1] if out else "", 200))
        if rc != 0:
            return "The restart failed: %s. %s stays open." % (last or "no output", bid)
        mark(root, bid, "answered", said)
        event(root, "block-answered", "%s restart" % bid)
        return "Restarted the session: %s" % last
    steward = os.path.join(HERE, "steward.py")
    if not os.path.isfile(steward):
        return "The steward isn't installed, so typed words can't act yet. Press retry, skip or restart."
    try:
        p = subprocess.run([sys.executable, steward, "submit", root, inbox, "block:" + bid] + said.split(" "),
                           cwd=root, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
        rc, out = p.returncode, p.stdout.strip().splitlines() or p.stderr.strip().splitlines()
    except subprocess.TimeoutExpired:
        rc, out = 1, ["no answer in 30 s"]
    if rc != 0:
        return "The steward didn't take it: %s. %s stays open." % (flat(out[-1] if out else "no output", 200), bid)
    mark(root, bid, "answered", said)
    event(root, "block-answered", "%s steward: %s" % (bid, said))
    return "Sent to the steward: %s" % said


def take_flags(args, names):
    """Split --name value pairs out of args. Returns (flags, the rest)."""
    flags, rest, i = {}, [], 0
    while i < len(args):
        if args[i] in names:
            if i + 1 >= len(args):
                raise Usage("%s needs a value" % args[i])
            flags[args[i]] = args[i + 1]
            i += 2
        else:
            rest.append(args[i])
            i += 1
    return flags, rest


def main(argv):
    if len(argv) < 2:
        raise Usage("a command and the root")
    cmd, root, args = argv[0], os.path.abspath(argv[1]), argv[2:]
    if not os.path.isdir(framer(root)):
        raise Usage("no .framer under %s" % root)
    if cmd == "raise":
        flags, rest = take_flags(args, ("--options", "--source", "--retry"))
        if len(rest) < 2:
            raise Usage("raise takes a kind and text")
        opts = flags.get("--options")
        bid, what = raise_block(root, rest[0], " ".join(rest[1:]), opts.split(",") if opts is not None else None,
                                flags.get("--source", "rig"), flags.get("--retry"))
        print(bid, what)
        return 0
    if cmd == "clear":
        flags, rest = take_flags(args, ("--kind", "--source"))
        if len(rest) == 1 and not flags:
            got = clear(root, bid=rest[0])
            if not got and not any(r["id"] == rest[0] for r in read_rows(root)):
                print("blocks.py: no block %s" % rest[0], file=sys.stderr)
                return 1
        elif not rest and "--kind" in flags:
            got = clear(root, kind=flags["--kind"], source=flags.get("--source"))
        else:
            raise Usage("clear takes an id, or --kind K [--source S]")
        for bid in got:
            print(bid, "cleared")
        return 0
    if cmd == "list":
        if args not in ([], ["--all"]):
            raise Usage("list takes only --all")
        rows = read_rows(root) if args else open_rows(root)
        for r in rows:
            print(" ".join([r["id"]] + ([r["state"]] if args else []) + [r["kind"], r["source"], r["options"], r["text"]]))
        return 0
    if cmd == "answer":
        if not args:
            raise Usage("answer takes a block id and words")
        bid, words = args[0], args[1:]
        inbox = os.environ.get("FRAMER_INBOX_ID") or "-"
        if words[:1] == ["--inbox"] and len(words) >= 2:
            inbox, words = words[1], words[2:]
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,40}", inbox):
            inbox = "-"
        print(answer(root, bid, words, inbox))
        return 0
    if cmd == "event":
        # One events.tsv line, for session.sh, the same way blocks log theirs.
        if len(args) < 2 or not KIND.fullmatch(args[0]):
            raise Usage("event takes a kind and text")
        event(root, args[0], " ".join(args[1:]))
        return 0
    raise Usage("unknown command %s" % cmd)


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Usage as e:
        print("blocks.py: %s" % e, file=sys.stderr)
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        sys.exit(2)

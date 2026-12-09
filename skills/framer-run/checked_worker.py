"""One worker for checked.py: runs pytest jobs with one probe on, each in a fork.

usage: python checked_worker.py MODULE...    (the SUT's python, PYTHONPATH set by checked.py)

It imports pytest, framer_probe and the instrumented MODULEs once, then
reads one JSON job a line on stdin and forks a child for each. The child
starts a new session, turns the probe on, caps its memory, sends its
output to the job's log and runs pytest.main on the job's tests. The
parent waits up to the job's timeout, kills the child's group past it, and
prints one JSON line: the job id, exit, timeout, seconds and the outcome
file the plugin wrote. A fork after the imports starts each run in well
under a second where a fresh interpreter takes seconds to import pandas.
With --spawn, or when fork isn't there, each job runs a fresh python.

A job: {"id", "probe" ("" for none), "rec" (record file, optional),
"out" (outcome file), "cwd", "args" (pytest args), "timeout", "log", "mem_mb",
"stop" (optional: "deliberate" ends the run at the first deliberate catch)}.
"""
import importlib
import json
import os
import resource
import signal
import subprocess
import sys
import time


def vm_size_bytes():
    try:
        with open("/proc/self/status", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("VmSize:"):
                    return int(line.split()[1]) * 1024
    except OSError:
        pass
    return 0


def child(job):
    os.setsid()
    try:
        fd = os.open(job["log"], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
        os.dup2(fd, 1)
        os.dup2(fd, 2)
        os.close(fd)
        nul = os.open(os.devnull, os.O_RDONLY)
        os.dup2(nul, 0)
        mem = int(job.get("mem_mb") or 0)
        if mem:
            cap = vm_size_bytes() + mem * 1024 * 1024
            resource.setrlimit(resource.RLIMIT_AS, (cap, cap))
        os.chdir(job["cwd"])
        for k in ("FRAMER_PROBE", "FRAMER_PROBE_REC", "FRAMER_PROBE_OUT", "FRAMER_PROBE_TEST", "FRAMER_PROBE_STOP"):
            os.environ.pop(k, None)
        if job.get("probe"):
            os.environ["FRAMER_PROBE"] = job["probe"]
        if job.get("stop"):
            os.environ["FRAMER_PROBE_STOP"] = job["stop"]
        if job.get("rec"):
            os.environ["FRAMER_PROBE_REC"] = job["rec"]
        else:
            os.environ["FRAMER_PROBE_OUT"] = job["out"]
        import framer_probe
        framer_probe._activate(job.get("probe") or "")
        import pytest
        sys.argv = ["pytest"]
        rc = pytest.main(list(job["args"]))
        sys.stdout.flush()
        sys.stderr.flush()
        os._exit(int(rc) if isinstance(rc, int) else 1)
    except BaseException as e:  # noqa: BLE001 - a child must never return into the server loop
        try:
            os.write(2, ("checked_worker: %r\n" % (e,)).encode())
        finally:
            os._exit(3)


def wait_fork(pid, timeout):
    t0 = time.monotonic()
    while True:
        done, status = os.waitpid(pid, os.WNOHANG)
        if done:
            return os.waitstatus_to_exitcode(status), False
        if time.monotonic() - t0 > timeout:
            try:
                os.killpg(pid, signal.SIGKILL)
            except OSError:
                pass
            os.waitpid(pid, 0)
            return -9, True
        time.sleep(0.02)


def run_spawn(job):
    env = dict(os.environ)
    for k in ("FRAMER_PROBE", "FRAMER_PROBE_REC", "FRAMER_PROBE_OUT", "FRAMER_PROBE_TEST", "FRAMER_PROBE_STOP"):
        env.pop(k, None)
    if job.get("probe"):
        env["FRAMER_PROBE"] = job["probe"]
    if job.get("stop"):
        env["FRAMER_PROBE_STOP"] = job["stop"]
    if job.get("rec"):
        env["FRAMER_PROBE_REC"] = job["rec"]
    else:
        env["FRAMER_PROBE_OUT"] = job["out"]
    mem = int(job.get("mem_mb") or 0)

    def limit():
        os.setsid()
        if mem:
            cap = 2 * 1024 * 1024 * 1024 + mem * 1024 * 1024
            resource.setrlimit(resource.RLIMIT_AS, (cap, cap))

    with open(job["log"], "w") as log:
        p = subprocess.Popen([sys.executable, "-m", "pytest"] + list(job["args"]), cwd=job["cwd"], env=env,
                             stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, preexec_fn=limit)
        try:
            return p.wait(timeout=job["timeout"]), False
        except subprocess.TimeoutExpired:
            try:
                os.killpg(p.pid, signal.SIGKILL)
            except OSError:
                pass
            p.wait()
            return -9, True


def main(argv):
    spawn = "--spawn" in argv or not hasattr(os, "fork")
    mods = [a for a in argv if not a.startswith("--")]
    sys.dont_write_bytecode = True
    loaded, failed = [], []
    if not spawn:
        import pytest  # noqa: F401 - imported once, before any fork
        import framer_probe  # noqa: F401
        for m in mods:
            try:
                importlib.import_module(m)
                loaded.append(m)
            except BaseException as e:  # noqa: BLE001 - a module that won't import here imports in the child
                failed.append("%s: %s" % (m, type(e).__name__))
    print(json.dumps({"ready": True, "fork": not spawn, "loaded": loaded, "failed": failed}), flush=True)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        job = json.loads(line)
        t0 = time.monotonic()
        if spawn:
            rc, to = run_spawn(job)
        else:
            sys.stdout.flush()
            pid = os.fork()
            if pid == 0:
                child(job)
            rc, to = wait_fork(pid, job["timeout"])
        print(json.dumps({"id": job["id"], "exit": rc, "timeout": to, "secs": round(time.monotonic() - t0, 3)}),
              flush=True)
    return 0


if __name__ == "__main__":
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    sys.exit(main(sys.argv[1:]))

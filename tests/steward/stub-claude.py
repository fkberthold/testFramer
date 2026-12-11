#!/usr/bin/env python3
"""A stand-in for claude -p --input-format stream-json, for skills/framer-run/steward.bats.

It writes its arguments to $STUB_DIR/argv, one a line, its environment's
CLAUDE* names to $STUB_DIR/env, its pid to $STUB_DIR/pid, and each prompt
it gets to $STUB_DIR/prompts. For each user message it runs
$STUB_DIR/on-prompt when that file exists, with the prompt on stdin, in
its own working dir and environment, the way the real session runs the
steward's act commands. That script's stdout is the answer. Each result
costs $0.0100 more than the last. A prompt that holds SLEEP gets no answer
until an interrupt.
"""
import json
import os
import subprocess
import sys

D = os.environ["STUB_DIR"]
with open(os.path.join(D, "argv"), "w") as f:
    f.write("\n".join(sys.argv[1:]) + "\n")
with open(os.path.join(D, "env"), "w") as f:
    f.write("\n".join(sorted(k for k in os.environ if k.startswith("CLAUDE"))) + "\n")
with open(os.path.join(D, "pid"), "a") as f:
    f.write("%d\n" % os.getpid())

total, turn = 0.0, 0


def out(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def result(text, error=None):
    global total
    total += 0.01
    out({"type": "result", "subtype": error or "success", "is_error": bool(error), "result": text,
         "total_cost_usd": round(total, 4), "duration_ms": 5, "num_turns": 1,
         "usage": {"input_tokens": 10, "output_tokens": 20, "cache_read_input_tokens": 300,
                   "cache_creation_input_tokens": 40},
         "permission_denials": []})


out({"type": "system", "subtype": "init", "tools": ["Bash", "Glob", "Grep", "Read"], "permissionMode": "dontAsk"})
for line in sys.stdin:
    msg = json.loads(line)
    if msg.get("type") == "control_request":
        result("", "error_during_execution")
        continue
    turn += 1
    prompt = msg["message"]["content"]
    with open(os.path.join(D, "prompts"), "a") as f:
        f.write(prompt + "\n\x1e\n")
    if "SLEEP" in prompt:
        continue
    script = os.path.join(D, "on-prompt")
    answer = "ok"
    if os.path.exists(script):
        r = subprocess.run([script], input=prompt, capture_output=True, text=True)
        answer = r.stdout
        with open(os.path.join(D, "on-prompt.err"), "a") as f:
            f.write(r.stderr)
    out({"type": "assistant", "message": {"id": "m%d" % turn, "content": [
        {"type": "tool_use", "name": "Bash", "input": {"command": "python3 .claude/skills/framer-run/steward.py act reply ..."}},
        {"type": "text", "text": answer}], "usage": {"output_tokens": 20}}})
    result(answer)

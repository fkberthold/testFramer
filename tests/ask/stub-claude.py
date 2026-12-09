#!/usr/bin/env python3
"""A stand-in for claude -p --input-format stream-json, for tests/ask.bats.

It writes its arguments to $STUB_DIR/argv, one a line, its environment's
CLAUDE* names to $STUB_DIR/env, and each prompt it gets to
$STUB_DIR/prompts. Each user message gets the answer in $STUB_DIR/answer
(or a default) as text deltas, an assistant message and a result that
costs $0.0100 more than the last. A prompt that holds SLEEP gets no answer
until an interrupt. One that holds TOKENS reports 99999 output tokens, then
waits for an interrupt.
"""
import json
import os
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
         "permission_denials": [{"tool_name": "Write", "tool_use_id": "x", "tool_input": {}}] if "WRITE" in last else []})


last = ""
out({"type": "system", "subtype": "init", "tools": ["Bash", "Glob", "Grep", "Read"], "permissionMode": "dontAsk"})
for line in sys.stdin:
    msg = json.loads(line)
    if msg.get("type") == "control_request":
        result("", "error_during_execution")
        continue
    turn += 1
    last = msg["message"]["content"]
    with open(os.path.join(D, "prompts"), "a") as f:
        f.write(last + "\n\x1e\n")
    if "SLEEP" in last:
        continue
    if "TOKENS" in last:
        out({"type": "assistant", "message": {"id": "m%d" % turn, "content": [{"type": "text", "text": "long"}],
                                              "usage": {"output_tokens": 99999}}})
        continue
    try:
        answer = open(os.path.join(D, "answer"), encoding="utf-8").read()
    except OSError:
        answer = "m1 survived because no test checks 5 itself.\n\nPROPOSE: test m1 no test holds the boundary at 5\n"
    for i in range(0, len(answer), 16):
        out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": answer[i:i + 16]}}})
    out({"type": "assistant", "message": {"id": "m%d" % turn, "content": [
        {"type": "tool_use", "name": "Read", "input": {"file_path": "sut/pkg/orders.py"}},
        {"type": "text", "text": answer}], "usage": {"output_tokens": 20}}})
    result(answer)

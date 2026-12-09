"""Add broken stops to an export's tour/steps.js, for export.bats's check test (testFramer-9hl).

usage: add-steps.py <out>/tour/steps.js"""
import json
import re
import sys

p = sys.argv[1]
with open(p, encoding="utf-8") as f:
    data = json.loads(re.search(r"= (\{.*\});\s*$", f.read(), re.S).group(1))
base = {"page": "report", "route": "top", "title": "T", "text": "Plain words."}
data["steps"] += [dict(base, id="noanchor", anchor="report:nowhere"),
                  dict(base, id="nofact", anchor="report:headline", text="{x.y: no such fact}"),
                  dict(base, id="badroute", page="viewer", anchor="viewer:test-why", route="explore/test/nope"),
                  dict(base, id="nosection", page="viewer", anchor="viewer:PRESENT/gone", route="PRESENT/gone"),
                  dict(base, id="jargon", anchor="report:headline", text="Each survivor lived.")]
with open(p, "w", encoding="utf-8") as f:
    f.write("window.FRAMER_TOUR = %s;\n" % json.dumps(data))

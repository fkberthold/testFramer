"""The code under test: fetch a rate with a 2 s timeout and report what happened.

usage: python client.py <url>
Prints "ok <body> in <ms> ms" or "<error class> in <ms> ms", and exits 0 or 1.
"""

import sys
import time
import urllib.request

start = time.monotonic()
try:
    with urllib.request.urlopen(sys.argv[1], timeout=2) as response:
        body = response.read().decode()
    outcome, code = f"ok {body}", 0
except Exception as err:
    reason = getattr(err, "reason", None)
    outcome, code = type(reason if isinstance(reason, Exception) else err).__name__, 1
print(f"{outcome} in {int((time.monotonic() - start) * 1000)} ms")
sys.exit(code)

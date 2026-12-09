"""A small JSON API with an OpenAPI spec, for schema-driven tests.

GET /split?total=10.00&people=3 returns {"shares": ["3.34", "3.33", "3.33"]}.
GET /openapi.json returns the spec. It has two planted bugs for the tools to
find: an empty total raises a 500, and one person gets a bare string.
"""

import json
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

SPEC = (Path(__file__).parent / "openapi.json").read_bytes()
AMOUNT = re.compile(r"(\d+)(?:\.(\d{1,2}))?")


def split(query: str) -> tuple[int, object]:
    fields = parse_qs(query, keep_blank_values=True)
    total = fields.get("total", [None])[0]
    people = fields.get("people", [None])[0]
    if total is None or people is None:
        return 400, {"error": "total and people are required"}
    # Planted bug: an empty total reaches int("") and raises.
    match = AMOUNT.fullmatch(total) if total else None
    if total and match is None:
        return 400, {"error": f"not an amount: {total!r}"}
    dollars, cents = match.groups() if match else ("", "0")
    cents_total = int(dollars) * 100 + int((cents or "0").ljust(2, "0"))
    if not people.isdigit() or int(people) < 1:
        return 400, {"error": "people must be a whole number of at least 1"}
    n = int(people)
    base, extra = divmod(cents_total, n)
    shares = [f"{(base + (i < extra)) // 100}.{(base + (i < extra)) % 100:02d}" for i in range(n)]
    # Planted bug: the spec says an array, one person gets a string.
    return 200, {"shares": shares[0] if n == 1 else shares}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/openapi.json":
            self._send(200, SPEC)
            return
        if url.path == "/split":
            try:
                status, body = split(url.query)
            except Exception as err:  # the server error a client sees
                status, body = 500, {"error": type(err).__name__}
        else:
            status, body = 404, {"error": "not found"}
        self._send(status, json.dumps(body).encode())

    def _send(self, status: int, payload: bytes):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, format, *args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()

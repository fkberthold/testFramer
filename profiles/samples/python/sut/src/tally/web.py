"""HTTP API: GET /split?total=10.00&people=3 returns the shares as JSON."""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

from tally.core import format_amount, parse_amount, split


def handle(query: str) -> tuple[int, dict]:
    """Answer a /split query string with a status code and a JSON body."""
    fields = parse_qs(query)
    try:
        total = parse_amount(fields["total"][0])
        people = int(fields["people"][0])
        shares = split(total, people)
    except (KeyError, ValueError) as err:
        return 400, {"error": str(err)}
    return 200, {"shares": [format_amount(s) for s in shares]}


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/split":
            status, body = handle(url.query)
        else:
            status, body = 404, {"error": "not found"}
        payload = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, format, *args):
        pass


def make_server(host: str, port: int) -> ThreadingHTTPServer:
    return ThreadingHTTPServer((host, port), _Handler)

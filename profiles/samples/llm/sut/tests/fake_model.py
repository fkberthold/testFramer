"""A fake Messages API server for tests. No model is called.

It answers POST /v1/messages with a reply in the API's response shape. Each
reply is picked from `replies` with a seeded random generator, so a test can
feed the SUT several valid phrasings of one answer. Set `status` to make
every call fail with that HTTP status. Port 0 picks a free port.
"""

import json
import random
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def message_body(text: str, n: int = 0) -> dict:
    """A Messages API response holding one text block."""
    return {
        "id": f"msg_fake_{n}",
        "type": "message",
        "role": "assistant",
        "model": "fake",
        "content": [{"type": "text", "text": text}],
        "stop_reason": "end_turn",
        "stop_sequence": None,
        "usage": {"input_tokens": 10, "output_tokens": 10},
    }


class FakeModel:
    def __init__(self, replies: list[str], seed: int = 0, port: int = 0):
        self.replies = replies
        self.random = random.Random(seed)
        self.status = 200
        self.requests: list[dict] = []
        self._server = ThreadingHTTPServer(("127.0.0.1", port), self._handler())
        self.url = f"http://127.0.0.1:{self._server.server_address[1]}"

    def start(self) -> "FakeModel":
        threading.Thread(target=self._server.serve_forever, daemon=True).start()
        return self

    def stop(self) -> None:
        self._server.shutdown()
        self._server.server_close()

    def _handler(self):
        fake = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                length = int(self.headers.get("Content-Length", 0))
                fake.requests.append(json.loads(self.rfile.read(length) or b"{}"))
                if fake.status != 200:
                    payload = {"type": "error", "error": {"type": "api_error", "message": "fake failure"}}
                    status = fake.status
                else:
                    payload = message_body(fake.random.choice(fake.replies), len(fake.requests))
                    status = 200
                data = json.dumps(payload).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def log_message(self, format, *args):
                pass

        return Handler


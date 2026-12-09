import threading

import httpx
import pytest

from tally.web import make_server


@pytest.fixture
def base_url():
    # Port 0 lets the OS pick a free port, so parallel runs don't collide.
    server = make_server("127.0.0.1", 0)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{server.server_port}"
    server.shutdown()
    server.server_close()


def test_split_endpoint_returns_json(base_url):
    response = httpx.get(f"{base_url}/split", params={"total": "10.00", "people": "3"})
    assert response.status_code == 200
    assert response.json() == {"shares": ["3.34", "3.33", "3.33"]}


def test_unknown_path_is_404(base_url):
    assert httpx.get(f"{base_url}/nope").status_code == 404

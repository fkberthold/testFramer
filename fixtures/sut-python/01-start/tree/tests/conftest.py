import pytest
from fastapi.testclient import TestClient

from kiosk.app import create_app


@pytest.fixture
def client(tmp_path):
    with TestClient(create_app(tmp_path / "kiosk.db")) as c:
        yield c

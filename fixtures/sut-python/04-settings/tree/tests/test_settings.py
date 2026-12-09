DEFAULTS = {"store_name": "Kiosk", "currency": "USD", "low_stock_threshold": 5}


def test_defaults(client):
    assert client.get("/settings").json() == DEFAULTS


def test_partial_update_keeps_the_other_fields(client):
    r = client.put("/settings", json={"store_name": "Lobby Kiosk"})
    assert r.status_code == 200
    assert r.json() == {**DEFAULTS, "store_name": "Lobby Kiosk"}
    assert client.get("/settings").json()["store_name"] == "Lobby Kiosk"


def test_null_keeps_the_value(client):
    client.put("/settings", json={"currency": "EUR"})
    assert client.put("/settings", json={"currency": None}).json()["currency"] == "EUR"


def test_unknown_field_is_rejected(client):
    assert client.put("/settings", json={"colour": "blue"}).status_code == 422
    assert client.get("/settings").json() == DEFAULTS


def test_currency_must_be_three_capitals(client):
    assert client.put("/settings", json={"currency": "usd"}).status_code == 422

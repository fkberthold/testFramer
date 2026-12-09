def test_health(client):
    assert client.get("/health").json() == {"status": "ok"}


def test_lists_demo_products_in_id_order(client):
    names = [p["name"] for p in client.get("/products").json()]
    assert names == ["Coffee", "Bagel", "Orange juice", "Muffin"]


def test_lists_out_of_stock_products_too(client):
    muffin = client.get("/products/4").json()
    assert muffin["stock"] == 0
    assert muffin in client.get("/products").json()


def test_formats_the_price(client):
    coffee = client.get("/products/1").json()
    assert coffee["price_cents"] == 250
    assert coffee["price"] == "$2.50"


def test_unknown_product_is_404(client):
    assert client.get("/products/99").status_code == 404

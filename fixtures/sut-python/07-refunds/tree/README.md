# kiosk

A small store service. Staff accounts are prepaid. An order spends the
account's balance and takes the items out of stock. A refund reverses
both.

## Run it

Needs Python 3.11 or later and [uv](https://docs.astral.sh/uv/).

    uv sync
    uv run uvicorn kiosk.app:create_app --factory --port 8000

Then `curl localhost:8000/products`.

The service keeps its data in SQLite at `kiosk.db` in the working
directory. Set `KIOSK_DB` to put it somewhere else. An empty database gets
demo products and two accounts on first start. There are no migrations, so
delete the file after pulling a schema change.

## Test it

    uv run pytest

## Behavior

- Money is integer cents in storage and in the API.
- `GET /products` lists every product, in stock or not, ordered by id.
- An order debits the account by the order total and takes the items out
  of stock, all in one transaction.
- An order the balance can't cover is rejected with 402 and changes
  nothing.
- An order for more than the stock is rejected with 409 and changes
  nothing.
- A refund returns the full total to the account and puts the items back
  in stock. Refunding the same order twice returns 409.
- Settings hold the store name, the display currency and the low-stock
  threshold. A product at or below the threshold shows `low_stock: true`.

The API reference is in [docs/api.md](docs/api.md).

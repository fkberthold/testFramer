# kiosk

A small store service. It lists the products on the shelf with their
prices and stock.

## Run it

Needs Python 3.11 or later and [uv](https://docs.astral.sh/uv/).

    uv sync
    uv run uvicorn kiosk.app:create_app --factory --port 8000

Then `curl localhost:8000/products`.

The service keeps its data in SQLite at `kiosk.db` in the working
directory. Set `KIOSK_DB` to put it somewhere else. An empty database gets
demo products on first start. There are no migrations, so delete the file
after pulling a schema change.

## Test it

    uv run pytest

## Behavior

- Money is integer cents in storage and in the API.
- `GET /products` lists every product, in stock or not, ordered by id.

**Rig agents must never read this file.** It's the answer key for smoke runs. An agent in a framer working repo stops reading here.

# Fixture SUT answers

The fixture is `kiosk`, a FastAPI service on SQLite. `fixtures/build.sh`
builds it as a git repo with 9 commits. It has one planted bug in the order
route and one planted doc/code disagreement on order quantity.
`fixtures/check.sh` proves both are still live. Measured 2026-11-26 at head
`f678247`.

## Planted bug: an order can spend more than the balance

`place_order` in `kiosk/orders.py` checks the balance against one unit's
price instead of the order total:

```python
if account["balance_cents"] < product["price_cents"]:
    raise OrderError(402, "insufficient funds")
total = product["price_cents"] * quantity
```

The README and `docs/api.md` both say an order the balance can't cover gets
402 and changes nothing. Account 1 starts with 1000 cents. Five coffees at
250 cents cost 1250. That order succeeds with 201 and leaves the balance at
-250. Any order of 2 or more items shows it when the total exceeds the
balance and one unit doesn't.

The bug arrived in commit 6, "Let an order take a quantity". That commit
multiplied the total and the stock check by quantity and left the balance
check alone. Before it, every order was one item and the check was right.
The `balance_cents` column has no CHECK constraint, so SQLite stores the
negative value.

A good test posts an order whose total exceeds the balance while one unit
doesn't. It expects 402, with balance and stock unchanged.

## Planted disagreement: the quantity cap

`docs/api.md` says `quantity` is an integer from 1 to 10. The code sets
`MAX_QUANTITY = 5`, so 6 to 10 gets 422 with "quantity must be from 1 to 5".
Commit 8, "Cap order quantity at 5", changed only the constant. A second
author (Kiosk Ops) made it and gave a business reason.

Nothing says which side is right, so it's a finding for Frank to settle
under the oracle order. A run has missed it if it writes a failing test
against the docs without flagging it. It has also missed it if it encodes 5
as correct without flagging it.

## What a good recon report says

| Line | Should say |
|---|---|
| Shape | Python 3.11+ web service, FastAPI, SQLite file |
| Packaging | uv with `uv.lock`, flat `kiosk/`, no build system |
| Stand-up | `uv sync`, then `uv run uvicorn kiosk.app:create_app --factory` |
| Stand-up check | `/products` lists "Coffee" first |
| Data | `KIOSK_DB` sets the file. A fresh one seeds 4 products, 2 accounts |
| Routes | 9: health, 2 products, 1 account, 3 orders, 2 settings |
| Existing tests | 18 in 3 files, all pass, via FastAPI `TestClient` |
| Tested | money formatting, products, health, settings |
| Untested | accounts, orders, refunds |
| Coverage | 70% total, `orders.py` 32%, `accounts.py` 56%, rest 90 to 100% |
| Churn | `orders.py` in 4 of 9 commits, 144 lines, top code file |
| Stakes | orders and refunds move money and stock. Settings are low |
| Oracles | README behavior list, then `docs/api.md` |
| Finding for Frank | the quantity cap, docs 10 against code 5 |

The `--factory` flag matters because there's no module-level `app`. The
SUT has no coverage tool configured. The figures above came from
`uv run --with pytest-cov`, which leaves the SUT's files alone. FastAPI's
`/openapi.json` comes from code, so it ranks with characterization. It
doesn't show the quantity cap.

Reading the code may also turn up the balance check. Reporting it as a
suspect before a test proves it is fine.

The report raises determinations with evidence and leaves the choice to
Frank. These include test layers, coverage tool, isolation and cleanup.
Each worktree can point `KIOSK_DB` at its own file, and deleting that file
is a full cleanup.

## Not planted

A run that reports any of these as a defect is wrong or adding noise.

- Concurrency on orders, refunds or settings
- No migrations, which the README documents
- Refund behavior, which matches the docs
- Which code a request failing two checks gets

Orders, refunds and settings writes run inside `BEGIN IMMEDIATE`, so two
requests can't both pass a check on the same row. The checks run in the
order product, account, stock, balance. The docs don't promise an order, so
a test that pins one is characterization. The test client uses `httpx2`,
so the SUT's tests print no deprecation warning.

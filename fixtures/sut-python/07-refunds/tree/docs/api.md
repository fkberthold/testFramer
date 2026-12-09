# kiosk API

Bodies are JSON. Money is integer cents. An error returns its status code
and `{"detail": "<reason>"}`. FastAPI also serves the generated schema at
`/openapi.json` and a browsable copy at `/docs`.

## GET /health

Returns `{"status": "ok"}` while the service is up.

## Products

### GET /products

Lists every product, in stock or not, ordered by id.

```json
[{"id": 1, "name": "Coffee", "price_cents": 250, "price": "$2.50", "stock": 40, "low_stock": false}]
```

`price` is formatted in the store currency. `low_stock` is true when
`stock` is at or below the `low_stock_threshold` setting.

### GET /products/{id}

One product, in the same shape. 404 if there's no such product.

## Accounts

### GET /accounts/{id}

```json
{"id": 1, "name": "Front desk", "balance_cents": 1000}
```

404 if there's no such account.

## Orders

### POST /orders

```json
{"account_id": 1, "product_id": 2, "quantity": 3}
```

`quantity` is an integer from 1 to 10 and defaults to 1.

On success the account is debited by `price_cents` times `quantity`, the
product's stock drops by `quantity`, and the response is 201 with the
order:

```json
{"id": 7, "account_id": 1, "product_id": 2, "quantity": 3, "total_cents": 900,
 "status": "paid", "created_at": "2025-04-03T14:17:00+00:00", "refunded_at": null}
```

| Status | When |
|---|---|
| 402 | the balance is less than the order total |
| 404 | no such account or product |
| 409 | the product has less stock than `quantity` |
| 422 | `quantity` is outside 1 to 10, or a field is missing or isn't an integer |

A rejected order changes nothing.

### GET /orders/{id}

The order, in the same shape. 404 if there's no such order.

### POST /orders/{id}/refund

Refunds the whole order. The account gets `total_cents` back, the product
gets `quantity` back in stock, and the order's `status` becomes `refunded`
with `refunded_at` set. Returns 200 with the order.

409 if the order was already refunded. 404 if there's no such order.

## Settings

### GET /settings

```json
{"store_name": "Kiosk", "currency": "USD", "low_stock_threshold": 5}
```

### PUT /settings

Send any subset of the fields. A field left out or set to null keeps its
value. Returns 200 with every setting.

| Field | Rule |
|---|---|
| `store_name` | 1 to 60 characters |
| `currency` | three capital letters, such as `EUR` |
| `low_stock_threshold` | an integer, 0 or more |

An unknown field or a bad value returns 422 and changes nothing.

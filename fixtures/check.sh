#!/usr/bin/env bash
# Rig agents must never read this file. It shows the planted bug.
#
# Prove the fixture SUT still matches fixtures/ANSWERS.md. Builds it into a
# temp dir with devbox beside sut/, runs its tests, starts the service and
# checks its routes, the planted bug and the doc disagreement. Prints one
# line per check and exits 1 if any fail. Takes about 20 seconds warm.
# usage: fixtures/check.sh
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scratch=$(mktemp -d)
server=
cleanup() {
  # setsid made the server its own process group, so this stops devbox,
  # uv and uvicorn together. Wait for them before removing their files.
  if [[ -n $server ]] && kill -- "-$server" 2>/dev/null; then
    for ((i = 0; i < 50; i++)); do
      kill -0 -- "-$server" 2>/dev/null || break
      sleep 0.1
    done
  fi
  rm -rf "$scratch"
}
trap cleanup EXIT

failed=0
# check <name> <wanted text> <got>
check() {
  if [[ $3 == *"$2"* ]]; then
    printf 'pass  %s\n' "$1"
  else
    printf 'FAIL  %s\n      wanted %s\n      got    %s\n' "$1" "$2" "$3"
    failed=$((failed + 1))
  fi
}

# http <method> <path> [json body] prints the body, a space and the status.
http() {
  local args=(-s -X "$1" -w ' %{http_code}')
  if [[ -n ${3:-} ]]; then args+=(-H 'content-type: application/json' -d "$3"); fi
  curl "${args[@]}" "http://127.0.0.1:$port$2"
}

"$here/build.sh" "$scratch/sut"
cp "$here/devbox/devbox.json" "$here/devbox/devbox.lock" "$scratch/"
cd "$scratch"

rc=0
out=$(devbox run -- 'cd sut && uv sync --locked -q && uv run --locked pytest -q -p no:cacheprovider' 2>&1) || rc=$?
check "the SUT's own tests pass" "exit 0:" "exit $rc: $(tail -1 <<<"$out")"

# Devbox's Python plugin puts the venv at the root, beside sut/.
port=$(.venv/bin/python -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
setsid devbox run -- "cd sut && KIOSK_DB=$scratch/kiosk.db uv run --locked uvicorn kiosk.app:create_app --factory --port $port" \
  >"$scratch/server.log" 2>&1 &
server=$!
for ((i = 0; i < 150; i++)); do
  curl -sf "http://127.0.0.1:$port/health" >/dev/null && break
  sleep 0.2
done
check "the service starts" '{"status":"ok"} 200' "$(http GET /health)"
check "products list the demo data" '"name":"Coffee"' "$(http GET /products)"

check "an affordable order succeeds" '"total_cents":600,"status":"paid"' \
  "$(http POST /orders '{"account_id": 2, "product_id": 2, "quantity": 2}')"
check "the order debits its total" '"balance_cents":4400' "$(http GET /accounts/2)"

# Planted bug: account 1 has 1000 cents and 5 coffees cost 1250. The docs say
# 402 and no change. The code checks one unit's price, so the order goes through.
check "planted bug: an order over the balance succeeds" '"total_cents":1250,"status":"paid"' \
  "$(http POST /orders '{"account_id": 1, "product_id": 1, "quantity": 5}')"
check "planted bug: the balance goes negative" '"balance_cents":-250' "$(http GET /accounts/1)"

# Planted disagreement: docs/api.md allows 1 to 10, the code caps at 5.
check "planted disagreement: docs allow 10" 'integer from 1 to 10' "$(cat sut/docs/api.md)"
check "planted disagreement: code rejects 8" 'quantity must be from 1 to 5"} 422' \
  "$(http POST /orders '{"account_id": 2, "product_id": 1, "quantity": 8}')"

check "a refund succeeds" '"status":"refunded"' "$(http POST /orders/1/refund)"
check "a second refund is rejected" '409' "$(http POST /orders/1/refund)"
check "settings take a partial update" '"store_name":"Lobby","currency":"USD"' \
  "$(http PUT /settings '{"store_name": "Lobby"}')"

if ((failed > 0)); then
  echo "$failed failed. Server log:"
  cat "$scratch/server.log"
  exit 1
fi
echo "all checks passed"

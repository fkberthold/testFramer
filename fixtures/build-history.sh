#!/usr/bin/env bash
# Build the history fixture: a small Python library whose git history holds
# fix commits with and without tests, issue references, a revert, a merged
# pull request and noise commits. skills/framer-recon/history.bats ranks it.
# usage: fixtures/build-history.sh <dest>
#
# Every file and message is written here, step by step. Pinned identity,
# dates and git config make every build produce the same commit ids. The
# testable fixes, newest first, and what each touched:
#   Fix crash on an unknown discount code (GH-14)  apply_discount, no test
#   Merge pull request #12 (cap the discount)       apply_discount, a test
#   Handle a missing price, closes #9               parse_price, no test
#   Revert "Cache parsed prices"                    parse_price, no test
#   Fix tax rounding to half up (#7 in the body)    tax, no test
#   Fix negative quantity parsing (#5)              parse_qty, a test
#   Fix total for an empty cart (Fixes #3)          total, no test
# The noise: a docstring typo, a README link, a bot commit, a version bump,
# a formatting commit and two features.
#
# shellcheck disable=SC2016 # the Python text holds a literal $
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: fixtures/build-history.sh <dest>" >&2
  exit 2
fi
dest=$1
if [[ -e $dest ]] && [[ ! -d $dest || -n $(ls -A "$dest") ]]; then
  echo "$dest exists and isn't empty" >&2
  exit 1
fi

# Ignore the caller's git config and environment, so signing, hooks, a
# default branch name or an inherited identity can't change the commits.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_TEMPLATE_DIR GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT

created=false
[[ -e $dest ]] || created=true
finished=false
cleanup() {
  $finished && return
  if $created; then rm -rf "$dest"; else find "$dest" -mindepth 1 -delete; fi
  echo "build failed, $dest removed" >&2
}
trap cleanup EXIT

mkdir -p "$dest"
git init -q -b main "$dest"
# setup_framer.sh and the tests clone with --filter. Without this, a local
# clone warns and falls back to a full clone.
git -C "$dest" config uploadpack.allowFilter true

# put <path>: the file's new content on stdin.
put() {
  mkdir -p "$dest/$(dirname "$1")"
  cat > "$dest/$1"
}

# commit <date> <message> [<author>]: stage everything and commit.
commit() {
  local who=${3:-Dana Dev <dana@example.com>} name email
  name=${who% <*}
  email=${who##*<}
  email=${email%>}
  git -C "$dest" add -A
  GIT_AUTHOR_NAME=$name GIT_AUTHOR_EMAIL=$email GIT_AUTHOR_DATE="$1T12:00:00Z" \
    GIT_COMMITTER_NAME=$name GIT_COMMITTER_EMAIL=$email GIT_COMMITTER_DATE="$1T12:00:00Z" \
    git -C "$dest" commit -q -m "$2"
}

cart_head='"""Cart totals for the shop."""
from decimal import ROUND_HALF_UP, Decimal
'

total_v1='

def total(items):
    """Sum price times quantity over the items."""
    first, *rest = items
    s = first["price"] * first["qty"]
    for i in rest:
        s += i["price"] * i["qty"]
    return s
'

total_v2='

def total(items):
    """Sum price times quantity over the items."""
    if not items:
        return 0.0
    first, *rest = items
    s = first["price"] * first["qty"]
    for i in rest:
        s += i["price"] * i["qty"]
    return s
'

total_v3='

def total(items):
    """Sum price times quantity over the cart lines."""
    if not items:
        return 0.0
    first, *rest = items
    s = first["price"] * first["qty"]
    for i in rest:
        s += i["price"] * i["qty"]
    return s
'

tax_v1='

def tax(amount, rate=0.08):
    """Tax on an amount, rounded to cents."""
    return round(amount * rate, 2)
'

tax_v2='

def tax(amount, rate=0.08):
    """Tax on an amount, rounded to cents."""
    cents = Decimal(str(amount)) * Decimal(str(rate))
    return float(cents.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))
'

discount_v1='

CODES = {"HALF": 0.5, "TENOFF": 0.1, "MOST": 0.8}


def apply_discount(amount, code):
    """The amount after a discount code."""
    rate = CODES[code]
    return amount * (1 - rate)
'

discount_v2='

CODES = {"HALF": 0.5, "TENOFF": 0.1, "MOST": 0.8}


def apply_discount(amount, code):
    """The amount after a discount code."""
    rate = min(CODES[code], 0.5)
    return amount * (1 - rate)
'

discount_v3='

CODES = {"HALF": 0.5, "TENOFF": 0.1, "MOST": 0.8}


def apply_discount(amount, code):
    """The amount after a discount code."""
    rate = min(CODES.get(code, 0.0), 0.5)
    return amount * (1 - rate)
'

refund='

def refund(amount, fee=1.0):
    """What the customer gets back after the fee."""
    return amount - fee
'

parse_head='"""Parse order lines."""
'

qty_v1='

def parse_qty(text):
    """A quantity from text, such as "3"."""
    return int(text)
'

qty_v2='

def parse_qty(text):
    """A quantity from text, such as "3". A negative one is an error."""
    n = int(text)
    if n < 0:
        raise ValueError("quantity can'"'"'t be negative")
    return n
'

qty_v3='

def parse_qty(text):
    """A quantity from text, such as "3". A negative one is an error."""
    n = int(text)
    if n < 0:
        raise ValueError( "quantity can'"'"'t be negative" )
    return n
'

price_v1='

def parse_price(text):
    """A price from text, such as "$4.50"."""
    return float(text.lstrip("$"))
'

price_cached='

_cache = {}


def parse_price(text):
    """A price from text, such as "$4.50"."""
    if text not in _cache:
        _cache[text] = float(text.lstrip("$"))
    return _cache[text]
'

price_v2='

def parse_price(text):
    """A price from text, such as "$4.50". An empty one is None."""
    if not text.strip():
        return None
    return float(text.lstrip("$"))
'

readme_v1='# shop

A tiny shop library. See the [guide](docs/guid.md).
'

readme_v2='# shop

A tiny shop library. See the [guide](docs/guide.md).
'

printf '%s' "$cart_head$total_v1$tax_v1" | put shop/cart.py
printf '%s' "$parse_head$qty_v1$price_v1" | put shop/parse.py
printf '__version__ = "1.0"\n' | put shop/__init__.py
put tests/test_cart.py <<'PY'
from shop.cart import total


def test_total():
    assert total([{"price": 2.0, "qty": 3}]) == 6.0
PY
printf '%s' "$readme_v1" | put README.md
printf '# Guide\n\nAdd items, then call total.\n' | put docs/guide.md
commit 2026-01-02 "Start the shop"

printf '%s' "$cart_head$total_v1$tax_v1$discount_v1" | put shop/cart.py
commit 2026-01-05 "Add discount codes"

printf '%s' "$cart_head$total_v2$tax_v1$discount_v1" | put shop/cart.py
commit 2026-01-08 "Fix total for an empty cart

An empty cart crashed the checkout page with a ValueError.

Fixes #3"

printf '%s' "$parse_head$qty_v2$price_v1" | put shop/parse.py
put tests/test_parse.py <<'PY'
import pytest

from shop.parse import parse_qty


def test_negative_quantity():
    with pytest.raises(ValueError):
        parse_qty("-1")
PY
commit 2026-01-11 "Fix negative quantity parsing (#5)

parse_qty now refuses a negative quantity."

printf '%s' "$cart_head$total_v2$tax_v2$discount_v1" | put shop/cart.py
commit 2026-01-14 "Fix tax rounding to half up

Reported in #7. Tax on 1.5625 came out 0.12 where the receipt said 0.13."

printf '%s' "$cart_head$total_v3$tax_v2$discount_v1" | put shop/cart.py
commit 2026-01-16 "Fix typo in docstring"

printf '%s' "$readme_v2" | put README.md
commit 2026-01-18 "Fix README link"

printf '%s' "$parse_head$qty_v2$price_cached" | put shop/parse.py
commit 2026-01-20 "Cache parsed prices"
cached=$(git -C "$dest" rev-parse HEAD)

printf '%s' "$parse_head$qty_v2$price_v1" | put shop/parse.py
commit 2026-01-22 "Revert \"Cache parsed prices\"

This reverts commit $cached.

The cache returned a stale price after a price change."

printf '__version__ = "1.0"\n__deps__ = ["pytest>=9"]\n' | put shop/__init__.py
commit 2026-01-24 "Fix pinned pytest version" "renovate[bot] <bot@renovateapp.com>"

printf '__version__ = "1.1"\n__deps__ = ["pytest>=9"]\n' | put shop/__init__.py
commit 2026-01-26 "Bump version to 1.1"

printf '%s' "$parse_head$qty_v2$price_v2" | put shop/parse.py
commit 2026-01-28 "Handle a missing price, closes #9"

git -C "$dest" checkout -q -b fix-discount-cap
printf '%s' "$cart_head$total_v3$tax_v2$discount_v2" | put shop/cart.py
put tests/test_discount.py <<'PY'
from shop.cart import apply_discount


def test_discount_is_capped_at_half():
    assert apply_discount(100.0, "MOST") == 50.0
PY
commit 2026-01-30 "Cap the discount at 50 percent"
git -C "$dest" checkout -q main
GIT_AUTHOR_NAME="Dana Dev" GIT_AUTHOR_EMAIL=dana@example.com GIT_AUTHOR_DATE=2026-02-01T12:00:00Z \
  GIT_COMMITTER_NAME="Dana Dev" GIT_COMMITTER_EMAIL=dana@example.com GIT_COMMITTER_DATE=2026-02-01T12:00:00Z \
  git -C "$dest" merge -q --no-ff -m "Merge pull request #12 from dana/fix-discount-cap

Cap the discount at 50 percent" fix-discount-cap
git -C "$dest" branch -q -D fix-discount-cap

printf '%s' "$cart_head$total_v3$tax_v2$discount_v3" | put shop/cart.py
commit 2026-02-03 "Fix crash on an unknown discount code (GH-14)"

printf '%s' "$parse_head$qty_v3$price_v2" | put shop/parse.py
commit 2026-02-05 "Fix formatting"

printf '%s' "$cart_head$total_v3$tax_v2$discount_v3$refund" | put shop/cart.py
commit 2026-02-07 "Add a refund helper"

finished=true
echo "built $(git -C "$dest" rev-list --count HEAD) commits in $dest, head $(git -C "$dest" rev-parse --short HEAD)"

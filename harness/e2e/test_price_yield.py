"""Stake 4: price to yield round trip, in years mode and ISDA date mode."""
import math

import pytest

from hypothesis import given, settings
from hypothesis import strategies as st

from bond_pricing import bond_price, bond_yield
from generators import dated_bond, rate, years_bond

# Yields between 0 and 1e-6 hit the pvaf bug pinned below, so the property
# draws them only through that test.
YLD = rate().filter(lambda y: y == 0 or abs(y) >= 1e-6)
BONDS = st.one_of(years_bond(yld=YLD), dated_bond(yld=YLD))


@settings(max_examples=300, deadline=None)
@given(BONDS)
def test_yield_of_the_price_is_the_input_yield(bond):
    """Driver: stake 4, inv-1
    Proves: bond_yield of bond_price's price returns the input yield, every freq, years and date mode, yield 0 and on-coupon settles included
    Oracle: inv-1, doc-14
    Kind: spec
    """
    # A fixed guess of 0, not the answer. Guess 0.1 gives the nan doc-14 allows
    # on a long negative-yield zero.
    bond.pop("on_coupon", None)
    yld = bond.pop("yld")
    price = float(bond_price(yld=yld, **bond))
    got = float(bond_yield(price=price, guess=0.0, **bond))
    assert math.isclose(got, yld, rel_tol=1e-7, abs_tol=1e-6), (bond, yld, got)


@pytest.mark.xfail(strict=True, reason="inv-1 real bug: sut/bond_pricing/present_value.py:44 pvaf computes 1-(1+r)**-n, which cancels for a tiny r and loses the coupons")
def test_tiny_positive_yield_round_trips():
    """Driver: stake 4, inv-1
    Proves: a one-year bond priced at yield 1e-12 gives back yield 1e-12 within 1e-6
    Oracle: inv-1
    Kind: spec
    """
    bond = {"mat": 1, "cpn": 0.125, "freq": 1}
    price = float(bond_price(yld=1e-12, **bond))
    got = float(bond_yield(price=price, guess=0.0, **bond))
    assert math.isclose(got, 1e-12, abs_tol=1e-6), got

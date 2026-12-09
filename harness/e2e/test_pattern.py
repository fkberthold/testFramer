"""Pattern for e2e property tests. Copy it, then change the data, the call
and the assertions."""
import math

from hypothesis import find, given, settings
from hypothesis import strategies as st

from bond_pricing import bond_price
from generators import dated_bond, rate, years_bond

BONDS = st.one_of(years_bond(), dated_bond())


@settings(max_examples=200, deadline=None)
@given(BONDS)
def test_every_drawn_bond_prices_to_a_finite_number(bond):
    """Driver: stake 3
    Proves: 200 valid years and date mode bonds, yield 0 and freq 12 among them, each get a finite clean price
    Oracle: stake 3
    Kind: characterization
    """
    bond = {k: v for k, v in bond.items() if k != "on_coupon"}
    assert math.isfinite(bond_price(**bond))


@settings(max_examples=100, deadline=None)
@given(years_bond(yld=st.just(0.0)).filter(lambda b: b["mat"] == int(b["mat"])))
def test_zero_yield_price_is_face_plus_coupons(bond):
    """Driver: stake 3
    Proves: at a zero yield a whole-year bond's clean price is face plus every coupon, undiscounted
    Oracle: definition present value at a zero rate, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch. 2, price as the sum of discounted cash flows
    Kind: spec
    """
    expected = 100 + 100 * bond["cpn"] * bond["mat"]
    assert math.isclose(bond_price(**bond), expected, rel_tol=1e-9, abs_tol=1e-9)


def test_generators_reach_the_stake_3_edges():
    """Driver: stake 3
    Proves: the generators draw yield 0, freq 12 and a settle on a coupon date
    Oracle: stake 3
    Kind: characterization
    """
    assert find(rate(), lambda r: r == 0.0) == 0.0
    assert find(years_bond(), lambda b: b["freq"] == 12)["freq"] == 12
    on = find(dated_bond(), lambda b: b["on_coupon"])
    assert on["settle"][8:] == on["mat"][8:] or on["mat"][8:] >= "28"

"""zero_curve_bond_price_breakup held to its docstring and discounted cash flows."""
import numpy as np

import pytest

from bond_pricing.zero_curve_bond_price import zero_curve_bond_price_breakup


def zero_price(t):
    """Continuously compounded zero price at 5 percent, for a float or an array."""
    return np.exp(-0.05 * np.asarray(t, dtype=float))


def test_defaults_price_a_one_year_zero_at_face(rel):
    """With only face and the default zero curve, the bond is a 1 year zero.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:zero_curve_bond_price_breakup.one_dirty_price:343:5:fn:none, survivor bond_pricing.zero_curve_bond_price.x_zero_curve_bond_price_breakup__mutmut_1, survivor bond_pricing.zero_curve_bond_price.x_zero_curve_bond_price_breakup__mutmut_2
    Proves: defaults cpn=0, mat=1 price face times P(1), with no accrued interest
    Oracle: doc-21, docstring sut/bond_pricing/zero_curve_bond_price.py:272, definition bond price as discounted cash flows, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing
    Kind: spec
    """
    got = zero_curve_bond_price_breakup(zero_price_fn=zero_price)
    assert float(got["DirtyPrice"]) == pytest.approx(100 * float(zero_price(1)), rel=rel)
    assert float(got["AccruedInterest"]) == pytest.approx(0, abs=1e-12)
    assert float(got["CleanPrice"]) == pytest.approx(100 * float(zero_price(1)), rel=rel)


def test_return_dataframe_gives_the_same_prices(rel):
    """return_dataframe=True gives a DataFrame with the discounted prices.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:zero_curve_bond_price_breakup:364:5:arm:T
    Proves: a 2 year 10 percent annual bond priced as a DataFrame shows 10 P(1) + 110 P(2)
    Oracle: doc-21, docstring sut/bond_pricing/zero_curve_bond_price.py:272, definition bond price as discounted cash flows, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing
    Kind: spec
    """
    import pandas as pd

    got = zero_curve_bond_price_breakup(
        cpn=0.1, mat=2, freq=1, zero_price_fn=zero_price, return_dataframe=True)
    want = 10 * float(zero_price(1)) + 110 * float(zero_price(2))
    assert isinstance(got, pd.DataFrame)
    assert float(got["DirtyPrice"].to_numpy().ravel()[0]) == pytest.approx(want, rel=rel)
    assert float(got["CleanPrice"].to_numpy().ravel()[0]) == pytest.approx(want, rel=rel)

"""Bond edge cases: coupon-date settle, solver failure, coupon dates, zero-yield duration."""
import math
import warnings

import pandas as pd
import pytest

from bond_pricing.simple_bonds import (
    bond_duration, bond_price_breakup, bond_yield)


def annual_bond_price(cpn, yld, n, face=100):
    """Price on a coupon date, ex-interest: n annual coupons then face, discounted at yld."""
    return sum(face * cpn / (1 + yld) ** t for t in range(1, n + 1)) + face / (1 + yld) ** n


def test_coupon_date_settle_has_zero_accrued():
    """A bond settled on a coupon date is ex-interest.

    Driver: stake 3, doc-13
    Proves: settle 2012-01-01 on a 2022-01-01 annual bond gives accrued 0 and clean = the 10 coupon formula
    Oracle: doc-13, docstring sut/bond_pricing/simple_bonds.py:156
    Kind: spec
    """
    got = bond_price_breakup(settle="2012-01-01", mat="2022-01-01", cpn=0.08,
                             yld=0.088843, freq=1)
    assert float(got["AccruedInterest"]) == 0.0
    assert float(got["CleanPrice"]) == pytest.approx(annual_bond_price(0.08, 0.088843, 10), rel=1e-10)
    assert float(got["DirtyPrice"]) == pytest.approx(float(got["CleanPrice"]), rel=1e-12)


def test_bond_yield_documented_example():
    """bond_yield finds the documented yield of the 10.25 year bond.

    Driver: stake 3, doc-14
    Proves: bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2) rounds to 0.09000592
    Oracle: doc-14, docstring sut/bond_pricing/simple_bonds.py:427
    Kind: spec
    """
    assert round(float(bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2)), 8) == 0.09000592


def test_bond_yield_is_nan_when_solver_fails():
    """No yield gives a zero price, so the root finder fails and bond_yield says nan.

    Driver: stake 3, doc-14
    Proves: bond_yield(mat=1, cpn=0, price=0) is nan
    Oracle: doc-14, docstring sut/bond_pricing/simple_bonds.py:427
    Kind: spec
    """
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        got = float(bond_yield(mat=1, cpn=0, price=0))
    assert math.isnan(got)


def test_coupon_dates_only_with_settle():
    """Coupon dates come back only when settle is given.

    Driver: pick intent-doc-10
    Proves: years mode gives None dates, settle 2012-04-15 gives 2013-01-01 and 2012-01-01
    Oracle: doc-27, docstring sut/bond_pricing/simple_bonds.py:84
    Kind: spec
    """
    years = bond_price_breakup(mat=10.25, cpn=0.08, yld=0.09, freq=2)
    assert years["NextCoupon"] is None and years["PreviousCoupon"] is None
    dated = bond_price_breakup(settle="2012-04-15", mat="2022-01-01", cpn=0.08,
                               yld=0.088843, freq=1)
    assert str(pd.Timestamp(dated["NextCoupon"]).date()) == "2013-01-01"
    assert str(pd.Timestamp(dated["PreviousCoupon"]).date()) == "2012-01-01"


@pytest.mark.xfail(strict=True, reason=(
    "char-1 real bug: sut/bond_pricing/simple_bonds.py:403 divides by the yield, "
    "so a zero yield gives nan, not the cash-weighted mean time"))
def test_zero_yield_duration_is_cash_weighted_mean_time():
    """At a zero yield, Macaulay duration is the cash-weighted mean time.

    Driver: stake 3, pick intent-char-1
    Proves: a 10 year 8% semiannual bond at yield 0 has duration sum(t*cf)/sum(cf)
    Oracle: char-1, definition Macaulay duration at zero yield, independent calc
    Reference: Macaulay 1938, duration as the PV-weighted mean time, PV weights equal cash at y=0
    Kind: spec
    """
    times = [k / 2 for k in range(1, 21)]
    flows = [4.0] * 19 + [104.0]
    expected = sum(t * c for t, c in zip(times, flows)) / sum(flows)
    assert float(bond_duration(mat=10, cpn=0.08, yld=0, freq=2)) == pytest.approx(expected, rel=1e-9)

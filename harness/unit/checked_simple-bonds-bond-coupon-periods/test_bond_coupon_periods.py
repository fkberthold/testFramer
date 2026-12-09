"""Checked decisions for bond_coupon_periods and _bond_coupon_periods_0."""
import pandas as pd
import pytest

from bond_pricing.simple_bonds import _bond_coupon_periods_0, bond_coupon_periods


def test_dataframe_form_holds_the_documented_dated_example():
    """return_dataframe=True gives a DataFrame with the documented dated values.

    Driver: probe sut/bond_pricing/simple_bonds.py:bond_coupon_periods:147:5:arm:T, doc-20
    Proves: settle 2020-03-13, mat 2030-01-01, freq 2 gives a DataFrame row n 20, fractions 0.6 and 0.4, coupons 2020-07-01 and 2020-01-01
    Oracle: doc-20, docstring sut/bond_pricing/simple_bonds.py:84
    Kind: spec
    """
    got = bond_coupon_periods(settle="2020-03-13", mat="2030-01-01", freq=2,
                              daycount=None, return_dataframe=True)
    assert isinstance(got, pd.DataFrame)
    assert len(got) == 1
    row = got.iloc[0]
    assert row["n"] == 20
    assert round(float(row["discounting_fraction"]), 10) == 0.6
    assert round(float(row["accrual_fraction"]), 10) == 0.4
    assert pd.Timestamp(row["next_coupon"]) == pd.Timestamp("2020-07-01")
    assert pd.Timestamp(row["prev_coupon"]) == pd.Timestamp("2020-01-01")


def test_defaults_are_one_year_semiannual():
    """With no arguments the signature's defaults mat=1, freq=2 leave 2 coupons.

    Driver: survivor bond_pricing.simple_bonds.x_bond_coupon_periods__mutmut_1, survivor bond_pricing.simple_bonds.x_bond_coupon_periods__mutmut_2, doc-20
    Proves: bond_coupon_periods() counts 1 year times 2 coupons a year, n == 2
    Oracle: doc-20, docstring sut/bond_pricing/simple_bonds.py:84
    Kind: spec
    """
    got = bond_coupon_periods()
    assert float(got["n"]) == 1 * 2
    assert got["next_coupon"] is None and got["prev_coupon"] is None


def test_unvectorized_defaults_and_fractional_years():
    """The unvectorized form keeps the same defaults and the documented 10.125 year case.

    Driver: survivor bond_pricing.simple_bonds.x__bond_coupon_periods_0__mutmut_1, survivor bond_pricing.simple_bonds.x__bond_coupon_periods_0__mutmut_2, doc-19
    Proves: _bond_coupon_periods_0() has n 2, and mat 10.125 freq 2 has n 21, fractions 0.25 and 0.75
    Oracle: doc-19, doc-20, docstring sut/bond_pricing/simple_bonds.py:84
    Kind: spec
    """
    assert float(_bond_coupon_periods_0()[0]) == 1 * 2
    got = _bond_coupon_periods_0(mat=10.125)
    assert float(got[0]) == 21.0
    assert round(float(got[1]), 10) == 0.25
    assert round(float(got[2]), 10) == 0.75


def test_actual_365_daycount_counts_actual_days_over_365():
    """daycount actual/365 counts actual days over 365, not the default 30/360.

    Driver: probe sut/bond_pricing/simple_bonds.py:_bond_coupon_periods_0:49:9:arm:F, doc-20
    Proves: settle 2020-03-13, mat 2030-01-01, freq 2, actual/365 gives accrual 72/365 x 2, discounting 110/365 x 2
    Oracle: doc-20, docstring sut/bond_pricing/simple_bonds.py:84, definition Actual/365 Fixed day count, independent calc
    Reference: ISDA 2006 Definitions, section 4.16(d), Actual/365 (Fixed)
    Kind: spec
    """
    days_since_prev = (pd.Timestamp("2020-03-13") - pd.Timestamp("2020-01-01")).days
    days_to_next = (pd.Timestamp("2020-07-01") - pd.Timestamp("2020-03-13")).days
    got = bond_coupon_periods(settle="2020-03-13", mat="2030-01-01", freq=2,
                              daycount="actual/365")
    assert float(got["accrual_fraction"]) == pytest.approx(days_since_prev / 365 * 2, rel=1e-12)
    assert float(got["discounting_fraction"]) == pytest.approx(days_to_next / 365 * 2, rel=1e-12)

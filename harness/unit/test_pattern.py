"""Pattern test for the unit layer. Copy it and change the data, call and assertions.

A test the SUT fails against its documented value keeps that value and takes:
    @pytest.mark.xfail(strict=True, reason="doc-1 real bug: sut/bond_pricing/present_value.py:NN ...")
"""
import pytest

from bond_pricing.present_value import fvaf


def future_annuity_factor(r, n):
    """Future value of an annuity factor, closed form ((1+r)^n - 1) / r."""
    return ((1 + r) ** n - 1) / r


def test_fvaf_ten_periods_at_ten_percent(rel):
    """fvaf(0.1, 10) is the documented 15.9374246 and the closed form.

    Driver: stake 3, doc-1
    Proves: fvaf(r=0.1, n=10) equals 15.9374246 to 8 places and ((1+r)^n-1)/r
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:50
    Kind: spec
    """
    got = float(fvaf(r=0.1, n=10))
    assert round(got, 8) == 15.9374246
    assert got == pytest.approx(future_annuity_factor(0.1, 10), rel=rel)


def test_fvaf_at_zero_rate_is_n():
    """fvaf at a zero rate is n, the sum of n unit payments.

    Driver: stake 3, doc-1
    Proves: fvaf(r=0, n=10) equals 10.0
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:50
    Kind: spec
    """
    assert float(fvaf(r=0, n=10)) == 10.0

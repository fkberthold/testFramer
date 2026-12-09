"""Pattern test for the component layer. Copy it and change the data, call and assertions.

A test the SUT fails against its documented value keeps that value and takes:
    @pytest.mark.xfail(strict=True, reason="doc-N real bug: sut/bond_pricing/simple_bonds.py:NN ...")
"""
from datetime import date

import pytest

from bond_pricing import simple_bonds

SETTLE, MAT = "2012-04-15", "2022-01-01"


def act365_accrued(cpn, face, prev_coupon, settle):
    """Accrued interest under ACT/365 Fixed: coupon times actual days / 365."""
    return cpn * face * (settle - prev_coupon).days / 365


def test_fallback_mode_has_only_simple_and_accrues_act365(simple_daycount):
    """In fallback mode the module offers only 'simple' and accrues ACT/365.

    Driver: stake 3, doc-11
    Proves: simple_daycount gives keys {'simple'}, no_isda True, accrued 8*105/365
    Oracle: doc-11, docstring sut/bond_pricing/simple_bonds.py:503, definition ACT/365 Fixed, independent calc
    Reference: ISDA 2006 Definitions section 4.16(d), Actual/365 (Fixed)
    Kind: spec
    """
    assert set(simple_daycount.daycounters) == {"simple"}
    assert simple_daycount.no_isda is True
    got = simple_daycount.bond_price_breakup(settle=SETTLE, mat=MAT, cpn=0.08, yld=0.088843, freq=1)
    want = act365_accrued(0.08, 100, date(2012, 1, 1), date(2012, 4, 15))
    assert float(got["AccruedInterest"]) == pytest.approx(want, rel=1e-9)


def test_isda_mode_is_back_after_the_fixture():
    """Outside the fixture the module is in ISDA 30/360 mode, doc-11's price holds.

    Driver: stake 3, doc-11
    Proves: daycounters has 'thirty/360', no_isda False, clean price 94.33211716
    Oracle: doc-11, docstring sut/bond_pricing/simple_bonds.py:306
    Kind: spec
    """
    assert "thirty/360" in simple_bonds.daycounters
    assert simple_bonds.no_isda is False
    got = simple_bonds.bond_price(settle=SETTLE, mat=MAT, cpn=0.08, yld=0.088843, freq=1)
    assert round(float(got), 8) == 94.33211716

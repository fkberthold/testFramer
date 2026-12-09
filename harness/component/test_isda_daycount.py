"""Component tests: ISDA 30/360 default against the ACT/365 fallback (stake 4)."""
from datetime import date

import pytest

from bond_pricing import simple_bonds

BOND = dict(settle="2012-04-15", mat="2022-01-01", cpn=0.08, yld=0.088843, freq=1)


def act365_accrued(cpn, face, prev_coupon, settle):
    """ACT/365 Fixed accrued interest: coupon times actual days over 365."""
    return cpn * face * (settle - prev_coupon).days / 365


def test_isda_default_accrues_30_360_and_keeps_doc11_values():
    """With isda_daycounters the default count is 30/360.

    Driver: stake 4, doc-11
    Proves: doc-11 bond gives accrued 2.311111, clean 94.33211716, duration 6.67870867 at the docstring's default freq 2
    Oracle: doc-11, docstring sut/bond_pricing/simple_bonds.py:156, docstring sut/bond_pricing/simple_bonds.py:329
    Kind: spec
    """
    got = simple_bonds.bond_price_breakup(**BOND)
    assert round(float(got["AccruedInterest"]), 6) == 2.311111
    assert round(float(simple_bonds.bond_price(**BOND)), 8) == 94.33211716
    assert round(float(simple_bonds.bond_duration(**{**BOND, "freq": 2})), 8) == 6.67870867


def test_simple_daycount_accrues_act_365_fixed(simple_daycount):
    """In fallback mode accrued interest is 8 times actual days over 365.

    Driver: stake 4, doc-11, doc-12
    Proves: accrued is 8*105/365, not the 30/360 value 2.311111
    Oracle: doc-11, doc-12, docstring sut/bond_pricing/simple_bonds.py:503, definition ACT/365 Fixed, independent calc
    Reference: ISDA 2006 Definitions section 4.16(d), Actual/365 (Fixed), Excel basis 3
    Kind: spec
    """
    got = simple_daycount.bond_price_breakup(**BOND)
    want = act365_accrued(0.08, 100, date(2012, 1, 1), date(2012, 4, 15))
    assert float(got["AccruedInterest"]) == pytest.approx(want, rel=1e-9)
    assert round(want, 6) != 2.311111


def test_simple_daycount_warns_isda_missing():
    """Building the fallback counter warns that only ACT/365 is available.

    Driver: stake 4, doc-12
    Proves: a UserWarning names the missing module and the 'simple' ACT/365 count
    Oracle: doc-12, docstring sut/bond_pricing/simple_bonds.py:503
    Kind: spec
    """
    with pytest.warns(UserWarning) as rec:
        keys, _, no_isda = simple_bonds._make_simple_day_counter()
    text = " ".join(str(w.message) for w in rec).replace("\n", " ")
    assert "Module isda_daycounters is not installed." in text
    assert "Only 'simple' daycount (basically ACT/365) is available." in text
    assert set(keys) == {"simple"} and no_isda is True

"""Survivor tests for _make_simple_day_counter, the ACT/365 fallback day counter."""
from datetime import date

import pytest

from bond_pricing.simple_bonds import _make_simple_day_counter


def make():
    with pytest.warns(UserWarning) as rec:
        out = _make_simple_day_counter()
    return out, rec


def test_simple_day_count_is_actual_days_and_act365():
    """The fallback counts actual days and divides by 365.

    Driver: survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1
    Proves: day_count(2020-01-01, 2020-03-01) is 60 actual days, year_fraction 60/365
    Oracle: char-7, docstring sut/bond_pricing/simple_bonds.py:503
    Kind: characterization
    """
    (counters, default, no_isda), _ = make()
    start, end = date(2020, 1, 1), date(2020, 3, 1)
    days = end.toordinal() - start.toordinal()  # 31 + 29, leap year
    assert days == 60
    assert list(counters) == ['simple']
    assert default is counters['simple']
    assert no_isda is True
    assert default.day_count(start, end) == days
    assert default.year_fraction(start, end) == pytest.approx(days / 365.0, rel=1e-12)


def test_simple_day_counter_warns_only_simple_is_available():
    """The fallback warns that only the simple ACT/365 daycount is available.

    Driver: survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15, survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_16, survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_17
    Proves: a UserWarning line reads exactly "Only 'simple' daycount (basically ACT/365) is available."
    Oracle: char-7
    Kind: characterization
    """
    _, rec = make()
    texts = [str(w.message) for w in rec if w.category is UserWarning]
    lines = [ln for t in texts for ln in t.splitlines()]
    assert "Only 'simple' daycount (basically ACT/365) is available." in lines

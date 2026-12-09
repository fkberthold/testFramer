"""Discounting primitives pvaf, fvaf, npv and equiv_rate against their docstrings and closed forms."""
import math
import warnings

import numpy as np
import pytest

from bond_pricing.present_value import equiv_rate, fvaf, npv, pvaf

CF = [-100, 150, -50, 75]
FREQS = [1, 2, 12, 365, math.inf]


def growth(r, m):
    """One year growth factor of rate r compounded m times a year, exp(r) when m is inf."""
    return math.exp(r) if math.isinf(m) else (1 + r / m) ** m


def rate_for(g, m):
    """Inverse of growth: the rate compounded m times a year that grows by g in one year."""
    return math.log(g) if math.isinf(m) else m * (g ** (1 / m) - 1)


def present_value(cf, rate, times, comp_freq=1):
    """Sum of cf_i / (1 + rate/comp_freq)^(comp_freq * t_i)."""
    return sum(c / (1 + rate / comp_freq) ** (comp_freq * t) for c, t in zip(cf, times))


def test_pvaf_ten_periods_at_ten_percent(rel):
    """pvaf(0.1, 10) is the documented 6.14456711 and the closed form.

    Driver: stake 3, doc-1
    Proves: pvaf(0.1, 10) is 6.14456711 and pvaf(0.1, [5, 10]) is [3.79078677, 6.14456711]
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:17
    Kind: spec
    """
    assert round(float(pvaf(r=0.1, n=10)), 8) == 6.14456711
    got = pvaf(0.1, [5, 10])
    assert list(got.round(8)) == [3.79078677, 6.14456711]
    for n, v in zip([5, 10], got):
        assert v == pytest.approx((1 - 1.1 ** -n) / 0.1, rel=rel)


def test_pvaf_at_zero_rate_is_n_without_warning():
    """pvaf at a zero rate is n, and the 0/0 it hides raises no warning.

    Driver: stake 3, doc-1, survivor bond_pricing.present_value.x_pvaf__mutmut_5
    Proves: pvaf([0, 0.1], 10) gives n at r=0 and emits no RuntimeWarning
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:17, definition annuity factor sum of n unit discount factors, independent calc
    Reference: the annuity factor sum_{k=1..n} (1+r)^-k, which is n at r=0
    Kind: spec
    """
    with warnings.catch_warnings(record=True) as seen:
        warnings.simplefilter("always")
        got = pvaf(r=[0, 0.1], n=10)
    assert [str(w.message) for w in seen] == []
    assert float(got[0]) == float(sum(1.0 ** -k for k in range(1, 11)))


def test_fvaf_at_zero_rate_is_n_without_warning():
    """fvaf([0, 0.1], 10) is the documented [10, 15.9374246] with no warning.

    Driver: stake 3, doc-1, survivor bond_pricing.present_value.x_fvaf__mutmut_5
    Proves: fvaf(r=[0, 0.1], n=10) is [10, 15.9374246] and emits no RuntimeWarning
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:50
    Kind: spec
    """
    with warnings.catch_warnings(record=True) as seen:
        warnings.simplefilter("always")
        got = fvaf(r=[0, 0.1], n=10)
    assert [str(w.message) for w in seen] == []
    assert list(got.round(8)) == [10.0, 15.9374246]


@pytest.mark.parametrize("kwargs, times, comp, doc", [
    ({}, [1, 2, 3, 4], 1, 59.32713221),
    ({"comp_freq": 2}, [1, 2, 3, 4], 2, 59.15230661),
    ({"immediate_start": True}, [0, 1, 2, 3], 1, 62.29348882),
    ({"cf_t": [0, 2, 5, 7]}, [0, 2, 5, 7], 1, 50.17921321),
])
def test_npv_matches_docstring_and_discounting(kwargs, times, comp, doc, rel):
    """npv at 5% hits each documented value and the discounted sum.

    Driver: stake 3, doc-2
    Proves: npv of [-100, 150, -50, 75] at 5% plain, comp_freq=2, immediate_start and cf_t
    Oracle: doc-2, docstring sut/bond_pricing/present_value.py:81
    Kind: spec
    """
    got = float(npv(cf=CF, rate=0.05, **kwargs))
    assert round(got, 8) == doc
    assert got == pytest.approx(present_value(CF, 0.05, times, comp), rel=rel)


def test_npv_cf_t_at_eight_percent(rel):
    """npv with cf_t=[0, 2, 5, 7] at 8% is the documented 38.33344284.

    Driver: stake 3, doc-2
    Proves: npv(cf, cf_t=[0, 2, 5, 7], rate=[0.05, 0.08]) is [50.17921321, 38.33344284]
    Oracle: doc-2, docstring sut/bond_pricing/present_value.py:81
    Kind: spec
    """
    got = npv(cf=CF, cf_t=[0, 2, 5, 7], rate=[0.05, 0.08])
    assert list(np.asarray(got).round(8)) == [50.17921321, 38.33344284]
    assert float(got[1]) == pytest.approx(present_value(CF, 0.08, [0, 2, 5, 7]), rel=rel)


def test_equiv_rate_both_directions(rel):
    """equiv_rate converts 10% between annual and 2, 12, 365 and continuous.

    Driver: stake 3, doc-3
    Proves: equiv_rate(0.1, 1, freqs) and equiv_rate(0.1, freqs, 1) match the doc and (1+r/m)^m
    Oracle: doc-3, docstring sut/bond_pricing/present_value.py:142
    Kind: spec
    """
    down = equiv_rate(rate=0.1, from_freq=1, to_freq=FREQS)
    up = equiv_rate(rate=0.1, from_freq=FREQS, to_freq=1)
    assert list(down.round(8)) == [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018]
    assert list(up.round(8)) == [0.1, 0.1025, 0.10471307, 0.10515578, 0.10517092]
    for m, d, u in zip(FREQS, down, up):
        assert d == pytest.approx(rate_for(growth(0.1, 1), m), rel=rel)
        assert u == pytest.approx(growth(0.1, m) - 1, rel=rel)

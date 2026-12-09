"""equiv_rate held to its docstring examples (doc-3) and the default frequencies."""
import math

import numpy as np
import pytest

from bond_pricing.present_value import equiv_rate


def annual_growth(r, f):
    """One year growth factor of rate r compounded f times a year, exp(r) when f is inf."""
    return math.exp(r) if math.isinf(f) else (1 + r / f) ** f


def test_equiv_rate_annual_to_other_frequencies():
    """Annual 10 percent converts to the documented rates.

    Driver: probe sut/bond_pricing/present_value.py:equiv_rate:141:1:fn:none
    Proves: equiv_rate(0.1, 1, [1, 2, 12, 365, inf]) is doc-3's values and keeps the annual growth
    Oracle: doc-3, docstring sut/bond_pricing/present_value.py:142
    Kind: spec
    """
    freqs = [1, 2, 12, 365, np.inf]
    raw = equiv_rate(rate=0.1, from_freq=1, to_freq=freqs)
    assert raw is not None, "equiv_rate must return the converted rates"
    got = np.asarray(raw, dtype=float)
    assert list(got.round(8)) == [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018]
    for r, f in zip(got, freqs):
        assert annual_growth(r, f) == pytest.approx(1.1, rel=1e-9)


def test_equiv_rate_other_frequencies_to_annual():
    """The reverse conversion to annual gives the documented rates.

    Driver: probe sut/bond_pricing/present_value.py:equiv_rate:141:1:fn:none
    Proves: equiv_rate(0.1, [1, 2, 12, 365, inf], 1) is doc-3's values
    Oracle: doc-3, docstring sut/bond_pricing/present_value.py:142
    Kind: spec
    """
    raw = equiv_rate(rate=0.1, from_freq=[1, 2, 12, 365, np.inf], to_freq=1)
    assert raw is not None, "equiv_rate must return the converted rates"
    got = np.asarray(raw, dtype=float)
    assert list(got.round(8)) == [0.1, 0.1025, 0.10471307, 0.10515578, 0.10517092]


def test_equiv_rate_defaults_are_annual():
    """from_freq and to_freq default to 1, annual, as the signature says.

    Driver: survivor bond_pricing.present_value.x_equiv_rate__mutmut_1, survivor bond_pricing.present_value.x_equiv_rate__mutmut_2
    Proves: omitting from_freq reads the rate as annual, omitting to_freq returns annual
    Oracle: doc-3, docstring sut/bond_pricing/present_value.py:142
    Kind: spec
    """
    assert round(float(equiv_rate(0.1, to_freq=2)), 8) == 0.0976177
    assert round(float(equiv_rate(0.1, from_freq=2)), 8) == 0.1025
    assert round(float(equiv_rate(0.1)), 8) == 0.1

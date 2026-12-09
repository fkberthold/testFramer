"""pvaf held to its documented value and the annuity factor definition."""
import pytest

from bond_pricing.present_value import pvaf


def annuity_factor(r, n):
    """Present value of an annuity factor, closed form (1 - (1+r)^-n) / r."""
    return (1 - (1 + r) ** -n) / r


def test_pvaf_ten_periods_at_ten_percent(rel):
    """pvaf(0.1, 10) is the documented 6.14456711 and the closed form.

    Driver: probe sut/bond_pricing/present_value.py:pvaf:16:1:fn:none, doc-1
    Proves: pvaf(r=0.1, n=10) equals 6.14456711 to 8 places and (1-(1+r)^-n)/r
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:17, definition present value annuity factor, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity factor 1/r - 1/(r(1+r)^t)
    Kind: spec
    """
    got = pvaf(r=0.1, n=10)
    assert got is not None
    assert round(float(got), 8) == 6.14456711
    assert float(got) == pytest.approx(annuity_factor(0.1, 10), rel=rel)

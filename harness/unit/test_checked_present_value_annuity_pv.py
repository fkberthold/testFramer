"""annuity_pv held to its documented values and the ordinary annuity definition."""
import pytest

from bond_pricing.present_value import annuity_pv


def ordinary_annuity_pv(r, n, pmt):
    """Present value of an ordinary annuity, pmt * (1 - (1+r)^-n) / r."""
    return pmt * (1 - (1 + r) ** -n) / r


def test_annuity_pv_documented_values(rel):
    """annuity_pv(0.1, 15, 500) is the documented 3803.03975315.

    Driver: probe sut/bond_pricing/present_value.py:annuity_pv:299:1:fn:none, doc-4
    Proves: annuity_pv at 10% pays 500 for 15 and 10 periods to the documented 8 places
    Oracle: doc-4, docstring sut/bond_pricing/present_value.py:301
    Kind: spec
    """
    got = annuity_pv(rate=0.1, n_periods=15, instalment=500)
    assert got is not None
    assert round(float(got), 8) == 3803.03975315
    assert round(float(annuity_pv(rate=0.1, n_periods=10, instalment=500)), 8) == 3072.28355285


def test_annuity_pv_default_instalment_is_one_per_period(rel):
    """With every default, annuity_pv is the PV of 1 per period, end of period.

    Driver: survivor bond_pricing.present_value.x_annuity_pv__mutmut_1, doc-4
    Proves: annuity_pv(0.1, 15) with defaults is 3803.03975315 / 500 and the closed form for pmt 1
    Oracle: doc-4, docstring sut/bond_pricing/present_value.py:301, definition present value of an ordinary annuity, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity PV = C (1/r - 1/(r(1+r)^t))
    Kind: spec
    """
    got = float(annuity_pv(rate=0.1, n_periods=15))
    assert got == pytest.approx(3803.03975315 / 500, rel=1e-9)
    assert got == pytest.approx(ordinary_annuity_pv(0.1, 15, 1), rel=rel)

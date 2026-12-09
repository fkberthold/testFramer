"""annuity_rate held to its docstring for a desired future value."""
import pytest

from bond_pricing.present_value import annuity_rate


def future_value_of_annuity(r, n, instalment):
    """Future value of an ordinary annuity, instalment * ((1+r)^n - 1) / r."""
    return instalment * ((1 + r) ** n - 1) / r


@pytest.mark.xfail(strict=True, reason="doc-16 real bug: sut/bond_pricing/present_value.py:587 drops fv when it is given, so the rate ignores the desired future value")
def test_annuity_rate_meets_desired_future_value(rel):
    """The rate that grows 10 instalments of 100 to 1593.74246 is 10 percent.

    Driver: doc-16, probe sut/bond_pricing/present_value.py:annuity_rate:583:5:arm:F, probe sut/bond_pricing/present_value.py:annuity_rate:584:14:cond:F
    Proves: annuity_rate(n_periods=10, instalment=100, fv=1593.74246) grows 10 instalments of 100 to that fv, 0.10 as Excel's RATE gives
    Oracle: doc-16, docstring sut/bond_pricing/present_value.py:540, definition future value of an ordinary annuity, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity future value FV = C((1+r)^n - 1)/r
    Kind: spec
    """
    fv = future_value_of_annuity(0.10, 10, 100)
    assert fv == pytest.approx(1593.74246, rel=1e-8)
    got = float(annuity_rate(n_periods=10, instalment=100, fv=fv))
    assert future_value_of_annuity(got, 10, 100) == pytest.approx(fv, rel=rel)

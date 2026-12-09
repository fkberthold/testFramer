"""Checked decisions for annuity_instalment_breakup, held to its docstring and doc-9."""
import pytest

from bond_pricing.present_value import annuity_instalment_breakup


def level_payment(rate, n, pv):
    """Level annuity payment, the closed form pv * r / (1 - (1+r)^-n)."""
    return pv * rate / (1 - (1 + rate) ** -n)


def test_breakup_period_six_is_the_documented_dict(rel):
    """The default call returns a dict with the docstring's period 6 split.

    Driver: probe sut/bond_pricing/present_value.py:annuity_instalment_breakup:705:5:arm:F, survivor bond_pricing.present_value.x_annuity_instalment_breakup__mutmut_5
    Proves: rate 10%, 15 periods, pv 3803.04, period 6 gives a dict whose parts match the docstring and the amortization schedule
    Oracle: docstring sut/bond_pricing/present_value.py:617, definition level payment amortization, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity and loan amortization
    Kind: spec
    """
    got = annuity_instalment_breakup(rate=0.1, n_periods=15, pv=3803.04, period_no=6)
    assert isinstance(got, dict)
    doc = {"Opening Principal": 3072.28375227, "Instalment": 500.00003245,
           "Interest Part": 307.22837523, "Principal Part": 192.77165723,
           "Closing Principal": 2879.51209504}
    for key, value in doc.items():
        assert round(float(got[key]), 8) == value, key
    pmt = level_payment(0.1, 15, 3803.04)
    opening = 3803.04 * 1.1 ** 5 - pmt * (1.1 ** 5 - 1) / 0.1
    assert float(got["Instalment"]) == pytest.approx(pmt, rel=rel)
    assert float(got["Opening Principal"]) == pytest.approx(opening, rel=rel)
    assert float(got["Interest Part"]) == pytest.approx(opening * 0.1, rel=rel)


@pytest.mark.xfail(strict=True, reason="doc-9 real bug: sut/bond_pricing/present_value.py:688 passes only pv to annuity_instalment, so fv and terminal_payment are ignored")
def test_breakup_instalment_takes_fv_and_terminal_payment():
    """The Instalment counts fv and the balloon payment, as annuity_instalment does.

    Driver: pick intent-doc-9, survivor bond_pricing.present_value.x_annuity_instalment_breakup__mutmut_1
    Proves: rate 10%, 2 periods, pv 1000, fv 500, terminal_payment 100 gives the level payment on pv plus discounted fv less discounted balloon, 766.67
    Oracle: doc-9, docstring sut/bond_pricing/present_value.py:629, definition level payment annuity with balloon, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity present value
    Kind: spec
    """
    got = annuity_instalment_breakup(rate=0.1, n_periods=2, pv=1000, fv=500,
                                     terminal_payment=100)
    effective_pv = 1000 + 500 / 1.1 ** 2 - 100 / 1.1 ** 2
    assert float(got["Instalment"]) == pytest.approx(level_payment(0.1, 2, effective_pv), rel=1e-8)


def test_breakup_default_period_is_the_first(rel):
    """With no period_no the breakup is of period 1, as the signature's default says.

    Driver: survivor bond_pricing.present_value.x_annuity_instalment_breakup__mutmut_5
    Proves: rate 10%, 15 periods, pv 3803.04 and no period_no gives period 1, opening 3803.04, interest 380.304
    Oracle: docstring sut/bond_pricing/present_value.py:617, definition level payment amortization, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity and loan amortization
    Kind: spec
    """
    got = annuity_instalment_breakup(rate=0.1, n_periods=15, pv=3803.04)
    pmt = level_payment(0.1, 15, 3803.04)
    assert int(got["Period No"]) == 1
    assert float(got["Opening Principal"]) == pytest.approx(3803.04, rel=rel)
    assert float(got["Interest Part"]) == pytest.approx(3803.04 * 0.1, rel=rel)
    assert float(got["Principal Part"]) == pytest.approx(pmt - 380.304, rel=rel)

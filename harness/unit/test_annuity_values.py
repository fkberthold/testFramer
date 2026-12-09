"""Annuity values against Excel, the issues and the docstrings, each also by closed form."""
import math

import pytest

from bond_pricing.present_value import (
    annuity_fv, annuity_instalment, annuity_periods, annuity_pv, annuity_rate)


def pv_ordinary(r, n, pmt):
    """Present value of an ordinary annuity, pmt * (1 - (1+r)^-n) / r."""
    return pmt * (1 - (1 + r) ** -n) / r


def fv_ordinary(r, n, pmt):
    """Future value of an ordinary annuity, pmt * ((1+r)^n - 1) / r."""
    return pmt * ((1 + r) ** n - 1) / r


def test_annuity_pv_matches_excel_pv(rel):
    """annuity_pv(10%, 15, 500) is Excel PV(10%,15,-500).

    Driver: stake 1, doc-4
    Proves: annuity_pv gives 3803.03975315 for 15 periods and 3072.28355285 for 10
    Oracle: doc-4, docstring sut/bond_pricing/present_value.py:301, definition ordinary annuity present value, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula
    Kind: spec
    """
    got = annuity_pv(rate=0.1, n_periods=[10, 15], instalment=500)
    assert list(got.round(8)) == [3072.28355285, 3803.03975315]
    assert got[1] == pytest.approx(pv_ordinary(0.1, 15, 500), rel=rel)


def test_annuity_instalment_immediate_and_deferred_start(rel):
    """A loan of 210 over 2 periods at 10% costs 110 paid now or 121 paid in arrears.

    Driver: stake 1, stake 3, doc-5
    Proves: annuity_instalment gives 110 with immediate_start and 121 without (issue 8)
    Oracle: doc-5, docstring sut/bond_pricing/present_value.py:392, definition annuity due, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity due is ordinary times (1+r)
    Kind: spec
    """
    now = float(annuity_instalment(rate=0.1, n_periods=2, pv=210, immediate_start=True))
    later = float(annuity_instalment(rate=0.1, n_periods=2, pv=210, immediate_start=False))
    assert now == pytest.approx(110, rel=rel)
    assert later == pytest.approx(121, rel=rel)
    assert later == pytest.approx(210 / pv_ordinary(0.1, 2, 1), rel=rel)
    assert now == pytest.approx(210 / (1.1 * pv_ordinary(0.1, 2, 1)), rel=rel)


def test_perpetuity_rate(rel):
    """A perpetuity of 100 on 1000 yields 10%, or 1/9 when the first payment is now.

    Driver: stake 1, stake 3, doc-6
    Proves: annuity_rate with infinite periods gives 0.1, and 0.11111111 with immediate_start (issue 11)
    Oracle: doc-6, docstring sut/bond_pricing/present_value.py:540, definition perpetuity pv = c/r, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, perpetuity formula
    Kind: spec
    """
    assert float(annuity_rate(instalment=100, pv=1000)) == pytest.approx(100 / 1000, rel=rel)
    due = float(annuity_rate(instalment=100, pv=1000, immediate_start=True))
    assert round(due, 8) == 0.11111111
    assert due == pytest.approx(100 / (1000 - 100), rel=rel)


def test_annuity_fv_ignores_immediate_start(rel):
    """The future value of an annuity does not depend on when it starts.

    Driver: stake 1, doc-7
    Proves: annuity_fv(10%, 15, 500) is the same for immediate_start True and False (issue 9)
    Oracle: doc-7, docstring sut/bond_pricing/present_value.py:347, definition ordinary annuity future value, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula
    Kind: spec
    """
    a = float(annuity_fv(rate=0.1, n_periods=15, instalment=500, immediate_start=False))
    b = float(annuity_fv(rate=0.1, n_periods=15, instalment=500, immediate_start=True))
    assert a == pytest.approx(fv_ordinary(0.1, 15, 500), rel=rel)
    assert b == pytest.approx(fv_ordinary(0.1, 15, 500), rel=rel)


def test_annuity_periods(rel):
    """Paying 500 a period clears 3803.04 in 7.60608 periods at 0% and 15 at 10%.

    Driver: stake 1, doc-8
    Proves: annuity_periods gives 7.60608 and 15.00000216, and exactly 15 with round2int_digits=4
    Oracle: doc-8, docstring sut/bond_pricing/present_value.py:450, definition NPER n = -ln(1 - pv*r/pmt)/ln(1+r), independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for n
    Kind: spec
    """
    got = annuity_periods(rate=[0, 0.1], instalment=500, pv=3803.04)
    assert list(got.round(8)) == [7.60608, 15.00000216]
    assert got[0] == pytest.approx(3803.04 / 500, rel=rel)
    assert got[1] == pytest.approx(-math.log(1 - 3803.04 * 0.1 / 500) / math.log(1.1), rel=rel)
    assert float(annuity_periods(rate=0.1, instalment=500, pv=3803.04, round2int_digits=4)) == 15.0


@pytest.mark.xfail(strict=True, reason="char-2 real bug: sut/bond_pricing/present_value.py:436 pv or 1 turns pv=0 into 1, giving 0.576")
def test_zero_pv_needs_zero_instalment():
    """A loan of 0 needs no payment.

    Driver: pick intent-char-2, stake 3
    Proves: annuity_instalment(10%, 2, pv=0) is 0, as Excel PMT with pv 0 gives
    Oracle: char-2, definition PMT = pv * r / (1 - (1+r)^-n), independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for the payment
    Kind: spec
    """
    assert float(annuity_instalment(rate=0.1, n_periods=2, pv=0)) == pytest.approx(0 / pv_ordinary(0.1, 2, 1), abs=1e-12)


@pytest.mark.xfail(strict=True, reason="char-2 real bug: sut/bond_pricing/present_value.py:496 pv or 1 turns pv=0 into 1, giving 0.0105")
def test_zero_pv_needs_zero_periods():
    """A loan of 0 takes no periods to repay.

    Driver: pick intent-char-2, stake 3
    Proves: annuity_periods(10%, instalment=100, pv=0) is 0, as Excel NPER with pv 0 gives
    Oracle: char-2, definition NPER n = -ln(1 - pv*r/pmt)/ln(1+r), independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for n
    Kind: spec
    """
    assert float(annuity_periods(rate=0.1, instalment=100, pv=0)) == pytest.approx(
        -math.log(1 - 0 * 0.1 / 100) / math.log(1.1), abs=1e-12)

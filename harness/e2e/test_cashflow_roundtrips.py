"""Round trips over bond_pricing's cash flow functions, stake 4."""
import math

import pytest

from hypothesis import assume, given, settings
from hypothesis import strategies as st

from bond_pricing import (annuity_instalment, annuity_periods, annuity_pv,
                          annuity_rate, equiv_rate, irr, npv,
                          par_yld_to_zero, zero_to_par)
from generators import FREQS, annuity, cash_flows, rate

# n >= 2 and a terminal payment at most one instalment keep pv a strict
# function of rate and of periods, so each inverse has one answer.
ANNUITIES = st.tuples(
    st.tuples(annuity(), rate(1e-4, 0.2), st.integers(2, 60)).map(
        lambda t: {**t[0], "rate": t[1], "n_periods": t[2]}),
    st.floats(0, 1, allow_nan=False))


def close(a, b, tol=1e-6):
    return math.isclose(float(a), float(b), rel_tol=tol, abs_tol=tol)


# derandomize keeps CI stable. The random case newton gets wrong is pinned below.
@settings(max_examples=200, deadline=None, derandomize=True)
@given(cash_flows())
def test_npv_at_irr_is_zero(c):
    """Driver: stake 4, inv-2
    Proves: npv of drawn cash flows at the rate irr returns is 0, same cf and cf_freq
    Oracle: inv-2
    Kind: spec
    """
    cf, f = c["cf"], c["cf_freq"]
    assume(sum(cf[1:]) > 0.05 * -cf[0])
    r = float(irr(cf, cf_freq=f))
    assume(math.isfinite(r) and r > -0.9)
    scale = sum(abs(x) for x in cf)
    assert abs(float(npv(cf, r, cf_freq=f))) <= 1e-6 * scale


@pytest.mark.xfail(strict=True, reason="doc-17 real bug: sut/bond_pricing/utils.py:48 newton reports converged at 0.1001, not a root")
def test_irr_of_one_late_inflow_is_its_root_or_nan():
    """Driver: stake 4, inv-2, doc-17
    Proves: irr of -80 then 36 six periods later is (36/80)**(1/6) - 1, about -12.5%, or nan, never a non-root
    Oracle: inv-2, doc-17, definition IRR of one outflow and one inflow, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, ch. 5, IRR
    Kind: spec
    """
    cf = [-80, 0, 0, 0, 0, 0, 36]
    expected = (cf[-1] / -cf[0]) ** (1 / (len(cf) - 1)) - 1
    r = float(irr(cf))
    if not math.isnan(r):
        assert r == pytest.approx(expected, rel=1e-6)


@settings(max_examples=200, deadline=None)
@given(ANNUITIES)
def test_annuity_functions_invert_each_other(drawn):
    """Driver: stake 4, inv-3
    Proves: from annuity_pv's pv, annuity_instalment, annuity_periods and annuity_rate give back the instalment, periods and rate, with immediate_start and terminal_payment
    Oracle: inv-3
    Kind: spec
    """
    a, share = drawn
    tp = share * a["instalment"]
    common = dict(terminal_payment=tp, immediate_start=a["immediate_start"],
                  cf_freq=a["cf_freq"])
    pv = float(annuity_pv(a["rate"], a["n_periods"], a["instalment"], **common))
    assert close(annuity_instalment(a["rate"], a["n_periods"], pv=pv, **common),
                 a["instalment"])
    assert close(annuity_periods(a["rate"], a["instalment"], pv=pv, **common),
                 a["n_periods"], 1e-4)
    assert close(annuity_rate(a["n_periods"], a["instalment"], pv=pv, **common),
                 a["rate"], 1e-5)


@pytest.mark.xfail(strict=True, reason="inv-3 real bug: sut/bond_pricing/present_value.py:522 at rate 0 annuity_periods ignores terminal_payment")
def test_annuity_periods_at_zero_rate_counts_the_terminal_payment():
    """Driver: stake 4, inv-3
    Proves: at rate 0, 3 periods of 100 plus a 50 terminal payment have pv 350, and annuity_periods gives back 3
    Oracle: inv-3
    Kind: spec
    """
    pv = float(annuity_pv(0.0, 3, 100, terminal_payment=50))
    assert close(pv, 3 * 100 + 50)
    assert close(annuity_periods(0.0, 100, pv=pv, terminal_payment=50), 3)


@settings(max_examples=200, deadline=None)
@given(rate(), st.sampled_from(FREQS + (365,)), st.sampled_from(FREQS + (365,)))
def test_equiv_rate_there_and_back_returns_the_rate(r, a, b):
    """Driver: stake 4, inv-4
    Proves: equiv_rate from frequency a to b and back from b to a returns the input rate
    Oracle: inv-4
    Kind: spec
    """
    there = float(equiv_rate(r, from_freq=a, to_freq=b))
    assert close(equiv_rate(there, from_freq=b, to_freq=a), r, 1e-9)


@settings(max_examples=100, deadline=None)
@given(st.tuples(rate(0.01, 0.10), st.lists(rate(-0.002, 0.002), max_size=39))
       .map(lambda t: [t[0] + sum(t[1][:i]) for i in range(len(t[1]) + 1)]),
       st.sampled_from(FREQS))
def test_par_to_zero_and_back_returns_the_par_yields(par, f):
    """Driver: stake 4, inv-4
    Proves: par_yld_to_zero then zero_to_par on its zero prices returns the drawn par yields
    Oracle: inv-4
    Kind: spec
    """
    z = par_yld_to_zero(par, freq=f)
    back = zero_to_par(zero_prices=z["zero_prices"], freq=f)
    assert len(back) == len(par)
    assert all(close(x, y, 1e-8) for x, y in zip(back, par))

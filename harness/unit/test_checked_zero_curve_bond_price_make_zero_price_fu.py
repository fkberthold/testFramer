"""make_zero_price_fun held to its docstring, one test per curve input.

The expected values come from the docstring example or from textbook formulas
computed here, never from the SUT.
"""
import math

import pytest

from bond_pricing.zero_curve_bond_price import make_zero_price_fun


def ns_rate(b0, b1, b2, tau, m):
    """Nelson Siegel 1987 zero rate, continuously compounded."""
    x = m / tau
    f = (1 - math.exp(-x)) / x
    return b0 + b1 * f + b2 * (f - math.exp(-x))


def build(**curve):
    """Call make_zero_price_fun and hand back what it returns, or the exception it raised."""
    try:
        return make_zero_price_fun(**curve)
    except Exception as exc:  # the doc promises a function, so a raise fails the assert below
        return exc


def test_par_at_knots_gives_the_docstring_zero_prices(recwarn):
    """The docstring example: par yields at knots starting at 0.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:235:9:arm:F, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:175:1:fn:zero, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:175:1:fn:none, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:226:5:arm:F, survivor bond_pricing.zero_curve_bond_price.x_make_zero_price_fun__mutmut_35, survivor bond_pricing.zero_curve_bond_price.x_make_zero_price_fun__mutmut_36
    Proves: par yields 3 to 4.75 pct at 0,1,3,5,10 give zero prices 0.96618357, 0.80065643, 0.62785397 at 1, 5, 10, with no warning
    Oracle: doc-18, docstring sut/bond_pricing/zero_curve_bond_price.py:182
    Kind: spec
    """
    fn = build(par_at_knots=(
        [0, 1, 3, 5, 10], [3e-2, 3.5e-2, 4e-2, 4.5e-2, 4.75e-2]))
    assert callable(fn), fn
    got = [round(float(p), 8) for p in fn([1, 5, 10])]
    assert got == [0.96618357, 0.80065643, 0.62785397]
    assert [str(w.message) for w in recwarn] == []


def test_flat_curve_prices_at_annual_compounding(rel):
    """A flat yield y at freq 1 gives zero price (1+y)^-t.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:226:5:arm:T, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:175:1:fn:zero, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:175:1:fn:none
    Proves: flat_curve=0.05 gives 1.05**-t at t = 1, 2.5, 10
    Oracle: doc-18, docstring sut/bond_pricing/zero_curve_bond_price.py:182, definition discount factor at a flat yield compounded freq times a year, independent calc
    Reference: Hull, Options Futures and Other Derivatives, ch 4, discrete compounding
    Kind: spec
    """
    fn = build(flat_curve=0.05)
    assert callable(fn), fn
    for t in (1, 2.5, 10):
        assert float(fn(t)) == pytest.approx(1.05 ** -t, rel=rel)


def test_nelson_siegel_prices_discount_at_the_ns_rate(rel):
    """Nelson Siegel parameters give exp(-r(t) t), r the NS zero rate.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:229:5:arm:T, probe sut/bond_pricing/zero_curve_bond_price.py:make_zero_price_fun:226:5:arm:F
    Proves: NS (0.128397, -0.024715, -0.050231, 2.0202) prices at 0.25, 5, 15, 30 are exp(-r t)
    Oracle: doc-18, docstring sut/bond_pricing/zero_curve_bond_price.py:182, definition Nelson Siegel zero rate continuously compounded, independent calc
    Reference: Nelson and Siegel 1987, Journal of Business 60(4) 473-489
    Kind: spec
    """
    p = (0.128397, -0.024715, -0.050231, 2.0202)
    fn = build(nelson_siegel=p)
    assert callable(fn), fn
    for t in (0.25, 5, 15, 30):
        assert float(fn(t)) == pytest.approx(math.exp(-ns_rate(*p, t) * t), rel=rel)

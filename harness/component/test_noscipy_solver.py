"""The no-scipy fallback root finder, called directly so scipy stays installed.

The fallback functions have no docstrings. Their contract is newton_wrapper's
docstring (doc-17), which says the fallback returns the root or nan.
"""
import pytest

from bond_pricing.no_scipy_workarounds import bisection, bracket_root, my_irr


def npv(rate, cfs):
    """Net present value, cash flow t discounted by (1 + rate) ** t."""
    return sum(cf / (1 + rate) ** t for t, cf in enumerate(cfs))


COUPON, FACE = 10.0, 100.0
PAR_BOND = [-FACE, COUPON, COUPON, FACE + COUPON]
PAR_YIELD = COUPON / FACE  # a bond priced at par yields its coupon rate
TOL = 1e-5


def test_my_irr_finds_the_doc17_root():
    """The fallback finds doc-17's example root 1.0 of x**2 - x from guess 0.8.

    Driver: stake 4, doc-17, hole sut/bond_pricing/no_scipy_workarounds.py:28-110
    Proves: my_irr(x**2 - x, guess=0.8) is 1.0 within the solver tolerance
    Oracle: doc-17, docstring sut/bond_pricing/utils.py:16
    Kind: spec
    """
    assert round(float(my_irr(lambda x: x**2 - x, guess=0.8)), 5) == 1.0


def test_my_irr_returns_nan_with_no_root():
    """x**2 + 1 has no real root, so the fallback returns nan as doc-17 says.

    Driver: stake 4, doc-17, hole sut/bond_pricing/no_scipy_workarounds.py:28-110
    Proves: my_irr(x**2 + 1, guess=1, warn=False) is nan
    Oracle: doc-17, docstring sut/bond_pricing/utils.py:16
    Kind: spec
    """
    assert str(float(my_irr(lambda x: x**2 + 1, guess=1, warn=False))) == "nan"


def test_my_irr_of_a_par_bond_zeroes_npv():
    """The IRR of a 10% par bond's flows is 10% and npv there is 0.

    Driver: stake 4, inv-2, hole sut/bond_pricing/no_scipy_workarounds.py:28-110
    Proves: my_irr on npv of -100, 10, 10, 110 gives 0.10 and npv at it is about 0
    Oracle: inv-2, definition IRR as root of NPV and par bond yield equals coupon, independent calc
    Reference: Brealey, Myers and Allen, Principles of Corporate Finance, ch. 5, IRR
    Kind: spec
    """
    root = float(my_irr(lambda r: npv(r, PAR_BOND), guess=0.05))
    assert npv(root, PAR_BOND) == pytest.approx(npv(PAR_YIELD, PAR_BOND), abs=TOL)
    assert root == pytest.approx(PAR_YIELD, abs=TOL)


def test_bracket_root_returns_a_sign_change():
    """bracket_root returns an interval that holds the root.

    Driver: stake 4, inv-2, hole sut/bond_pricing/no_scipy_workarounds.py:58-84
    Proves: the bracket for npv of a par bond from guess 0.003 straddles 10%
    Oracle: inv-2, definition root bracket (intermediate value theorem), independent calc
    Reference: Burden and Faires, Numerical Analysis, section 2.1
    Kind: spec
    """
    f = lambda r: npv(r, PAR_BOND)  # noqa: E731
    L, R = bracket_root(f, -0.99, 1e4, 0.003)
    assert L < PAR_YIELD < R


def test_bisection_stops_within_tolerance():
    """bisection on 10x - 3 over [0, 1] returns a point where |f| is under tol.

    Driver: stake 4, hole sut/bond_pricing/no_scipy_workarounds.py:87-110
    Proves: bisection(10x - 3, 0, 1, 1e-9) is 3/10 within 1e-9
    Oracle: definition bisection method, independent calc
    Reference: Burden and Faires, Numerical Analysis, section 2.1
    Kind: spec
    """
    a, b = 3.0, 10.0
    want = a / b  # the root of b*x - a, solved by hand
    assert bisection(lambda x: b * x - a, 0.0, 1.0, 1e-9) == pytest.approx(want, abs=1e-9)

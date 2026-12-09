"""zero_to_par held to its docstring and the standard par yield definition."""
import pytest

from bond_pricing.zero_curve_bond_price import zero_to_par


def par_yields(prices, freq):
    """Par yield for maturity n: freq * (1 - P_n) / sum(P_1..P_n).

    A bond paying c/freq each period prices at par when the coupons and
    principal, discounted at the zero prices, sum to 1.
    """
    return [freq * (1 - prices[n]) / sum(prices[: n + 1]) for n in range(len(prices))]


def test_default_freq_is_annual(rel):
    """With no freq, zero prices one year apart give annual par yields.

    Driver: survivor bond_pricing.zero_curve_bond_price.x_zero_to_par__mutmut_1
    Proves: zero_to_par([0.95, 0.90, 0.85]) equals the annual par yields
    Oracle: doc-24, docstring sut/bond_pricing/zero_curve_bond_price.py:76, definition par yield from zero prices, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.7 Determining par yields, c = m(1 - d)/A
    Kind: spec
    """
    prices = [0.95, 0.90, 0.85]
    got = [float(x) for x in zero_to_par(zero_prices=prices)]
    assert got == pytest.approx(par_yields(prices, 1), rel=rel)


def test_zero_yields_semiannual(rel):
    """Zero yields at freq 2 convert to semiannual par yields.

    Driver: survivor bond_pricing.zero_curve_bond_price.x_zero_to_par__mutmut_1
    Proves: zero_to_par(zero_yields=[0.04, 0.05], freq=2) equals par yields from (1+y/2)^-i
    Oracle: doc-24, docstring sut/bond_pricing/zero_curve_bond_price.py:76, definition par yield from zero prices, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.7 Determining par yields, c = m(1 - d)/A
    Kind: spec
    """
    ylds = [0.04, 0.05]
    prices = [(1 + y / 2) ** -(i + 1) for i, y in enumerate(ylds)]
    got = [float(x) for x in zero_to_par(zero_yields=ylds, freq=2)]
    assert got == pytest.approx(par_yields(prices, 2), rel=rel)

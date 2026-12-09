"""bond_price held to its docstring and the discounted cash flow price."""
import pytest

from bond_pricing.simple_bonds import bond_price


def dcf_price(cpn, n_years, yld, freq, comp_freq, face, redeem):
    """Whole periods: coupons face*cpn/freq and redeem at the end, at the yield
    converted from comp_freq to freq compounding."""
    r = (1 + yld / comp_freq) ** (comp_freq / freq) - 1
    n = int(n_years * freq)
    return sum(face * cpn / freq / (1 + r) ** k for k in range(1, n + 1)) + redeem / (1 + r) ** n


def test_docstring_years_mode_example():
    """The docstring's years mode example.

    Driver: probe sut/bond_pricing/simple_bonds.py:bond_price:270:1:fn:none
    Proves: mat 10.25 years, 8 percent semiannual coupon at 9 percent yield prices 93.37373582
    Oracle: doc-11, docstring sut/bond_pricing/simple_bonds.py:273
    Kind: spec
    """
    got = bond_price(mat=10.25, cpn=8e-2, yld=9e-2, freq=2)
    assert got is not None
    assert round(float(got), 8) == 93.37373582


def test_comp_freq_and_redeem_reach_the_price():
    """Annual compounding on a semiannual bond redeemed at 105.

    Driver: probe sut/bond_pricing/simple_bonds.py:bond_price:270:1:fn:none, survivor bond_pricing.simple_bonds.x_bond_price__mutmut_11, survivor bond_pricing.simple_bonds.x_bond_price__mutmut_13
    Proves: comp_freq and redeem change the clean price as the discounted cash flow price says
    Oracle: doc-11, docstring sut/bond_pricing/simple_bonds.py:273, definition bond price as discounted cash flows, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing
    Kind: spec
    """
    got = bond_price(mat=10, cpn=0.06, yld=0.08, freq=2, comp_freq=1, redeem=105)
    want = dcf_price(0.06, 10, 0.08, 2, 1, 100, 105)
    assert float(got) == pytest.approx(want, rel=1e-9)
    assert float(got) != pytest.approx(dcf_price(0.06, 10, 0.08, 2, 2, 100, 100), rel=1e-6)

"""bond_price_breakup keeps its default cpn=0, mat=1, yld=0 and freq=2."""
import pytest

from bond_pricing.simple_bonds import bond_price_breakup


def annual_bond_price(cpn, years, yld, freq, face=100.0):
    """Textbook price on a coupon date: coupons plus face, each discounted at yld/freq."""
    n, c, r = int(years * freq), face * cpn / freq, yld / freq
    return sum(c / (1 + r) ** k for k in range(1, n + 1)) + face / (1 + r) ** n


def test_defaults_give_one_year_zero_coupon_semiannual(rel):
    """Left out, cpn is 0, mat is 1 year and freq is 2.

    Driver: survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1, survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2, survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_4
    Proves: bond_price_breakup(yld=0.1) prices a 1 year zero at 100/1.05^2 with no accrued
    Oracle: char-6, docstring sut/bond_pricing/simple_bonds.py:153, definition bond price as discounted cash flows, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch 2, price of a bond on a coupon date
    Kind: characterization
    """
    got = bond_price_breakup(yld=0.1)
    assert float(got['DirtyPrice']) == pytest.approx(annual_bond_price(0, 1, 0.1, 2), rel=rel)
    assert float(got['AccruedInterest']) == pytest.approx(0.0, abs=1e-12)


def test_default_yield_is_zero(rel):
    """Left out, yld is 0, so price is the plain sum of the cash flows.

    Driver: survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_3
    Proves: bond_price_breakup(cpn=0.1) prices at 100 + 2 * 5 = 110 undiscounted
    Oracle: char-6, docstring sut/bond_pricing/simple_bonds.py:153, definition bond price as discounted cash flows, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch 2, price of a bond on a coupon date
    Kind: characterization
    """
    got = bond_price_breakup(cpn=0.1)
    assert float(got['DirtyPrice']) == pytest.approx(annual_bond_price(0.1, 1, 0.0, 2), rel=rel)
    assert float(got['CleanPrice']) == pytest.approx(110.0, rel=rel)

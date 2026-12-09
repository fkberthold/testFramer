"""bond_price keeps its signature defaults: cpn=0, mat=1, yld=0, freq=2."""
import pytest

from bond_pricing.simple_bonds import bond_price


def semiannual_price(cpn, yld, years, face=100):
    """Textbook price on a coupon date: 2*years half-year coupons then face, at yld/2 per period."""
    n = 2 * years
    c, r = face * cpn / 2, yld / 2
    return sum(c / (1 + r) ** t for t in range(1, n + 1)) + face / (1 + r) ** n


def test_default_coupon_and_maturity_are_zero_and_one_year(rel):
    """Leaving out cpn and mat prices a one year zero coupon bond.

    Driver: survivor bond_pricing.simple_bonds.x_bond_price__mutmut_1, survivor bond_pricing.simple_bonds.x_bond_price__mutmut_2
    Proves: bond_price(yld=0.1) is 100/1.05**2, the defaults cpn=0, mat=1, freq=2
    Oracle: char-8, docstring sut/bond_pricing/simple_bonds.py:270, definition present value of a bond, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch. 2 bond pricing formula
    Kind: characterization
    """
    assert float(bond_price(yld=0.1)) == pytest.approx(semiannual_price(0, 0.1, 1), rel=rel)


def test_default_yield_is_zero(rel):
    """Leaving out yld prices at a zero yield, so price is face plus all coupons.

    Driver: survivor bond_pricing.simple_bonds.x_bond_price__mutmut_3
    Proves: bond_price(cpn=0.1) is 100 + 2 * 5 = 110
    Oracle: char-8, docstring sut/bond_pricing/simple_bonds.py:270, definition present value of a bond, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch. 2 bond pricing formula
    Kind: characterization
    """
    assert float(bond_price(cpn=0.1)) == pytest.approx(semiannual_price(0.1, 0, 1), rel=rel)


def test_default_frequency_is_semiannual(rel):
    """Leaving out freq pays and compounds twice a year.

    Driver: survivor bond_pricing.simple_bonds.x_bond_price__mutmut_4
    Proves: bond_price(cpn=0.1, mat=1, yld=0.1) is 5/1.05 + 105/1.05**2
    Oracle: char-8, docstring sut/bond_pricing/simple_bonds.py:270, definition present value of a bond, independent calc
    Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch. 2 bond pricing formula
    Kind: characterization
    """
    got = float(bond_price(cpn=0.1, mat=1, yld=0.1))
    assert got == pytest.approx(semiannual_price(0.1, 0.1, 1), rel=rel)

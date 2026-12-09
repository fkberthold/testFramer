"""zero_curve_bond_price held to its docstring and the discounted cash flow price."""
import pytest

from bond_pricing.zero_curve_bond_price import zero_curve_bond_price


def dcf_price(cpn, n_years, freq, face, disc):
    """Price = sum of coupons face*cpn/freq and face, each times its zero price."""
    times = [k / freq for k in range(1, int(n_years * freq) + 1)]
    return sum(face * cpn / freq * disc(t) for t in times) + face * disc(times[-1])


def test_defaults_price_a_one_year_zero_coupon_bond():
    """With only a curve given, the bond is a one year zero paying face 100.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:zero_curve_bond_price:370:1:fn:none, survivor bond_pricing.zero_curve_bond_price.x_zero_curve_bond_price__mutmut_1, survivor bond_pricing.zero_curve_bond_price.x_zero_curve_bond_price__mutmut_2
    Proves: defaults cpn=0, mat=1, face=100 price at 100 times the one year zero price
    Oracle: doc-22, docstring sut/bond_pricing/zero_curve_bond_price.py:374, definition bond price as discounted cash flows, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing
    Kind: spec
    """
    disc = lambda t: 0.9 ** t
    got = zero_curve_bond_price(zero_price_fn=disc)
    assert got is not None
    assert float(got) == pytest.approx(dcf_price(0, 1, 2, 100, disc), rel=1e-9)


def test_coupon_bond_on_flat_curve():
    """A 10 percent annual coupon over 10 years on a flat 8 percent curve.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:zero_curve_bond_price:370:1:fn:none
    Proves: the clean price equals the sum of discounted coupons and face
    Oracle: doc-22, docstring sut/bond_pricing/zero_curve_bond_price.py:374, definition bond price as discounted cash flows, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing
    Kind: spec
    """
    disc = lambda t: 1.08 ** -t
    got = zero_curve_bond_price(cpn=0.10, mat=10, freq=1, zero_price_fn=disc)
    assert float(got) == pytest.approx(dcf_price(0.10, 10, 1, 100, disc), rel=1e-9)

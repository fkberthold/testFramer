"""par_yld_to_zero with its default arguments: annual bootstrap, dict result."""
import pytest

from bond_pricing.zero_curve_bond_price import par_yld_to_zero

PAR = [0.02, 0.03, 0.04]


def bootstrap_annual(par):
    """Par bond bootstrap: each par bond, coupon c, prices to 1 on the zeros."""
    zeros = []
    for c in par:
        zeros.append((1 - c * sum(zeros)) / (1 + c))
    return zeros


def test_defaults_give_annual_zeros_as_a_dict(rel):
    """With no freq or return_dataframe, the result is a dict of annual zeros.

    Driver: probe sut/bond_pricing/zero_curve_bond_price.py:par_yld_to_zero:69:5:arm:F, survivor bond_pricing.zero_curve_bond_price.x_par_yld_to_zero__mutmut_1, survivor bond_pricing.zero_curve_bond_price.x_par_yld_to_zero__mutmut_2, stake 4
    Proves: default call returns a dict whose zeros reprice each annual par bond to par
    Oracle: doc-15, inv-4, docstring sut/bond_pricing/zero_curve_bond_price.py:11, definition par bond bootstrap, independent calc
    Reference: Hull, Options Futures and Other Derivatives, 10th ed, section 4.5 bootstrap method
    Kind: spec
    """
    got = par_yld_to_zero(PAR)
    assert isinstance(got, dict)
    assert set(got) == {"zero_yields", "zero_prices", "forward_rates"}
    want = bootstrap_annual(PAR)
    assert list(got["zero_prices"]) == pytest.approx(want, rel=rel)
    want_yields = [z ** (-1 / (n + 1)) - 1 for n, z in enumerate(want)]
    assert list(got["zero_yields"]) == pytest.approx(want_yields, rel=rel)

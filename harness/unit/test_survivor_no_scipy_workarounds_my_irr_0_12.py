"""my_irr_0 starts at rate 0 with no bounds, warns by default and rejects lower below -1."""
import warnings

import pytest

from bond_pricing.no_scipy_workarounds import my_irr_0


def two_roots(r):
    """Parabola with roots at 0.05 and 0.95."""
    return (r - 0.05) * (r - 0.95)


def test_no_bounds_starts_at_zero_and_finds_nearest_root():
    """With no bounds or guess the search starts at 0, so it finds the root at 0.05.

    Driver: survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_12, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_11
    Proves: my_irr_0((r-0.05)(r-0.95)) returns 0.05, the root next to 0, not 0.95
    Oracle: char-12
    Kind: characterization
    """
    assert my_irr_0(two_roots, warn=False) == pytest.approx(0.05, abs=1e-5)


def test_lower_below_minus_one_is_refused_with_a_warning_by_default():
    """A lower bound below -1 returns None, and warns when warn is left at its default.

    Driver: survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_1, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_18
    Proves: my_irr_0(f, lower=-2, upper=1) returns None and raises one UserWarning
    Oracle: char-12
    Kind: characterization
    """
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        got = my_irr_0(two_roots, lower=-2, upper=1)
    assert got is None
    assert [w.category for w in caught] == [UserWarning]

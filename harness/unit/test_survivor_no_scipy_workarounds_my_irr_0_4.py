"""my_irr_0 picks its starting guess from lower and upper, then finds the root."""
import pytest

from bond_pricing.no_scipy_workarounds import my_irr_0

ROOT_RATE = 0.8


def line(r):
    """Straight line with its one root at ROOT_RATE."""
    return r - ROOT_RATE


def test_midpoint_guess_inside_both_bounds_finds_root():
    """With both bounds the midpoint guess stays inside them, so the root is found.

    Driver: survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_6, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_7, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_8
    Proves: my_irr_0(r - 0.8, lower=0.6, upper=1.0) returns 0.8, not None from a guess outside the bounds
    Oracle: char-9
    Kind: characterization
    """
    got = my_irr_0(line, lower=0.6, upper=1.0, warn=False)
    assert got is not None
    assert got == pytest.approx(ROOT_RATE, abs=1e-5)


@pytest.mark.parametrize("bounds", [dict(lower=0.6), dict(upper=1.0)])
def test_one_bound_alone_finds_root(bounds):
    """With one bound the guess is that bound, and the root is still found.

    Driver: survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_4
    Proves: my_irr_0(r - 0.8) with only lower or only upper returns 0.8
    Oracle: char-9
    Kind: characterization
    """
    assert my_irr_0(line, warn=False, **bounds) == pytest.approx(ROOT_RATE, abs=1e-5)

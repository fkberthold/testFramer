"""bracket_root finds a root below the guess and returns a one-step bracket."""
import pytest

from bond_pricing.no_scipy_workarounds import bracket_root


def test_root_below_guess_gets_one_percent_bracket():
    """A root at 0.305 under a guess of 1 lands in the 1% grid bracket [0.30, 0.31].

    Driver: survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_37, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_38, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_40, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_36
    Proves: f(x) = x - 0.305 with guess 1 brackets as L 0.30 and R 0.31
    Oracle: char-10
    Kind: characterization
    """
    L, R = bracket_root(lambda x: x - 0.305, None, None, 1.0)
    assert L == pytest.approx(0.30, abs=1e-9)
    assert R == pytest.approx(0.31, abs=1e-9)

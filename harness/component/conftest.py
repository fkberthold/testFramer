"""Component layer setup: the mode switches of bond_pricing.simple_bonds.

harness/run puts this tree's sut/ first on PYTHONPATH and the vendored
isda_daycounters on it too, so the module loads in ISDA mode.
"""
import warnings

import pytest

from bond_pricing import simple_bonds


@pytest.fixture
def simple_daycount(monkeypatch):
    """Yield simple_bonds in its ACT/365 fallback mode, then restore ISDA mode.

    Swaps daycounters, default_daycounter and no_isda for what
    _make_simple_day_counter() returns. It never hides isda_daycounters.
    """
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", UserWarning)
        made = simple_bonds._make_simple_day_counter()
    for name, value in zip(("daycounters", "default_daycounter", "no_isda"), made):
        monkeypatch.setattr(simple_bonds, name, value)
    yield simple_bonds

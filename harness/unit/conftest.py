"""Unit layer setup. The SUT is a pure library, so there is none beyond one tolerance.

harness/run puts this tree's sut/ first on PYTHONPATH, so `import bond_pricing`
imports the tree's code.
"""
import pytest

REL = 1e-8


@pytest.fixture
def rel():
    """Relative tolerance for float comparisons, shared by every unit test."""
    return REL

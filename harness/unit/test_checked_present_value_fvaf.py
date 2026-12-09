"""Checked decisions for fvaf: its value is held by an assert, not a crash."""
import numpy as np

from bond_pricing.present_value import fvaf


def test_fvaf_returns_documented_array():
    """fvaf over a rate list gives the documented factors, checked by assert.

    Driver: probe sut/bond_pricing/present_value.py:fvaf:49:1:fn:none
    Proves: fvaf(r=[0, 0.1], n=10) is an array equal to [10.0, 15.9374246]
    Oracle: doc-1, docstring sut/bond_pricing/present_value.py:50
    Kind: spec
    """
    got = fvaf(r=[0, 0.1], n=10)
    assert isinstance(got, np.ndarray)
    assert round(float(got[0]), 8) == 10.0
    assert round(float(got[1]), 8) == 15.9374246

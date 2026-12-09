"""make_KRS builds a table of par yield shifts, one column per key rate."""
import pytest

from bond_pricing.key_rates import make_KRS


def tent(t, points, k):
    """Piecewise linear weight of key rate k at maturity t, flat beyond the ends."""
    i = points.index(k)
    if t <= points[0]:
        return 1.0 if i == 0 else 0.0
    if t >= points[-1]:
        return 1.0 if i == len(points) - 1 else 0.0
    for j in range(len(points) - 1):
        a, b = points[j], points[j + 1]
        if a <= t <= b:
            w = (t - a) / (b - a)
            return (1 - w) if i == j else (w if i == j + 1 else 0.0)
    return 0.0


def test_make_krs_default_table():
    """Default make_KRS covers half years to 30 with a tent column per key rate.

    Driver: survivor bond_pricing.key_rates.x_make_KRS__mutmut_1, survivor bond_pricing.key_rates.x_make_KRS__mutmut_8, survivor bond_pricing.key_rates.x_make_KRS__mutmut_9, survivor bond_pricing.key_rates.x_make_KRS__mutmut_10
    Proves: make_KRS() indexes 0.5..30 by 0.5 and holds tent, all and none columns
    Oracle: char-5, docstring sut/bond_pricing/key_rates.py:62
    Kind: characterization
    """
    points = [2, 5, 10, 30]
    krs = make_KRS()
    mats = [k / 2 for k in range(1, 61)]
    assert list(krs.index) == pytest.approx(mats)
    assert list(krs.columns) == points + ["all", "none"]
    for k in points:
        assert list(krs[k]) == pytest.approx([tent(t, points, k) for t in mats])
    assert list(krs["all"]) == [1.0] * 60
    assert list(krs["none"]) == [0.0] * 60

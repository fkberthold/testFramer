"""duration in sut/bond_pricing/present_value.py held to its docstring and Macaulay's definition."""
import numpy as np
import pytest

from bond_pricing.present_value import duration


def macaulay(cf, t, rate, comp_freq):
    """Macaulay duration: sum(t * PV) / sum(PV), with PV = cf / (1 + r/m)^(m t)."""
    pv = [c / (1 + rate / comp_freq) ** (comp_freq * ti) for c, ti in zip(cf, t)]
    return sum(ti * p for ti, p in zip(t, pv)) / sum(pv)


def test_duration_doc_example_is_macaulay(rel):
    """The docstring example gives 1.99800731, the Macaulay duration at times 1 to 4.

    Driver: probe sut/bond_pricing/present_value.py:duration.one_duration:225:9:arm:F
    Proves: duration([100, 50, 75, 25], 10%) is 1.99800731 and the Macaulay formula
    Oracle: doc-26, docstring sut/bond_pricing/present_value.py:187, definition Macaulay duration, independent calc
    Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4
    Kind: spec
    """
    got = float(duration(cf=[100, 50, 75, 25], rate=0.1))
    assert round(got, 8) == 1.99800731
    assert got == pytest.approx(macaulay([100, 50, 75, 25], [1, 2, 3, 4], 0.1, 1), rel=rel)


def test_duration_semiannual_cash_flows_space_by_half_years(rel):
    """With cf_freq 2 and no cf_t, the flows fall at 0.5, 1.0 and 1.5 years.

    Driver: survivor bond_pricing.present_value.x_duration__mutmut_10, survivor bond_pricing.present_value.x_duration__mutmut_14
    Proves: duration of [3, 3, 103] semi-annual at 6% is the Macaulay duration at 0.5, 1, 1.5
    Oracle: doc-26, docstring sut/bond_pricing/present_value.py:187, definition Macaulay duration, independent calc
    Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4
    Kind: spec
    """
    cf = [3, 3, 103]
    got = float(duration(cf=cf, rate=0.06, cf_freq=2, comp_freq=2))
    assert got == pytest.approx(macaulay(cf, [0.5, 1.0, 1.5], 0.06, 2), rel=rel)


def test_duration_uses_given_cash_flow_times(rel):
    """Given cf_t, the flows fall at those times, not equally spaced.

    Driver: probe sut/bond_pricing/present_value.py:duration.one_duration:225:9:arm:F
    Proves: duration with cf_t [0.25, 2, 5] is the Macaulay duration at those times
    Oracle: doc-26, docstring sut/bond_pricing/present_value.py:187, definition Macaulay duration, independent calc
    Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4
    Kind: spec
    """
    cf, t = [10, 20, 110], [0.25, 2.0, 5.0]
    got = float(duration(cf=cf, rate=0.08, cf_t=np.array(t)))
    assert got == pytest.approx(macaulay(cf, t, 0.08, 1), rel=rel)


@pytest.mark.xfail(strict=True, raises=TypeError, reason="doc-26 real bug: sut/bond_pricing/present_value.py:232 a plain list cf_t, a documented sequence of floats, raises TypeError")
def test_duration_accepts_cf_t_as_a_list(rel):
    """cf_t is documented as a sequence of floats, so a plain list works.

    Driver: probe sut/bond_pricing/present_value.py:duration.one_duration:225:9:arm:F
    Proves: duration with list cf_t [0.25, 2, 5] is the Macaulay duration at those times
    Oracle: doc-26, docstring sut/bond_pricing/present_value.py:187, definition Macaulay duration, independent calc
    Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4
    Kind: spec
    """
    cf, t = [10, 20, 110], [0.25, 2.0, 5.0]
    assert float(duration(cf=cf, rate=0.08, cf_t=t)) == pytest.approx(macaulay(cf, t, 0.08, 1), rel=rel)

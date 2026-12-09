"""no_scipy.warn warns once per Scipy name, then stays quiet for that name."""
import warnings

from bond_pricing.no_scipy_workarounds import no_scipy


def _warn_count(monkeypatch, names):
    monkeypatch.setattr(no_scipy, "warned", [])
    with warnings.catch_warnings(record=True) as got:
        warnings.simplefilter("always")
        for name in names:
            no_scipy.warn(name)
    return len(got)


def test_warn_once_per_name_across_names(monkeypatch):
    """Each name warns on its first call only, even with other names between.

    Driver: survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_1, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_2, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_3, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_4
    Proves: newton, CubicSpline, newton, CubicSpline, brentq, brentq give 3 warnings and a warned list of the 3 names
    Oracle: char-4
    Kind: characterization
    """
    n = _warn_count(monkeypatch, ["newton", "CubicSpline", "newton", "CubicSpline", "brentq", "brentq"])
    assert n == 3
    assert no_scipy.warned == ["newton", "CubicSpline", "brentq"]

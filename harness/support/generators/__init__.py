"""Hypothesis strategies for valid bond_pricing inputs.

Each strategy draws keyword arguments for the SUT's public functions.
Called with no arguments, each covers the stake 3 edges: rates from -0.5%
to 30% with 0 itself, freq 1, 2, 4 and 12, and dated bonds that settle on
and off a coupon date.
"""
from datetime import date

from dateutil.relativedelta import relativedelta
from hypothesis import strategies as st

FREQS = (1, 2, 4, 12)


def rate(min=-0.005, max=0.30):
    """A rate in decimal, with min, 0 (when in range) and max drawn often."""
    edges = [x for x in (min, 0.0, max) if min <= x <= max]
    return st.one_of(st.sampled_from(edges),
                     st.floats(min, max, allow_nan=False, allow_infinity=False))


def years_bond(yld=None, freq=None, max_years=30):
    """kwargs for bond_price in years mode: mat in years, settle None."""
    return st.fixed_dictionaries({
        "cpn": rate(0.0, 0.20),
        "mat": st.integers(1, max_years * 4).map(lambda q: q / 4),
        "yld": yld if yld is not None else rate(),
        "freq": freq if freq is not None else st.sampled_from(FREQS),
    })


@st.composite
def dated_bond(draw, yld=None, freq=None, on_coupon=None):
    """kwargs for bond_price in date mode, settle and mat as ISO strings.

    on_coupon True puts settle exactly on a coupon date, False off it,
    None either. The result also carries "on_coupon" for the caller to pop.
    """
    f = draw(freq if freq is not None else st.sampled_from(FREQS))
    mat = draw(st.dates(date(2000, 1, 1), date(2060, 12, 28)))
    n = draw(st.integers(1, 30 * f))
    on = draw(st.booleans()) if on_coupon is None else on_coupon
    settle = mat - relativedelta(months=n * 12 // f)
    if not on:
        settle += relativedelta(days=draw(st.integers(1, 12 // f * 28 - 1)))
    return {"settle": settle.isoformat(), "mat": mat.isoformat(),
            "cpn": draw(rate(0.0, 0.20)),
            "yld": draw(yld if yld is not None else rate()),
            "freq": f, "on_coupon": on}


def cash_flows(min_size=2, max_size=12):
    """kwargs for npv and irr: one outflow then inflows, and a rate."""
    out = st.floats(-1000, -1, allow_nan=False)
    inflow = st.floats(0, 1000, allow_nan=False)
    return st.fixed_dictionaries({
        "cf": st.tuples(out, st.lists(inflow, min_size=min_size - 1,
                                      max_size=max_size - 1)
                        ).map(lambda t: [t[0], *t[1]]),
        "rate": rate(),
        "cf_freq": st.sampled_from(FREQS),
    })


def annuity(finite=True):
    """kwargs for annuity_pv and its inverses."""
    n = st.integers(1, 360) if finite else st.just(float("inf"))
    return st.fixed_dictionaries({
        "rate": rate(0.0 if finite else 0.001),
        "n_periods": n,
        "instalment": st.floats(1, 10_000, allow_nan=False),
        "immediate_start": st.booleans(),
        "cf_freq": st.sampled_from(FREQS),
    })

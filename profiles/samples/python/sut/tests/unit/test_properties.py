from hypothesis import given
from hypothesis import strategies as st

from tally.core import split

totals = st.integers(min_value=0, max_value=10**9)
people = st.integers(min_value=1, max_value=500)


@given(totals, people)
def test_shares_add_up_to_the_total(total, n):
    assert sum(split(total, n)) == total


@given(totals, people)
def test_shares_differ_by_at_most_one_cent(total, n):
    shares = split(total, n)
    assert len(shares) == n
    assert max(shares) - min(shares) <= 1

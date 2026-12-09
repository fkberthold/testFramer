import pytest

from tally import count_words, top


def test_most_common_first():
    assert top(count_words("a b b c c c"), 2) == [("c", 3), ("b", 2)]


def test_ties_keep_first_seen_order():
    assert top(count_words("x y z"), 3) == [("x", 1), ("y", 1), ("z", 1)]


def test_negative_n_is_an_error():
    with pytest.raises(ValueError):
        top({}, -1)

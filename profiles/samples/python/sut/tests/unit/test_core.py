import pytest

from tally.core import parse_amount, split


@pytest.mark.parametrize(
    ("text", "cents"),
    [("10", 1000), ("10.5", 1050), ("10.05", 1005), ("0.01", 1)],
)
def test_parse_amount_reads_dollars_and_cents(text, cents):
    assert parse_amount(text) == cents


@pytest.mark.parametrize("text", ["", "abc", "1.234", "-1.00"])
def test_parse_amount_rejects_bad_input(text):
    with pytest.raises(ValueError):
        parse_amount(text)


def test_split_gives_the_odd_cents_to_the_first_shares():
    assert split(1000, 3) == [334, 333, 333]


def test_split_rejects_zero_people():
    with pytest.raises(ValueError):
        split(1000, 0)

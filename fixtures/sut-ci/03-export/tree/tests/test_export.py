import tomllib

from tally import count_words
from tally.export import to_toml


def test_toml_round_trip():
    counts = count_words("one two two")
    assert tomllib.loads(to_toml(counts)) == {"counts": {"one": 1, "two": 2}}

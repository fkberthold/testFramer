from tally import count_words


def test_counts_each_word():
    assert count_words("The cat saw the dog.") == {"the": 2, "cat": 1, "saw": 1, "dog": 1}


def test_empty_text():
    assert count_words("") == {}


def test_punctuation_only():
    assert count_words("-- ... !") == {}

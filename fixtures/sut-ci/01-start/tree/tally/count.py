"""Word counting."""

import string


def count_words(text: str) -> dict[str, int]:
    """Count each word in text, folding case and stripping edge punctuation."""
    counts: dict[str, int] = {}
    for raw in text.split():
        word = raw.strip(string.punctuation).lower()
        if word:
            counts[word] = counts.get(word, 0) + 1
    return counts

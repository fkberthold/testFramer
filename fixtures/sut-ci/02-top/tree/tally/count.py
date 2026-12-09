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


def top(counts: dict[str, int], n: int) -> list[tuple[str, int]]:
    """The n most common words, ties in the order they were first seen."""
    if n < 0:
        raise ValueError("n must be 0 or more")
    order = {word: i for i, word in enumerate(counts)}
    ranked = sorted(counts.items(), key=lambda kv: (-kv[1], order[kv[0]]))
    return ranked[:n]

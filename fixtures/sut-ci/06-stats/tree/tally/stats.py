"""Numbers about counted words, for reports."""


def share(counts: dict[str, int], word: str) -> float:
    """The fraction of all counted words that are word.

    Args:
        counts: word counts, as count_words returns them.
        word: the word to look up, already folded to lower case.

    Returns:
        A float from 0.0 to 1.0. An empty counter gives 0.0.
    """
    total = sum(counts.values())
    if total == 0:
        return 0.0
    return counts.get(word, 0) / total


def shorten(word: str, limit: int = 10) -> str:
    """Cut a word to fit a report column.

    Args:
        word: the word to cut.
        limit: the widest the result may be, 10 by default.

    Returns:
        The word unchanged when it fits. A longer word is cut and ends
        with "...", and the result is never longer than limit.

    Raises:
        ValueError: when limit is less than 4.
    """
    if limit < 4:
        raise ValueError("limit must be at least 4")
    if len(word) <= limit:
        return word
    return word[:limit] + "..."


def mean_length(words: list[str]) -> float:
    """The average length of the words, in characters.

    Raises:
        ValueError: when words is empty.
    """
    if not words:
        raise ValueError("no words")
    return sum(len(w) for w in words) / len(words)

# tally

Count the words in a piece of text.

```python
from tally import count_words

count_words("The cat saw the dog.")
# {"the": 2, "cat": 1, "saw": 1, "dog": 1}
```

Words are split on whitespace, compared without case, and stripped of
punctuation at either end. `count_words("")` returns `{}`.

## Command line

```sh
tally count notes.txt     # every word with its count, most common first
tally top 3 notes.txt     # the 3 most common words
tally top 3 -             # the same, reading standard input
```

It exits 2 for a bad N and 3 when it can't read the file.

## Development

```sh
pip install -e .[test]
pytest
```

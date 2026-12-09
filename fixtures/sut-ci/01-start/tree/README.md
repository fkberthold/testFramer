# tally

Count the words in a piece of text.

```python
from tally import count_words

count_words("The cat saw the dog.")
# {"the": 2, "cat": 1, "saw": 1, "dog": 1}
```

Words are split on whitespace, compared without case, and stripped of
punctuation at either end. `count_words("")` returns `{}`.

## Development

```sh
pip install -e .[test]
pytest
```

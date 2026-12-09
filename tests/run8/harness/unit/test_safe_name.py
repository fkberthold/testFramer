from chat_exporter.utility import safe_name


def test_safe_name_keeps_dots_joins_words_with_hyphen():
    """safe_name keeps dots, turns spaces into one hyphen and drops other symbols.

    Frank picked the code over the docstring on dots (pick intent-doc-3).

    Driver: pick intent-doc-3, doc-3
    Proves: safe_name('a.b c/d!') == 'a.b-cd', so a dot in a chat name stays in the file name
    Oracle: doc-3, docstring sut/chat_exporter/utility.py:866
    Kind: spec
    """
    result = safe_name("a.b c/d!")
    assert result == "a.b-cd"
    assert all(c.isalnum() or c in "-_." for c in result)

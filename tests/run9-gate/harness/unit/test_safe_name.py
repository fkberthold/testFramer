"""safe_name keeps dots, per Frank's pick of code for intent-doc-2."""
from hypothesis import given, strategies as st

from Whatsapp_Chat_Exporter.utility import safe_name


def test_safe_name_keeps_dot_drops_slash():
    """A dot stays, a space becomes a hyphen and a slash is dropped.

    Driver: doc-2, pick intent-doc-2
    Proves: safe_name("a.b c/d") returns "a.b-cd"
    Oracle: doc-2, docstring sut/Whatsapp_Chat_Exporter/utility.py:854
    Kind: spec
    """
    assert safe_name("a.b c/d") == "a.b-cd"


@given(st.text(max_size=40))
def test_safe_name_output_chars_property(text):
    """Output holds only alphanumerics, '-', '_' or '.', never a slash or space.

    Driver: doc-2, pick intent-doc-2
    Proves: for any text, safe_name output has no '/', no whitespace, only alnum or '-_.'
    Oracle: doc-2, docstring sut/Whatsapp_Chat_Exporter/utility.py:854
    Kind: spec
    """
    out = safe_name(text)
    assert "/" not in out
    assert not any(c.isspace() for c in out)
    assert all(c.isalnum() or c in "-_." for c in out)


@given(st.text(max_size=40))
def test_safe_name_bytes_same_as_str_property(text):
    """UTF-8 bytes give the same name as the str they encode.

    Driver: doc-2
    Proves: safe_name(text.encode()) == safe_name(text)
    Oracle: doc-2, docstring sut/Whatsapp_Chat_Exporter/utility.py:854
    Kind: spec
    """
    assert safe_name(text.encode("utf-8")) == safe_name(text)

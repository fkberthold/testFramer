"""--split size parsing, held to the readable_to_bytes docstring."""
import pytest
from hypothesis import given, strategies as st

from Whatsapp_Chat_Exporter.utility import readable_to_bytes


@given(st.from_regex(r"[0-9]{1,13}", fullmatch=True))
def test_readable_to_bytes_digit_string_is_int(s):
    """A plain digit string is a byte count and comes back as int(s).

    Driver: inv-1
    Proves: readable_to_bytes(s) == int(s) for any digit string, leading zeros included
    Oracle: inv-1, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    assert readable_to_bytes(s) == int(s)


def test_readable_to_bytes_one_mb_is_binary_megabyte():
    """The docstring's "1MB" example is 1048576 bytes.

    Driver: inv-1
    Proves: readable_to_bytes("1MB") returns 1048576
    Oracle: inv-1, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    assert readable_to_bytes("1MB") == 1048576


def test_readable_to_bytes_letters_raise_value_error():
    """A string with no number in it is invalid and raises ValueError.

    Driver: doc-3
    Proves: readable_to_bytes("abc") raises ValueError
    Oracle: doc-3, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    with pytest.raises(ValueError):
        readable_to_bytes("abc")


@pytest.mark.xfail(strict=True, raises=None, reason="doc-3 real bug: '1.5' raises KeyError '', not ValueError, so --split 1.5 shows a traceback")
def test_readable_to_bytes_bare_decimal_raises_value_error():
    """A bare decimal has no unit and is not pure bytes, so it raises ValueError.

    Driver: doc-3, pick intent-doc-3
    Proves: readable_to_bytes("1.5") raises ValueError, the error --split turns into its usage message
    Oracle: doc-3, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    with pytest.raises(ValueError):
        readable_to_bytes("1.5")

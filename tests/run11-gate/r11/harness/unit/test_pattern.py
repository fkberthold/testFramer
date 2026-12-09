"""Pattern for the unit layer. Copy this file, then change only the data,
the call and the assertions. Keep a provenance block on every test."""
from hypothesis import given, strategies as st

from Whatsapp_Chat_Exporter.utility import readable_to_bytes


def test_one_megabyte_is_1048576_bytes():
    """A size with a unit turns into bytes, 1024 to a step.

    Driver: doc-4
    Proves: readable_to_bytes("1MB") returns 1048576
    Oracle: doc-4, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    assert readable_to_bytes("1MB") == 1048576


@given(st.integers(min_value=0, max_value=10**12))
def test_plain_number_is_already_bytes(n):
    """A plain number with no unit is a count of bytes.

    Driver: doc-4
    Proves: readable_to_bytes(str(n)) returns n for any whole n from 0 up
    Oracle: doc-4, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    assert readable_to_bytes(str(n)) == n

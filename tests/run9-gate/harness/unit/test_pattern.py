"""Pattern for unit tests. Copy this file, then change the data, the call
and the assertions. Import the SUT function directly. The runner puts this
tree's sut/ first on PYTHONPATH. Keep @given strategies narrow.
"""
from hypothesis import given, strategies as st

from Whatsapp_Chat_Exporter.utility import readable_to_bytes


def test_readable_to_bytes_one_mb():
    """One megabyte in the docstring's format is 1048576 bytes.

    Driver: inv-1
    Proves: readable_to_bytes("1MB") returns 1048576
    Oracle: inv-1
    Kind: spec
    """
    assert readable_to_bytes("1MB") == 1048576


@given(st.integers(min_value=0, max_value=10**12))
def test_readable_to_bytes_plain_digits_property(n):
    """Any plain digit string comes back as the same integer.

    Driver: inv-1
    Proves: readable_to_bytes(str(n)) == n for n from 0 to 10**12
    Oracle: inv-1, docstring sut/Whatsapp_Chat_Exporter/utility.py:96
    Kind: spec
    """
    assert readable_to_bytes(str(n)) == n

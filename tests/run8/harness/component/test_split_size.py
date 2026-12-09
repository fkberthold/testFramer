"""--split with a bad size stops with the documented friendly message."""
import pytest

MSG = ("The value for --split must be pure bytes or use a proper unit "
       "(e.g., 1048576 or 1MB)")


def test_split_bad_unit_gets_friendly_message(cli):
    """--split 100X is refused with the doc-2 message.

    Driver: pick intent-doc-2, doc-2
    Proves: --split 100X exits 2 with the doc-2 message on stderr
    Oracle: doc-2, docstring sut/chat_exporter/utility.py:104-105
    Kind: spec
    """
    r = cli(["-a", "--split", "100X"])
    assert r.code == 2
    assert MSG in r.stderr
    assert "error:" in r.stderr


@pytest.mark.xfail(strict=True, reason="doc-2 real bug: unitless decimal raises KeyError")
def test_split_unitless_decimal_gets_friendly_message(cli):
    """--split 1.5 is refused with the doc-2 message, not a traceback.

    Driver: pick intent-doc-2, doc-2
    Proves: --split 1.5 exits 2 with the doc-2 message on stderr
    Oracle: doc-2, docstring sut/chat_exporter/utility.py:104-105
    Kind: spec
    """
    r = cli(["-a", "--split", "1.5"])
    assert r.code == 2
    assert MSG in r.stderr
    assert "Traceback" not in r.stderr

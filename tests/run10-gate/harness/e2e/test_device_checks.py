"""Device type and --time-offset checks on the wtsexporter CLI."""
import pytest


@pytest.mark.xfail(strict=True, reason="doc-1 real bug: __main__.py:311 joins the device flags with and, so -a -i passes")
def test_two_device_types_are_refused(wts):
    """Giving -a and -i together stops with the one device type error.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, doc-1
    Proves: wtsexporter -a -i exits 2 with "You must define only one device type."
    Oracle: doc-1
    Kind: spec
    """
    r = wts("-a", "-i")
    assert r.code == 2, r.stderr
    assert "You must define only one device type." in r.stderr


def test_time_offset_14_passes_the_check(wts):
    """--time-offset 14 is the top of the allowed range.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, doc-12
    Proves: wtsexporter -a --time-offset 14 is not refused by argument parsing
    Oracle: doc-12
    Kind: spec
    """
    r = wts("-a", "--time-offset", "14")
    assert r.code != 2, r.stderr
    assert "invalid choice" not in r.stderr


def test_time_offset_15_is_refused(wts):
    """--time-offset 15 is out of range.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, doc-12
    Proves: wtsexporter -a --time-offset 15 exits 2 with "invalid choice"
    Oracle: doc-12
    Kind: spec
    """
    r = wts("-a", "--time-offset", "15")
    assert r.code == 2, r.stderr
    assert "invalid choice: '15'" in r.stderr

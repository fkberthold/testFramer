"""--date rejects dates before the 2002-01-01 cutoff the code holds."""

import pytest

MSG = "WhatsApp was first released in 2009"


def test_date_before_2002_is_rejected(wts):
    """A --date filter in 2000 exits 2 with the 2009 release message.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, pick intent-doc-2
    Proves: --date "> 2000-01-01 00:00" exits 2 and stderr says WhatsApp was first released in 2009
    Oracle: doc-2
    Kind: spec
    """
    r = wts("-a", "--date", "> 2000-01-01 00:00")
    assert r.code == 2, r.stderr
    assert "error: " + MSG in r.stderr


@pytest.mark.parametrize("when", ["> 2005-01-01 00:00", "> 2002-01-02 00:00"])
def test_date_after_2002_passes_the_check(wts, when):
    """A --date filter after 2002-01-01 passes the date check.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, pick intent-doc-2
    Proves: dates in 2002 and 2005 are not rejected, exit is not 2 and stderr lacks the 2009 message
    Oracle: doc-2
    Kind: spec
    """
    r = wts("-a", "--date", when)
    assert r.code != 2, r.stderr
    assert MSG not in r.stderr

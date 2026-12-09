import pytest


@pytest.mark.xfail(strict=True, reason="doc-4 real bug: a false Dependencies error follows the -b error, __main__.py:447 returns 1")
def test_key_without_backup_names_only_missing_b(wts):
    """Android -k without -b names the missing -b and nothing else.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py, doc-4
    Proves: -a -k key with no -b logs the -b error and no missing-dependency error
    Oracle: doc-4
    Kind: spec
    """
    r = wts("-a", "-k", "key")
    out = r.stdout + r.stderr
    assert "You must specify the backup file with -b and a key with -k" in out
    assert "ERROR" in out.split("You must specify")[0].splitlines()[-1]
    assert "Dependencies of decrypt_backup" not in out

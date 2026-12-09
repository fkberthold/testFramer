"""Documented argument rules that refuse a bad combination."""


def test_headline_without_placeholder_is_refused(cli):
    """--headline without '??' is refused with the documented message.

    Driver: doc-7
    Proves: --headline lacking '??' exits 2 with the doc-7 message on stderr
    Oracle: doc-7
    Kind: spec
    """
    r = cli(["-a", "--headline", "My chat"])
    assert r.code == 2
    assert "--headline must contain '??' for replacement." in r.stderr
    assert "error:" in r.stderr


def test_no_html_without_other_output_is_refused(cli):
    """--no-html with neither -j nor --txt is refused.

    Driver: doc-10
    Proves: --no-html alone exits 2 with the doc-10 message on stderr
    Oracle: doc-10
    Kind: spec
    """
    r = cli(["-a", "--no-html"])
    assert r.code == 2
    assert ("You must either specify a JSON output file, text file output "
            "directory or enable HTML output.") in r.stderr
    assert "error:" in r.stderr

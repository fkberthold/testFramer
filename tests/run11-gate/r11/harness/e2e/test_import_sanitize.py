"""--import of a legacy JSON export keeps only safe HTML, end to end."""
import json

from invoke import run_cli

JID = "15551230002@s.whatsapp.net"


def test_import_keeps_only_link_and_break(tmp_path):
    """Legacy HTML in an imported message keeps <a href> and <br>, drops <script>.

    Driver: doc-9
    Proves: --import of a JSON message marked safe exits 0, HTML has hialert(1)<br><a href=...>link</a>, no script tag or onclick
    Oracle: doc-9
    Kind: spec
    """
    msg = {"from_me": False, "timestamp": 1700000000, "time": "22:13", "key_id": "K1",
           "safe": True, "meta": True,
           "data": 'hi<script>alert(1)</script><br><a href="https://example.com/x" onclick="x()">link</a>'}
    chat = {"type": "android", "name": "Bob", "messages": {"1": msg}}
    (tmp_path / "in.json").write_text(json.dumps({JID: chat}))
    r = run_cli(["--import", "-j", "in.json", "-o", "out", "--no-avatar"], cwd=tmp_path)
    assert r.exit_code == 0, r.stderr
    html = "".join(p.read_text() for p in (tmp_path / "out").glob("*.html"))
    assert "<script>alert(1)</script>" not in html
    assert 'hialert(1)<br><a href="https://example.com/x">link</a>' in html
    assert "onclick" not in html

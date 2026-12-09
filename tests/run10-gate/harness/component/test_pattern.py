"""Pattern for component tests. Copy it, then change the data, the call and the asserts."""
import os
from pathlib import Path

from Whatsapp_Chat_Exporter import utility


def test_pattern_sanitize_except_keeps_only_br(workdir):
    """sanitize_except keeps <br> and drops every other tag, from this tree's sut/.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/utility.py
    Proves: the layer imports this tree's sut/ and the docstring's one allowed tag survives
    Oracle: docstring sut/Whatsapp_Chat_Exporter/utility.py:131
    Kind: spec
    """
    sut = Path(os.environ["FRAMER_SUT"]).resolve()
    assert Path(utility.__file__).resolve().is_relative_to(sut)

    src = workdir / "in.html"
    src.write_text("hi<br><b>bold</b>")
    out = str(utility.sanitize_except(src.read_text()))
    assert "<br>" in out
    assert "<b>" not in out

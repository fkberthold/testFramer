import pytest

from boxes import surface


@pytest.mark.xfail(reason="doc-1001 real bug: sut/src/boxes/__init__.py:16 counts three faces, not six")
def test_surface_is_twice_the_three_faces(box):
    """Driver: doc-1001
    Proves: a 2 by 3 by 4 box has a surface of 52
    Oracle: doc-1001
    Kind: spec
    """
    assert surface(*box) == 52

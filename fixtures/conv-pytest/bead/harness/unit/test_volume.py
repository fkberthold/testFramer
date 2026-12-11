from boxes import volume


def test_volume_is_width_by_height_by_depth(box):
    """The space inside is the three sides multiplied.

    Driver: hole sut/src/boxes/__init__.py:9-11
    Proves: a 2 by 3 by 4 box holds 24
    Oracle: docstring sut/src/boxes/__init__.py:10
    Kind: spec
    """
    assert volume(*box) == 24

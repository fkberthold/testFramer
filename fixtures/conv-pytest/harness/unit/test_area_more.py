from boxes import area


def test_area_of_the_top_face(box):
    """The top face is width by depth.

    Driver: hole sut/src/boxes/__init__.py:4-6
    Proves: area of a 2 by 4 face is 8
    Oracle: docstring sut/src/boxes/__init__.py:5
    Kind: spec
    """
    width, _, depth = box
    assert area(width, depth) == 8

from boxes import area


def test_area_of_the_front_face(box):
    width, height, _ = box
    assert area(width, height) == 6

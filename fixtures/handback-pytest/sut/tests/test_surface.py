from boxes import surface


def test_surface_counts_six_faces(box):
    assert surface(*box) == 52

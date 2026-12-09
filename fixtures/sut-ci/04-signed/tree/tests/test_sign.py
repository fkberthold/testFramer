from tally.sign import service_key, sign

# The signature the sync service published for this payload.
PUBLISHED = "b5a6c3a2f2b1d6c7f7e43a7b4f3d1c5e9a0b8c2d4e6f8a1b3c5d7e9f0a2b4c6d"


def test_sign_is_stable():
    assert sign(b"tally", b"k") == sign(b"tally", b"k")


def test_signature_matches_the_service():
    assert sign(b"tally", service_key()) == PUBLISHED

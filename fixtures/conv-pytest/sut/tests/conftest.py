import pytest


@pytest.fixture
def box():
    """A 2 by 3 by 4 box, as (width, height, depth)."""
    return (2, 3, 4)

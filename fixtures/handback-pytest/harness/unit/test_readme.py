import os
from pathlib import Path


def test_the_readme_names_the_volume():
    """The README says the package measures a box's volume.

    Driver: stake 1, doc-1
    Proves: README.md names the volume among the sizes
    Oracle: doc-1
    Kind: spec
    """
    text = (Path(os.environ["FRAMER_SUT"]) / "README.md").read_text()
    assert "volume" in text

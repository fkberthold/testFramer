"""Pattern test. Copy this file and change only the data, the call and the asserts."""


def test_help_prints_usage(wts):
    """wtsexporter --help exits 0 and prints its usage line.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py
    Proves: the invoker runs the tree's wtsexporter and captures exit code and stdout
    Oracle: none
    Kind: characterization
    """
    r = wts("--help")
    assert r.code == 0, r.stderr
    assert r.stdout.startswith("usage: wtsexporter")


def test_run_dir_holds_only_what_the_run_wrote(wts, tmp_path):
    """A run's dir holds the copied input and nothing the run did not write.

    Driver: hotspot sut/Whatsapp_Chat_Exporter/__main__.py
    Proves: wts copies inputs in, reports no written files for --help, leaves the original alone
    Oracle: none
    Kind: characterization
    """
    src = tmp_path / "note.txt"
    src.write_text("x")
    r = wts("--help", inputs=[src])
    assert r.files == []
    assert sorted(p.name for p in r.cwd.iterdir()) == ["note.txt"]
    assert r.cwd != tmp_path and src.read_text() == "x"

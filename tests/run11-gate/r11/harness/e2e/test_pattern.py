"""Pattern for the e2e layer. Copy this file, then change only the
arguments, the expected exit code and the expected message."""
from invoke import run_cli


def test_include_with_letters_is_refused(tmp_path):
    """A chat filter that is not a phone number is refused with a hint.

    Driver: doc-6
    Proves: -a --include 852abc exits 2 and names the phone number rule on stderr
    Oracle: doc-6
    Kind: spec
    """
    r = run_cli(["-a", "--include", "852abc"], cwd=tmp_path)
    assert r.exit_code == 2
    assert "Enter a phone number in the chat filter." in r.stderr

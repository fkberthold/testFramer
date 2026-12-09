"""The --help description keeps its current wording."""


def test_help_description_names_html_history(cli):
    """--help prints the parser description with its HTML history phrase.

    Driver: survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_9
    Proves: --help exits 0 and its description reads "parser that will give you the history of your Messenger conversations in HTML and JSON"
    Oracle: char-2
    Kind: characterization
    """
    r = cli(["--help"])
    assert r.code == 0
    text = " ".join(r.stdout.split())
    assert ("database parser that will give you the history of your "
            "Messenger conversations in HTML and JSON.") in text

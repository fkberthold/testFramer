"""Survivor test: the help groups device flags under a Device Type heading."""


def test_help_lists_device_type_group(cli):
    """--help shows a Device Type section that holds the device flags.

    Driver: survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_38
    Proves: --help prints a "Device Type:" heading, and --robot and --hand come after it
    Oracle: char-6
    Kind: characterization
    """
    r = cli(["--help"])
    assert r.code == 0
    assert "\nDevice Type:\n" in r.stdout
    section = r.stdout.split("\nDevice Type:\n", 1)[1]
    assert "--robot" in section
    assert "--hand" in section

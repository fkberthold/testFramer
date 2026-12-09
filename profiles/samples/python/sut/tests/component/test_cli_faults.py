from unittest import mock

from tally import cli


def test_cli_reports_a_core_failure_as_exit_2(capsys):
    # Inject a fault from a collaborator, the in-process form of a chaos test.
    with mock.patch("tally.cli.split", side_effect=ValueError("boom")):
        assert cli.main(["10.00", "3"]) == 2
    assert "boom" in capsys.readouterr().err

from tally.web import handle


def test_handle_returns_shares_as_strings():
    assert handle("total=10.00&people=3") == (200, {"shares": ["3.34", "3.33", "3.33"]})


def test_handle_reports_bad_input_as_400():
    status, body = handle("total=abc&people=3")
    assert status == 400
    assert "error" in body


def test_handle_reports_missing_fields_as_400():
    status, _ = handle("people=3")
    assert status == 400

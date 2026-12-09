from kiosk.money import format_cents


def test_dollars_and_cents():
    assert format_cents(1250) == "$12.50"


def test_pads_cents():
    assert format_cents(5) == "$0.05"


def test_negative_amounts_put_the_sign_first():
    assert format_cents(-75) == "-$0.75"


def test_euro_sign():
    assert format_cents(990, "EUR") == "€9.90"


def test_pound_sign():
    assert format_cents(1500, "GBP") == "£15.00"


def test_unknown_currency_shows_its_code():
    assert format_cents(1000, "CAD") == "10.00 CAD"

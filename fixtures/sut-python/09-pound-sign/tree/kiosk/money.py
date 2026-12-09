"""Money is integer cents everywhere. This module only formats it for people."""

SYMBOLS = {"USD": "$", "EUR": "€", "GBP": "£"}


def format_cents(cents: int, currency: str = "USD") -> str:
    """Format cents for display: 1250 is "$12.50" and -75 is "-$0.75"."""
    sign = "-" if cents < 0 else ""
    whole, part = divmod(abs(cents), 100)
    symbol = SYMBOLS.get(currency)
    if symbol is None:
        return f"{sign}{whole}.{part:02d} {currency}"
    return f"{sign}{symbol}{whole}.{part:02d}"

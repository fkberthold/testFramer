"""Money parsing and splitting. All amounts are whole cents."""

import re

_AMOUNT = re.compile(r"(\d+)(?:\.(\d{1,2}))?")


def parse_amount(text: str) -> int:
    """Return the cents in a string like "12.34". Raise ValueError otherwise."""
    match = _AMOUNT.fullmatch(text)
    if match is None:
        raise ValueError(f"not an amount: {text!r}")
    dollars, cents = match.groups()
    return int(dollars) * 100 + int((cents or "0").ljust(2, "0"))


def format_amount(cents: int) -> str:
    return f"{cents // 100}.{cents % 100:02d}"


def split(total_cents: int, people: int) -> list[int]:
    """Split a total into shares that differ by at most one cent.

    The leftover cents go to the first shares, so the shares always add up
    to the total.
    """
    if people < 1:
        raise ValueError("people must be at least 1")
    base, extra = divmod(total_cents, people)
    return [base + 1 if i < extra else base for i in range(people)]

"""Write counts out for other tools."""


def to_toml(counts: dict[str, int]) -> str:
    """Counts as a TOML table named counts. Needs the tomli-w package."""
    import tomli_w

    return tomli_w.dumps({"counts": counts})

"""Sign uploads for the sync service."""

import hashlib
import hmac
import os


def service_key() -> bytes:
    """The sync service key, from TALLY_SERVICE_KEY."""
    key = os.environ.get("TALLY_SERVICE_KEY")
    if not key:
        raise RuntimeError("TALLY_SERVICE_KEY is not set")
    return key.encode()


def sign(payload: bytes, key: bytes) -> str:
    """Hex HMAC-SHA256 of payload under key."""
    return hmac.new(key, payload, hashlib.sha256).hexdigest()

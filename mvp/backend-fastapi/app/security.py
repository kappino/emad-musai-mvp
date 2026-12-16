"""Primitive di sicurezza condivise. Gestisce hash dei token e delle password, generazione delle sessioni e timestamp coerenti.

Confini del modulo: i modelli descrivono i dati, le primitive di sicurezza restano centralizzate
e il motore di navigazione non dipende dalla presentazione Flutter.
"""

import hashlib
import secrets
from datetime import datetime, timedelta, timezone

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError

from .config import SESSION_TTL_DAYS

_ph = PasswordHasher()


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def session_expiry_iso() -> str:
    return (datetime.now(timezone.utc) + timedelta(days=SESSION_TTL_DAYS)).isoformat()


def hash_password(password: str) -> str:
    return _ph.hash(password)


def verify_password(password: str, password_hash: str) -> bool:
    try:
        return _ph.verify(password_hash, password)
    except VerifyMismatchError:
        return False


def hash_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode("utf-8")).hexdigest()


def generate_session_token() -> tuple[str, str]:
    raw = secrets.token_urlsafe(32)
    return raw, hash_token(raw)

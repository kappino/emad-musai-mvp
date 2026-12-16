"""Dipendenze FastAPI condivise. Risolve il curatore autenticato, verifica l'ambito del museo e applica i limiti di frequenza per login ed endpoint AI.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import ipaddress
import time
from collections import defaultdict, deque
from dataclasses import dataclass
from datetime import datetime, timezone

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .config import AI_RATE_LIMIT_PER_MIN
from .database import get_db
from .security import hash_token

_bearer = HTTPBearer(auto_error=False)
_rate_buckets: dict[str, deque[float]] = defaultdict(deque)
_login_rate_buckets: dict[str, deque[float]] = defaultdict(deque)
_AI_RATE_LIMIT = AI_RATE_LIMIT_PER_MIN
_AI_RATE_WINDOW_SECONDS = 60.0
_LOGIN_RATE_LIMIT = 10
_LOGIN_RATE_WINDOW_SECONDS = 60.0


def _is_trusted_proxy(host: str | None) -> bool:
    """Accetta header inoltrati solo se la connessione arriva da loopback o rete privata (es. Cloudflare Tunnel/Docker)."""
    if not host:
        return False
    try:
        addr = ipaddress.ip_address(host)
        return addr.is_loopback or addr.is_private
    except ValueError:
        return host in {"localhost", "testclient"}


def _client_ip(request: Request) -> str:
    peer = request.client.host if request.client else "unknown"
    if _is_trusted_proxy(peer):
        forwarded = (
            request.headers.get("cf-connecting-ip")
            or (request.headers.get("x-forwarded-for") or "").split(",")[0].strip()
        )
        if forwarded:
            return forwarded
    return peer


def _check_bucket(
    buckets: dict[str, deque[float]],
    key: str,
    limit: int,
    window_seconds: float,
    detail: str,
) -> None:
    now = time.monotonic()
    bucket = buckets[key]
    cutoff = now - window_seconds
    while bucket and bucket[0] < cutoff:
        bucket.popleft()
    if len(bucket) >= limit:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=detail,
        )
    bucket.append(now)


def enforce_ai_rate_limit(request: Request) -> None:
    """Rate limit per IP (30 req/min) sugli endpoint AI pubblici."""
    _check_bucket(
        _rate_buckets,
        _client_ip(request),
        _AI_RATE_LIMIT,
        _AI_RATE_WINDOW_SECONDS,
        "Troppe richieste AI in un minuto. Riprova tra poco.",
    )


def enforce_login_rate_limit(request: Request) -> None:
    """Rate limit per IP (10 tentativi/min) sul login curatore."""
    _check_bucket(
        _login_rate_buckets,
        _client_ip(request),
        _LOGIN_RATE_LIMIT,
        _LOGIN_RATE_WINDOW_SECONDS,
        "Troppi tentativi di accesso. Riprova tra un minuto.",
    )


def get_optional_curator(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> "AuthenticatedCurator | None":
    if credentials is None or credentials.scheme.lower() != "bearer":
        return None
    try:
        return get_current_curator(credentials)
    except HTTPException:
        return None


@dataclass(frozen=True)
class AuthenticatedCurator:
    id: int
    name: str
    email: str
    museum_id: str
    token_hash: str

    def assert_museum(self, target_museum_id: str) -> None:
        if target_museum_id.strip().lower() != self.museum_id.strip().lower():
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Accesso negato: questo account curatore appartiene a un altro museo.",
            )


def get_current_curator(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> AuthenticatedCurator:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Autenticazione curatore richiesta.",
        )

    token_hash = hash_token(credentials.credentials)
    expired = False
    with get_db() as conn:
        row = conn.execute(
            """
            SELECT c.id, c.name, c.email, c.museum_id, s.expires_at
            FROM sessions s
            JOIN curators c ON c.id = s.curator_id
            WHERE s.token_hash = ?
            """,
            (token_hash,),
        ).fetchone()
        if row is not None and datetime.fromisoformat(row["expires_at"]) <= datetime.now(timezone.utc):
            conn.execute("DELETE FROM sessions WHERE token_hash = ?", (token_hash,))
            expired = True

    if row is None:
        raise HTTPException(status_code=401, detail="Sessione non valida.")
    if expired:
        raise HTTPException(status_code=401, detail="Sessione scaduta.")
    return AuthenticatedCurator(
        id=row["id"],
        name=row["name"],
        email=row["email"],
        museum_id=row["museum_id"],
        token_hash=token_hash,
    )

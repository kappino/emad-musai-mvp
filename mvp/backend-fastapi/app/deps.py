import time
from collections import defaultdict, deque
from dataclasses import dataclass
from datetime import datetime, timezone

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .database import get_db
from .security import hash_token

_bearer = HTTPBearer(auto_error=False)
_rate_buckets: dict[str, deque[float]] = defaultdict(deque)
_AI_RATE_LIMIT = 30
_AI_RATE_WINDOW_SECONDS = 60.0


def enforce_ai_rate_limit(request: Request) -> None:
    """Rate limit leggero per IP (30 req/min) sugli endpoint AI pubblici."""
    ip = (
        request.headers.get("cf-connecting-ip")
        or (request.headers.get("x-forwarded-for") or "").split(",")[0].strip()
        or (request.client.host if request.client else "unknown")
    )
    now = time.monotonic()
    bucket = _rate_buckets[ip]
    cutoff = now - _AI_RATE_WINDOW_SECONDS
    while bucket and bucket[0] < cutoff:
        bucket.popleft()
    if len(bucket) >= _AI_RATE_LIMIT:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Troppe richieste AI in un minuto. Riprova tra poco.",
        )
    bucket.append(now)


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
    token_hash: str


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
            SELECT c.id, c.name, c.email, s.expires_at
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
        token_hash=token_hash,
    )

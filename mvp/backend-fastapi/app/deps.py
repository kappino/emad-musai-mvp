from dataclasses import dataclass
from datetime import datetime, timezone

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .database import get_db
from .security import hash_token

_bearer = HTTPBearer(auto_error=False)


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

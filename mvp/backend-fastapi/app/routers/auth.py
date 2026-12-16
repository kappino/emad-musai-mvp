"""API di autenticazione del curatore. Gestisce login, recupero della sessione corrente e logout, delegando verifica e persistenza ai servizi condivisi.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

from fastapi import APIRouter, Depends, HTTPException, Response, status

from ..database import get_db
from ..deps import AuthenticatedCurator, enforce_login_rate_limit, get_current_curator
from ..schemas import CuratorOut, LoginRequest, LoginResponse
from ..security import generate_session_token, session_expiry_iso, utc_now_iso, verify_password

router = APIRouter(prefix="/api/auth", tags=["auth"])


@router.post("/login", response_model=LoginResponse)
def login(payload: LoginRequest, _: None = Depends(enforce_login_rate_limit)):
    with get_db() as conn:
        row = conn.execute(
            "SELECT id, name, email, museum_id, password_hash, created_at FROM curators WHERE email = ?",
            (payload.email.lower(),),
        ).fetchone()
        if row is None or not verify_password(payload.password, row["password_hash"]):
            raise HTTPException(status_code=401, detail="Credenziali non valide.")
        raw_token, token_hash = generate_session_token()
        conn.execute(
            "INSERT INTO sessions (token_hash, curator_id, created_at, expires_at) VALUES (?, ?, ?, ?)",
            (token_hash, row["id"], utc_now_iso(), session_expiry_iso()),
        )
    return LoginResponse(
        token=raw_token,
        curator=CuratorOut(
            id=row["id"],
            name=row["name"],
            email=row["email"],
            museum_id=row["museum_id"],
            created_at=row["created_at"],
        ),
    )


@router.get("/me", response_model=CuratorOut)
def me(curator: AuthenticatedCurator = Depends(get_current_curator)):
    with get_db() as conn:
        row = conn.execute(
            "SELECT id, name, email, museum_id, created_at FROM curators WHERE id = ?",
            (curator.id,),
        ).fetchone()
    return CuratorOut(**dict(row))


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(curator: AuthenticatedCurator = Depends(get_current_curator)):
    with get_db() as conn:
        conn.execute("DELETE FROM sessions WHERE token_hash = ?", (curator.token_hash,))
    return Response(status_code=status.HTTP_204_NO_CONTENT)

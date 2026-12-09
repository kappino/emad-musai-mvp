import sqlite3
from contextlib import contextmanager
from typing import Iterator

from .config import CURATOR_DEMO_EMAIL, CURATOR_DEMO_PASSWORD, DATA_DIR, DB_PATH, SQL_DIR
from .security import hash_password, utc_now_iso


def _configure_connection(conn: sqlite3.Connection) -> None:
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("PRAGMA journal_mode = WAL")
    conn.execute("PRAGMA busy_timeout = 5000")


def init_db() -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    schema_file = SQL_DIR / "schema_sqlite.sql"
    seed_file = SQL_DIR / "seed_mann.sql"

    conn = sqlite3.connect(DB_PATH)
    try:
        _configure_connection(conn)
        conn.executescript(schema_file.read_text(encoding="utf-8"))
        # Popola il catalogo MANN se vuoto
        count = conn.execute("SELECT COUNT(*) FROM artworks").fetchone()[0]
        if count == 0 and seed_file.is_file():
            conn.executescript(seed_file.read_text(encoding="utf-8"))
        # Crea account curatore demo se assente
        existing = conn.execute(
            "SELECT id FROM curators WHERE email = ?", (CURATOR_DEMO_EMAIL,)
        ).fetchone()
        if existing is None:
            conn.execute(
                "INSERT INTO curators (name, email, password_hash, created_at) VALUES (?, ?, ?, ?)",
                (
                    "Curatore MANN Napoli",
                    CURATOR_DEMO_EMAIL,
                    hash_password(CURATOR_DEMO_PASSWORD),
                    utc_now_iso(),
                ),
            )
            conn.commit()
    finally:
        conn.close()


@contextmanager
def get_db() -> Iterator[sqlite3.Connection]:
    conn = sqlite3.connect(DB_PATH)
    _configure_connection(conn)
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()

import json
import sqlite3
from contextlib import contextmanager
from typing import Iterator

from .config import (
    CURATOR_DEMO_EMAIL,
    CURATOR_DEMO_PASSWORD,
    DATA_DIR,
    DB_PATH,
    SQL_DIR,
    UFFIZI_CURATOR_EMAIL,
    UFFIZI_CURATOR_PASSWORD,
)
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
        # Migrazione sicura multi-museo per DB esistenti
        for tbl in ("curators", "artworks", "curated_tours"):
            cols = {r[1] for r in conn.execute(f"PRAGMA table_info({tbl})").fetchall()}
            if "museum_id" not in cols:
                conn.execute(f"ALTER TABLE {tbl} ADD COLUMN museum_id TEXT NOT NULL DEFAULT 'mann'")
        vq_cols = {r[1] for r in conn.execute("PRAGMA table_info(visitor_questions)").fetchall()}
        if "is_gap" not in vq_cols:
            conn.execute("ALTER TABLE visitor_questions ADD COLUMN is_gap INTEGER NOT NULL DEFAULT 0")
        # Popola il catalogo MANN se vuoto (12 capolavori + 111 Open Data Wikidata)
        count = conn.execute("SELECT COUNT(*) FROM artworks WHERE museum_id = 'mann'").fetchone()[0]
        if count == 0 and seed_file.is_file():
            conn.executescript(seed_file.read_text(encoding="utf-8"))
        od_mann = SQL_DIR / "seed_opendata_mann.sql"
        if count < 20 and od_mann.is_file():
            conn.executescript(od_mann.read_text(encoding="utf-8"))
        # Popola il catalogo Galleria degli Uffizi se vuoto (10 capolavori + 40 Open Data Wikidata)
        uffizi_seed = SQL_DIR / "seed_uffizi.sql"
        uffizi_count = conn.execute("SELECT COUNT(*) FROM artworks WHERE museum_id = 'uffizi'").fetchone()[0]
        if uffizi_count == 0 and uffizi_seed.is_file():
            conn.executescript(uffizi_seed.read_text(encoding="utf-8"))
        od_uffizi = SQL_DIR / "seed_opendata_uffizi.sql"
        if uffizi_count < 20 and od_uffizi.is_file():
            conn.executescript(od_uffizi.read_text(encoding="utf-8"))
        # Crea account curatori separati per museo se assenti
        seed_curators = [
            ("Curatore MANN Napoli", CURATOR_DEMO_EMAIL, "mann", CURATOR_DEMO_PASSWORD),
            ("Curatore Galleria degli Uffizi", UFFIZI_CURATOR_EMAIL, "uffizi", UFFIZI_CURATOR_PASSWORD),
        ]
        for cname, cemail, cmuseum, cpass in seed_curators:
            existing = conn.execute(
                "SELECT id FROM curators WHERE email = ?", (cemail,)
            ).fetchone()
            if existing is None:
                conn.execute(
                    "INSERT INTO curators (name, email, museum_id, password_hash, created_at) VALUES (?, ?, ?, ?, ?)",
                    (cname, cemail, cmuseum, hash_password(cpass), utc_now_iso()),
                )
        conn.commit()
        # Popola percorsi tematici ufficiali MANN se assenti
        tours_count = conn.execute("SELECT COUNT(*) FROM curated_tours").fetchone()[0]
        if tours_count == 0:
            code_to_id = {
                r["code"]: r["id"]
                for r in conn.execute("SELECT id, code FROM artworks").fetchall()
            }
            seed_tours = [
                (
                    "Collezione Farnese",
                    "Collezione",
                    "Le grandi sculture marmoree romane ed ellenistiche del Livello 0.",
                    30,
                    ["MANN-6001", "MANN-6374", "MANN-6033", "MANN-6020", "MANN-6002"],
                ),
                (
                    "Pompei · Mosaici e Affreschi",
                    "Collezione",
                    "I mosaici della Casa del Fauno e gli affreschi pompeiani (Livelli 1–2).",
                    25,
                    ["MANN-9991", "MANN-10020", "MANN-9084"],
                ),
                (
                    "Scultura Greca e Bronzi",
                    "Tema",
                    "Canone classico, democrazia ateniese e Villa dei Papiri di Ercolano.",
                    25,
                    ["MANN-6009", "MANN-6011", "MANN-5626"],
                ),
            ]
            now = utc_now_iso()
            for title, cat, desc, mins, codes in seed_tours:
                ids = [code_to_id[c] for c in codes if c in code_to_id]
                if ids:
                    conn.execute(
                        """
                        INSERT INTO curated_tours
                            (title, category, description, estimated_minutes, artwork_ids_json, created_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                        (title, cat, desc, mins, json.dumps(ids), now),
                    )
            conn.commit()
        # Popola percorsi tematici ufficiali Uffizi se assenti
        uff_tours = conn.execute(
            "SELECT COUNT(*) FROM curated_tours WHERE museum_id = 'uffizi'"
        ).fetchone()[0]
        if uff_tours == 0:
            code_to_id = {
                r["code"]: r["id"]
                for r in conn.execute(
                    "SELECT id, code FROM artworks WHERE museum_id = 'uffizi'"
                ).fetchall()
            }
            uffizi_seed_tours = [
                (
                    "Botticelli e Leonardo",
                    "Collezione",
                    "Dal Giotto di Sala 2 a Botticelli (Sale 10–14) fino a Leonardo (Sala 35).",
                    35,
                    ["UFF-8344", "UFF-878", "UFF-8360", "UFF-1618", "UFF-1594"],
                ),
                (
                    "Michelangelo e Raffaello",
                    "Tema",
                    "Il Tondo Doni (Sala 38) e la Madonna del Cardellino (Sala 41) nell'Ala Ovest.",
                    20,
                    ["UFF-1456", "UFF-1447"],
                ),
                (
                    "Tiziano e Caravaggio (1° Piano)",
                    "Piano",
                    "Venere di Urbino (Sala 83), Medusa e Bacco di Caravaggio (Sala 90).",
                    25,
                    ["UFF-1437", "UFF-1351", "UFF-5312"],
                ),
            ]
            now = utc_now_iso()
            for title, cat, desc, mins, codes in uffizi_seed_tours:
                ids = [code_to_id[c] for c in codes if c in code_to_id]
                if ids:
                    conn.execute(
                        """
                        INSERT INTO curated_tours
                            (museum_id, title, category, description, estimated_minutes, artwork_ids_json, created_at)
                        VALUES ('uffizi', ?, ?, ?, ?, ?, ?)
                        """,
                        (title, cat, desc, mins, json.dumps(ids), now),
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

"""Persistenza SQLite del progetto. Gestisce connessioni, schema, migrazioni e dati iniziali dei musei, preservando gli aggiornamenti editoriali dei curatori.

La descrizione iniziale identifica il compito specifico del modulo; le funzioni esposte sono riutilizzate dai router e dai servizi che ne dipendono.
"""

import json
import sqlite3
from pathlib import Path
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


def _seed_official_guide(conn: sqlite3.Connection) -> None:
    """Importa la playlist e le trascrizioni in tabelle normalizzate, una sola volta per versione."""
    manifest_path = SQL_DIR / "mann_official_guide.json"
    if not manifest_path.is_file():
        return

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    schema_version = manifest.get("schema_version")
    tour_id = manifest.get("id")
    source = manifest.get("source") or {}
    stops = manifest.get("stops") or []
    expected_count = manifest.get("stop_count")

    if not isinstance(schema_version, int) or not tour_id or not isinstance(source, dict):
        raise RuntimeError("Manifest audioguida MANN non valido: metadati obbligatori mancanti.")
    if not isinstance(stops, list) or not stops or expected_count != len(stops):
        raise RuntimeError("Manifest audioguida MANN non valido: numero di tappe incoerente.")

    migration_name = f"official_guide:{tour_id}:v{schema_version}"
    if conn.execute(
        "SELECT 1 FROM seed_migrations WHERE name = ?", (migration_name,)
    ).fetchone():
        return

    transcript_name = source.get("transcript_file")
    transcript_path = SQL_DIR / str(transcript_name or "")
    if not transcript_path.is_file():
        raise RuntimeError(
            f"Trascrizioni audioguida MANN non trovate: {transcript_path.name or 'file non indicato'}."
        )
    transcripts = json.loads(transcript_path.read_text(encoding="utf-8"))
    if not isinstance(transcripts, dict):
        raise RuntimeError("File trascrizioni audioguida MANN non valido.")

    artwork_rows = conn.execute(
        "SELECT id, code FROM artworks WHERE museum_id = ?",
        (manifest.get("museum_id", "mann"),),
    ).fetchall()
    code_to_id = {row["code"]: int(row["id"]) for row in artwork_rows}

    normalized_stops = []
    for expected_sequence, stop in enumerate(stops, start=1):
        if not isinstance(stop, dict) or stop.get("sequence") != expected_sequence:
            raise RuntimeError(
                f"Sequenza audioguida MANN non valida alla tappa {expected_sequence}."
            )
        code = stop.get("artwork_code")
        artwork_id = code_to_id.get(code)
        transcript_key = stop.get("transcript_key")
        transcript = transcripts.get(transcript_key)
        if artwork_id is None:
            raise RuntimeError(
                f"Opera {code!r} della tappa {expected_sequence} non presente nel catalogo MANN."
            )
        if not isinstance(transcript, str) or not transcript.strip():
            raise RuntimeError(
                f"Trascrizione mancante per la tappa {expected_sequence} ({transcript_key!r})."
            )

        map_marker = stop.get("map_marker")
        marker_page = map_marker.get("page") if isinstance(map_marker, dict) else None
        marker_number = map_marker.get("number") if isinstance(map_marker, dict) else None
        normalized_stops.append(
            (
                tour_id,
                expected_sequence,
                artwork_id,
                str(stop.get("title") or "").strip(),
                stop.get("duration_seconds"),
                str(transcript_key),
                transcript,
                stop.get("source_video_url"),
                marker_page,
                marker_number,
                str(stop.get("map_mapping") or ""),
            )
        )

    if len({row[2] for row in normalized_stops}) != len(normalized_stops):
        raise RuntimeError("Il manifest audioguida MANN contiene opere duplicate.")

    now = utc_now_iso()
    conn.execute(
        """
        INSERT INTO official_tours (
            id, museum_id, title, source_type, source_url, source_language,
            transcript_file, map_reference, stop_count,
            listed_video_duration_seconds, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            museum_id = excluded.museum_id,
            title = excluded.title,
            source_type = excluded.source_type,
            source_url = excluded.source_url,
            source_language = excluded.source_language,
            transcript_file = excluded.transcript_file,
            map_reference = excluded.map_reference,
            stop_count = excluded.stop_count,
            listed_video_duration_seconds = excluded.listed_video_duration_seconds,
            updated_at = excluded.updated_at
        """,
        (
            tour_id,
            manifest.get("museum_id", "mann"),
            manifest.get("title", ""),
            source.get("type", "youtube_playlist"),
            source.get("url", ""),
            source.get("language", "en"),
            transcript_name,
            source.get("map_reference", ""),
            expected_count,
            manifest.get("listed_video_duration_seconds"),
            now,
            now,
        ),
    )
    conn.execute("DELETE FROM official_tour_stops WHERE tour_id = ?", (tour_id,))
    conn.executemany(
        """
        INSERT INTO official_tour_stops (
            tour_id, sequence, artwork_id, video_title, duration_seconds,
            transcript_key, transcript, source_video_url,
            map_marker_page, map_marker_number, map_mapping
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        normalized_stops,
    )
    conn.execute(
        "INSERT INTO seed_migrations (name, applied_at) VALUES (?, ?)",
        (migration_name, now),
    )
    conn.commit()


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
        # Popola percorsi tematici ufficiali MANN (audioguida) e Uffizi se assenti
        ag_seed = SQL_DIR / "seed_mann_audioguide.sql"
        ag_seed_version = "mann_audioguide_v1"
        seed_applied = conn.execute(
            "SELECT 1 FROM seed_migrations WHERE name = ?",
            (ag_seed_version,),
        ).fetchone()
        if ag_seed.exists() and seed_applied is None:
            # I seed editoriali contengono UPDATE su opere preesistenti. Se il
            # catalogo audioguida è già presente, registriamo il seed come
            # applicato senza sovrascrivere eventuali correzioni del curatore.
            seeded_guide_artworks = conn.execute(
                """
                SELECT COUNT(*)
                FROM artworks
                WHERE museum_id = 'mann' AND code LIKE 'MANN-AG-%'
                """
            ).fetchone()[0]
            if seeded_guide_artworks < 29:
                conn.executescript(ag_seed.read_text(encoding="utf-8"))
            conn.execute(
                "INSERT INTO seed_migrations (name, applied_at) VALUES (?, ?)",
                (ag_seed_version, utc_now_iso()),
            )
            conn.commit()

        # Ripristina le sale candidate Open Data precedentemente sovrascritte
        # dal seed audioguida. Il suffisso "(Open Data)" resta per distinguerle
        # dalle collocazioni verificate da un curatore.
        room_migration = "mann_opendata_rooms_v1"
        room_migration_applied = conn.execute(
            "SELECT 1 FROM seed_migrations WHERE name = ?",
            (room_migration,),
        ).fetchone()
        room_migration_file = SQL_DIR / "migration_restore_mann_opendata_rooms.sql"
        if room_migration_applied is None and room_migration_file.is_file():
            conn.executescript(room_migration_file.read_text(encoding="utf-8"))
            conn.execute(
                "INSERT INTO seed_migrations (name, applied_at) VALUES (?, ?)",
                (room_migration, utc_now_iso()),
            )
            conn.commit()

        _seed_official_guide(conn)
        # Sostituisci i vecchi tour legacy MANN (o tour seed incompleti) con i 5 percorsi ufficiali audioguida
        conn.execute(
            "DELETE FROM curated_tours WHERE museum_id = 'mann' AND title IN ("
            "'Collezione Farnese', 'Pompei · Mosaici e Affreschi', 'Scultura Greca e Bronzi'"
            ")"
        )
        incomplete = conn.execute(
            "SELECT id, artwork_ids_json FROM curated_tours WHERE museum_id = 'mann' AND title = 'Benvenuto al MANN · Giro Completo'"
        ).fetchone()
        if incomplete is not None and len(json.loads(incomplete["artwork_ids_json"] or "[]")) < 40:
            conn.execute(
                "DELETE FROM curated_tours WHERE museum_id = 'mann' AND title IN ("
                "'Benvenuto al MANN · Giro Completo', 'Introduzione & Collezione Farnese', "
                "'Pompei · Mosaici, Affreschi e Vita Quotidiana', 'Campania Romana, Villa dei Papiri e Magna Grecia', 'Collezione Egizia'"
                ")"
            )
        conn.commit()
        _seed_curated_tours(
            conn,
            "mann",
            [
                (
                    "Benvenuto al MANN · Giro Completo",
                    "Collezione",
                    "Percorso completo dall'introduzione storica a Farnese, Campania Romana, Mosaici, Pompei, Villa dei Papiri, Magna Grecia ed Egitto.",
                    120,
                    [
                        "MANN-AG-01", "MANN-AG-02",
                        "MANN-6009", "MANN-6278", "MANN-6001", "MANN-6002", "MANN-6020", "MANN-27611",
                        "MANN-AG-03", "MANN-AG-04", "MANN-6011", "WD-Q3606270", "MANN-AG-05", "MANN-AG-06", "MANN-AG-07",
                        "MANN-AG-08", "MANN-AG-09", "MANN-109982", "MANN-10020", "MANN-AG-10", "MANN-AG-11",
                        "MANN-AG-12", "MANN-AG-13", "MANN-AG-14", "MANN-AG-15",
                        "MANN-AG-16", "MANN-AG-17", "MANN-AG-18", "MANN-8996", "MANN-9084",
                        "MANN-AG-19", "MANN-5625", "MANN-5628",
                        "MANN-AG-20", "MANN-AG-21", "MANN-AG-22", "MANN-AG-23", "MANN-AG-24",
                        "MANN-AG-25", "MANN-AG-26", "MANN-AG-27", "MANN-AG-28", "MANN-AG-29",
                    ],
                ),
                (
                    "Introduzione & Collezione Farnese",
                    "Collezione",
                    "Storia del museo, Statua di Ferdinando IV e i grandi marmi e gemme Farnese al Livello 0.",
                    35,
                    ["MANN-AG-01", "MANN-AG-02", "MANN-6009", "MANN-6278", "MANN-6001", "MANN-6002", "MANN-6020", "MANN-27611"],
                ),
                (
                    "Pompei · Mosaici, Affreschi e Vita Quotidiana",
                    "Tema",
                    "Dall'introduzione al museo ai mosaici, Gabinetto Segreto, vita quotidiana, Plastico di Pompei, Tempio di Iside e affreschi.",
                    55,
                    [
                        "MANN-AG-01",
                        "MANN-AG-08", "MANN-AG-09", "MANN-109982", "MANN-10020", "MANN-AG-10", "MANN-AG-11",
                        "MANN-AG-12", "MANN-AG-13", "MANN-AG-14", "MANN-AG-15",
                        "MANN-AG-16", "MANN-AG-17", "MANN-AG-18", "MANN-8996", "MANN-9084",
                    ],
                ),
                (
                    "Campania Romana, Villa dei Papiri e Magna Grecia",
                    "Tema",
                    "Campania in Età Romana al Livello 0, bronzi della Villa dei Papiri e capolavori della Magna Grecia al Livello 2.",
                    55,
                    [
                        "MANN-AG-01",
                        "MANN-AG-03", "MANN-AG-04", "MANN-6011", "WD-Q3606270", "MANN-AG-05", "MANN-AG-06", "MANN-AG-07",
                        "MANN-AG-19", "MANN-5625", "MANN-5628",
                        "MANN-AG-20", "MANN-AG-21", "MANN-AG-22", "MANN-AG-23", "MANN-AG-24",
                    ],
                ),
                (
                    "Collezione Egizia",
                    "Piano",
                    "La seconda collezione egizia più importante d'Italia al Livello -1 (Sale 17–23).",
                    25,
                    ["MANN-AG-01", "MANN-AG-25", "MANN-AG-26", "MANN-AG-27", "MANN-AG-28", "MANN-AG-29"],
                ),
            ],
        )
        _seed_curated_tours(
            conn,
            "uffizi",
            [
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
            ],
        )
        # Sostituisci immagine errata (Priapus) su Storia del Museo (Benvenuto)
        conn.execute(
            "UPDATE artworks SET image_url = ? WHERE museum_id = 'mann' AND code = 'MANN-AG-01' AND image_url LIKE '%Priapus%'",
            ("https://commons.wikimedia.org/wiki/Special:FilePath/Museo_Archeologico_Nazionale_di_Napoli_-_Facciata.jpg?width=960",),
        )
        conn.commit()
    finally:
        conn.close()


def _seed_curated_tours(conn: sqlite3.Connection, museum_id: str, tours: list[tuple]) -> None:
    count = conn.execute(
        "SELECT COUNT(*) FROM curated_tours WHERE museum_id = ?", (museum_id,)
    ).fetchone()[0]
    if count > 0:
        return
    code_to_id = {
        r["code"]: r["id"]
        for r in conn.execute(
            "SELECT id, code FROM artworks WHERE museum_id = ?", (museum_id,)
        ).fetchall()
    }
    now = utc_now_iso()
    for title, cat, desc, mins, codes in tours:
        ids = [code_to_id[c] for c in codes if c in code_to_id]
        if ids:
            conn.execute(
                """
                INSERT INTO curated_tours
                    (museum_id, title, category, description, estimated_minutes, artwork_ids_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (museum_id, title, cat, desc, mins, json.dumps(ids), now),
            )
    conn.commit()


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

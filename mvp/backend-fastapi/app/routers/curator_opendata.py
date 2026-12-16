"""Integrazione Open Data del curatore. Interroga Wikidata, normalizza gli identificativi e importa nel catalogo solo gli elementi selezionati e non duplicati.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import logging
import re
import sqlite3

import httpx
from fastapi import APIRouter, Depends, HTTPException

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..schemas import (
    OpenDataCandidateOut,
    OpenDataImportRequest,
    OpenDataImportResponse,
    OpenDataPreviewRequest,
    OpenDataPreviewResponse,
    UNMAPPED_COORDS,
)
from ..security import utc_now_iso
from ..utils import ensure_https

logger = logging.getLogger("musai.curator.opendata")
router = APIRouter()

_QID_PATTERN = re.compile(r"Q\d+\Z")
_DEFAULT_MUSEUM_QID = {"mann": "Q637248", "uffizi": "Q51252"}


def _normalize_wikidata_qid(value: str | None) -> str:
    """Restituisce un QID canonico oppure una stringa vuota se il valore non è valido.

    L'interfaccia accetta identificativi minuscoli, mentre database e richieste
    esterne utilizzano gli identificativi Wikidata canonici in maiuscolo.
    """
    candidate = (value or "").strip().upper()
    return candidate if _QID_PATTERN.fullmatch(candidate) else ""


@router.post("/api/curator/opendata/preview", response_model=OpenDataPreviewResponse)
async def preview_opendata_artworks(
    payload: OpenDataPreviewRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Interroga in tempo reale Wikidata SPARQL per scoprire opere Open Data del museo."""
    qid = _normalize_wikidata_qid(payload.qid or _DEFAULT_MUSEUM_QID.get(curator.museum_id, ""))
    if not qid:
        raise HTTPException(
            status_code=400,
            detail="QID Wikidata non valido (es. Q637248 per MANN, Q51252 per Uffizi).",
        )

    sparql = f"""
    SELECT ?item ?itemLabel ?itemDescription ?creatorLabel ?inception ?image WHERE {{
      ?item wdt:P195 wd:{qid} .
      OPTIONAL {{ ?item wdt:P170 ?creator . }}
      OPTIONAL {{ ?item wdt:P571 ?inception . }}
      OPTIONAL {{ ?item wdt:P18 ?image . }}
      SERVICE wikibase:label {{ bd:serviceParam wikibase:language "it,en" . }}
    }}
    LIMIT {payload.limit}
    """
    try:
        async with httpx.AsyncClient(
            timeout=15.0,
            headers={
                "Accept": "application/sparql-results+json",
                "User-Agent": "MusAI-MuseumGuide/1.0 (https://musai.kappino.me)",
            },
        ) as client:
            resp = await client.get(
                "https://query.wikidata.org/sparql",
                params={"query": sparql, "format": "json"},
            )
            resp.raise_for_status()
            bindings = resp.json().get("results", {}).get("bindings", [])
    except Exception:
        logger.exception("Errore query Wikidata SPARQL per qid=%s", qid)
        raise HTTPException(
            status_code=502,
            detail="Portale Open Data Wikidata temporaneamente non raggiungibile.",
        )

    with get_db() as conn:
        existing_rows = conn.execute(
            "SELECT code, LOWER(title) AS ltitle FROM artworks WHERE museum_id = ?",
            (curator.museum_id,),
        ).fetchall()
    existing_codes = {r["code"].upper() for r in existing_rows}
    existing_titles = {r["ltitle"] for r in existing_rows}

    seen_qids: set[str] = set()
    candidates: list[OpenDataCandidateOut] = []
    for row in bindings:
        uri = (row.get("item") or {}).get("value", "")
        item_qid = _normalize_wikidata_qid(uri.rsplit("/", 1)[-1])
        if not item_qid or item_qid in seen_qids:
            continue
        seen_qids.add(item_qid)

        title = ((row.get("itemLabel") or {}).get("value") or "").strip()
        if not title or title == item_qid:
            continue

        artist = ((row.get("creatorLabel") or {}).get("value") or "Autore anonimo").strip()
        raw_inc = ((row.get("inception") or {}).get("value") or "").strip()
        period = raw_inc[:4] if len(raw_inc) >= 4 and raw_inc[:4].lstrip("-").isdigit() else "Età storica"
        desc = ((row.get("itemDescription") or {}).get("value") or "").strip()
        img = ensure_https(((row.get("image") or {}).get("value") or "").strip())

        code = f"WD-{item_qid}"
        already = code in existing_codes or title.lower() in existing_titles
        candidates.append(
            OpenDataCandidateOut(
                qid=item_qid,
                title=title[:160],
                artist=artist[:160],
                period=period[:120],
                description=desc[:600],
                image_url=img[:500],
                already_imported=already,
            )
        )

    return OpenDataPreviewResponse(
        qid=qid,
        source="Wikidata SPARQL (query.wikidata.org)",
        candidates=candidates,
    )


@router.post("/api/curator/opendata/import", response_model=OpenDataImportResponse)
def import_opendata_artworks(
    payload: OpenDataImportRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Importa nel catalogo del museo le opere Open Data selezionate dal curatore."""
    now = utc_now_iso()
    imported = 0
    skipped = 0
    map_x, map_y = UNMAPPED_COORDS

    with get_db() as conn:
        for item in payload.items:
            qid = _normalize_wikidata_qid(item.qid)
            if not qid:
                skipped += 1
                continue
            code = f"WD-{qid}"
            exists = conn.execute(
                "SELECT 1 FROM artworks WHERE museum_id = ? AND (code = ? OR LOWER(title) = LOWER(?))",
                (curator.museum_id, code, item.title),
            ).fetchone()
            if exists is not None:
                skipped += 1
                continue

            summary = item.description.strip() or f"{item.title} · importata da Open Data Wikidata ({qid})."
            description = (
                f"{summary}\n\nFonte Open Data: Wikidata ({qid}) · Wikimedia Commons."
            )
            try:
                conn.execute(
                    """
                    INSERT INTO artworks (
                        museum_id, code, title, artist, period, floor, floor_label,
                        room, room_order, map_x, map_y, status, status_note,
                        summary, description, image_url, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'exhibited', '', ?, ?, ?, ?)
                    """,
                    (
                        curator.museum_id,
                        code,
                        item.title,
                        item.artist or "Autore anonimo",
                        item.period or "Età storica",
                        0,
                        "Livello 0",
                        "Da posizionare (Open Data)",
                        99,
                        map_x,
                        map_y,
                        summary[:260],
                        description[:2000],
                        item.image_url,
                        now,
                    ),
                )
            except sqlite3.IntegrityError:
                skipped += 1
                continue
            imported += 1

    return OpenDataImportResponse(imported_count=imported, skipped_count=skipped)

"""API editoriali del curatore. Gestisce creazione, modifica e disponibilità delle opere, oltre alla generazione assistita delle schede.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import logging
import sqlite3
from urllib.parse import quote

import httpx
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..llm import generate_text, parse_json_draft
from ..schemas import (
    ArtworkAvailabilityRequest,
    ArtworkOut,
    ArtworkUpsertRequest,
    CuratorDraftRequest,
    CuratorDraftResponse,
)
from ..security import utc_now_iso

logger = logging.getLogger("musai.curator.artworks")
router = APIRouter()

@router.post(
    "/api/curator/artworks",
    response_model=ArtworkOut,
    status_code=status.HTTP_201_CREATED,
)
def create_artwork(
    payload: ArtworkUpsertRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    curator.assert_museum(payload.museum_id)
    updated_at = utc_now_iso()
    try:
        with get_db() as conn:
            cur = conn.execute(
                """
                INSERT INTO artworks (
                    museum_id, code, title, artist, period, floor, floor_label, room, room_order,
                    map_x, map_y, status, status_note, summary, description, image_url, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    payload.museum_id.lower(),
                    payload.code,
                    payload.title,
                    payload.artist,
                    payload.period,
                    payload.floor,
                    payload.floor_label,
                    payload.room,
                    payload.room_order,
                    payload.map_x,
                    payload.map_y,
                    payload.status,
                    payload.status_note,
                    payload.summary,
                    payload.description,
                    payload.image_url,
                    updated_at,
                ),
            )
            row = conn.execute(
                "SELECT * FROM artworks WHERE id = ?", (cur.lastrowid,)
            ).fetchone()
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Codice inventario opera già esistente.")
    return ArtworkOut(**dict(row))


@router.put("/api/curator/artworks/{artwork_id}", response_model=ArtworkOut)
def update_artwork(
    artwork_id: int,
    payload: ArtworkUpsertRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    curator.assert_museum(payload.museum_id)
    updated_at = utc_now_iso()
    try:
        with get_db() as conn:
            existing = conn.execute(
                "SELECT museum_id FROM artworks WHERE id = ?", (artwork_id,)
            ).fetchone()
            if existing is None:
                raise HTTPException(status_code=404, detail="Opera non trovata.")
            curator.assert_museum(existing["museum_id"])
            cur = conn.execute(
                """
                UPDATE artworks SET
                    code = ?, title = ?, artist = ?, period = ?, floor = ?, floor_label = ?,
                    room = ?, room_order = ?, map_x = ?, map_y = ?, status = ?, status_note = ?,
                    summary = ?, description = ?, image_url = ?, updated_at = ?
                WHERE id = ?
                """,
                (
                    payload.code,
                    payload.title,
                    payload.artist,
                    payload.period,
                    payload.floor,
                    payload.floor_label,
                    payload.room,
                    payload.room_order,
                    payload.map_x,
                    payload.map_y,
                    payload.status,
                    payload.status_note,
                    payload.summary,
                    payload.description,
                    payload.image_url,
                    updated_at,
                    artwork_id,
                ),
            )
            if cur.rowcount == 0:
                raise HTTPException(status_code=404, detail="Opera non trovata.")
            row = conn.execute(
                "SELECT * FROM artworks WHERE id = ?", (artwork_id,)
            ).fetchone()
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Codice inventario opera già esistente.")
    return ArtworkOut(**dict(row))


@router.patch(
    "/api/curator/artworks/{artwork_id}/availability",
    response_model=ArtworkOut,
)
def update_artwork_availability(
    artwork_id: int,
    payload: ArtworkAvailabilityRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
        existing = conn.execute(
            "SELECT museum_id FROM artworks WHERE id = ?", (artwork_id,)
        ).fetchone()
        if existing is None:
            raise HTTPException(status_code=404, detail="Opera non trovata.")
        curator.assert_museum(existing["museum_id"])
        row = conn.execute(
            """
            UPDATE artworks SET status = ?, status_note = ?, updated_at = ?
            WHERE id = ?
            RETURNING *
            """,
            (
                payload.status,
                "" if payload.status == "exhibited" else payload.status_note,
                utc_now_iso(),
                artwork_id,
            ),
        ).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Opera non trovata.")
    return ArtworkOut(**dict(row))


async def _fetch_wikipedia_extract(title: str, artist: str = "") -> str:
    clean = title.strip()
    if not clean:
        return ""
    headers = {"User-Agent": "MusAI-MuseumGuide/1.0 (https://musai.kappino.me)"}
    try:
        async with httpx.AsyncClient(timeout=5.0, follow_redirects=True, headers=headers) as client:
            # 1. Prova prima il riepilogo diretto della pagina dell'opera.
            direct_url = f"https://it.wikipedia.org/api/rest_v1/page/summary/{quote(clean.replace(' ', '_'))}"
            resp = await client.get(direct_url)
            if resp.status_code == 200:
                data = resp.json()
                if data.get("type") != "disambiguation" and (data.get("extract") or "").strip():
                    return data["extract"].strip()[:1200]

            # 2. In alternativa cerca per titolo, aggiungendo l'autore quando disponibile.
            query = f"{clean} {artist}".strip() if artist and "anonimo" not in artist.lower() else clean
            search = await client.get(
                "https://it.wikipedia.org/w/api.php",
                params={
                    "action": "query",
                    "list": "search",
                    "srsearch": query,
                    "srlimit": 2,
                    "format": "json",
                },
            )
            if search.status_code != 200:
                logger.warning("Wikipedia search HTTP %s per '%s'", search.status_code, query)
                return ""

            hits = search.json().get("query", {}).get("search") or []
            for hit in hits:
                page_title = hit.get("title", "")
                if not page_title:
                    continue
                s_resp = await client.get(
                    f"https://it.wikipedia.org/api/rest_v1/page/summary/{quote(page_title.replace(' ', '_'))}"
                )
                if s_resp.status_code == 200:
                    data = s_resp.json()
                    if data.get("type") != "disambiguation" and (data.get("extract") or "").strip():
                        return data["extract"].strip()[:1200]
    except Exception as exc:
        logger.warning("Errore fetch Wikipedia per '%s': %s", clean, exc)
    return ""


@router.post("/api/curator/artworks/ai-draft", response_model=CuratorDraftResponse)
async def generate_curator_draft(
    payload: CuratorDraftRequest,
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    """Copilot Curatore: genera riassunto breve + scheda completa con grounding Wikipedia."""
    wiki_extract = await _fetch_wikipedia_extract(payload.title, payload.artist)
    system_prompt = (
        "Sei un curatore museale senior. Trasforma gli appunti e le fonti fornite in una scheda museale "
        "chiara e accurata in italiano. Restituisci SOLO un oggetto JSON valido con due chiavi: "
        '"summary" (1 frase incisiva max 180 caratteri) e "description" (testo divulgativo rigoroso di 80-130 parole). '
        "Usa SOLO fatti presenti nelle note o nella fonte Wikipedia: non inventare parentele, date o dettagli non verificati. "
        "Nessun markdown o testo extra fuori dal JSON."
    )
    notes_block = (
        payload.raw_notes
        if payload.raw_notes
        else "Nessun appunto aggiuntivo: basati solo sui metadati ufficiali e sull'eventuale fonte Wikipedia."
    )
    wiki_block = (
        f"\n\nFonte enciclopedica verificata (Wikipedia):\n{wiki_extract}"
        if wiki_extract
        else ""
    )
    user_prompt = (
        f"Titolo: {payload.title}\n"
        f"Autore: {payload.artist or 'Non specificato'}\n"
        f"Periodo: {payload.period or 'Non specificato'}\n"
        f"Appunti del curatore:\n{notes_block}{wiki_block}"
    )
    try:
        res = await generate_text(
            task_type="curator_draft",
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=0.2,
            provider_override=payload.provider,
            model_override=payload.model,
            json_mode=True,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /ai-draft")
        raise HTTPException(
            status_code=502,
            detail="Servizio generazione bozza temporaneamente non disponibile.",
        )

    summary, description = parse_json_draft(res.text, payload.title)
    return CuratorDraftResponse(
        summary=summary,
        description=description,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )

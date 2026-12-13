import logging
from hashlib import sha256

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Response
from pydantic import TypeAdapter

from ..database import get_db
from ..deps import (
    AuthenticatedCurator,
    enforce_ai_rate_limit,
    get_optional_curator,
)
from ..llm import generate_text
from ..schemas import (
    ArtworkOut,
    AskRequest,
    AskResponse,
    RouteRequest,
    RouteResponse,
    RouteStopOut,
)
from ..security import utc_now_iso

logger = logging.getLogger("musai.artworks")
router = APIRouter(tags=["museum"])
_ARTWORK_LIST = TypeAdapter(list[ArtworkOut])

_LANG_LABEL = {
    "it": "italiano",
    "en": "English",
    "es": "español",
    "fr": "français",
}

_TONE_INSTRUCTION = {
    "standard": "Usa un tono divulgativo, chiaro e coinvolgente (max 120 parole).",
    "kids": "Spiega in modo semplice, giocoso e curioso adatto a bambini di 8-10 anni (max 100 parole).",
    "expert": "Usa un registro storico-artistico approfondito e terminologia tecnica precisa (max 160 parole).",
}

_MUSEUM_NAMES = {
    "mann": "MANN (Museo Archeologico Nazionale di Napoli)",
    "uffizi": "Galleria degli Uffizi di Firenze",
}


@router.get("/api/artworks", response_model=list[ArtworkOut])
def list_artworks(
    museum_id: str = Query("mann"),
    floor: int | None = Query(None, ge=0, le=5),
    q: str | None = Query(None),
    if_none_match: str | None = Header(None),
):
    sql = "SELECT * FROM artworks WHERE museum_id = ?"
    params: list[object] = [museum_id.strip().lower()]
    if floor is not None:
        sql += " AND floor = ?"
        params.append(floor)
    if q and q.strip():
        like = f"%{q.strip()}%"
        sql += " AND (title LIKE ? OR artist LIKE ? OR room LIKE ? OR code LIKE ?)"
        params.extend([like, like, like, like])
    sql += " ORDER BY floor ASC, room_order ASC, id ASC"

    with get_db() as conn:
        rows = conn.execute(sql, tuple(params)).fetchall()
    body = _ARTWORK_LIST.dump_json([ArtworkOut(**dict(r)) for r in rows])
    etag = f'"{sha256(body).hexdigest()}"'
    headers = {"Cache-Control": "private, no-cache", "ETag": etag}
    if if_none_match and any(
        candidate.strip().removeprefix("W/") in (etag, "*")
        for candidate in if_none_match.split(",")
    ):
        return Response(status_code=304, headers=headers)
    return Response(content=body, media_type="application/json", headers=headers)


@router.get("/api/artworks/{artwork_id}", response_model=ArtworkOut)
def get_artwork(artwork_id: int):
    with get_db() as conn:
        row = conn.execute(
            "SELECT * FROM artworks WHERE id = ?", (artwork_id,)
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Opera non trovata.")
    return ArtworkOut(**dict(row))


@router.post("/api/route", response_model=RouteResponse)
def build_focus_route(payload: RouteRequest):
    """Ordina le opere focus per piano/sala e segnala subito eventuali prestiti o restauri."""
    unique_ids = list(dict.fromkeys(payload.artwork_ids))
    placeholders = ",".join("?" for _ in unique_ids)
    with get_db() as conn:
        rows = conn.execute(
            f"SELECT * FROM artworks WHERE id IN ({placeholders}) ORDER BY floor ASC, room_order ASC, id ASC",
            tuple(unique_ids),
        ).fetchall()
    if not rows:
        raise HTTPException(
            status_code=404, detail="Nessuna opera trovata per gli ID indicati."
        )

    stops: list[RouteStopOut] = []
    available_count = 0
    step = 0
    for r in rows:
        art = ArtworkOut(**dict(r))
        available = art.status == "exhibited" and art.has_mapped_location
        if available:
            available_count += 1
            step += 1
            warning = ""
        elif art.status == "exhibited":
            warning = "Posizione in planimetria da verificare."
        elif art.status == "on_loan":
            warning = (
                art.status_note
                or "Opera temporaneamente in prestito presso un altro museo."
            )
        else:
            warning = (
                art.status_note
                or "Opera attualmente in restauro e non visibile in sala."
            )
        stops.append(
            RouteStopOut(
                step=step if available else 0,
                artwork=art,
                available=available,
                warning=warning,
            )
        )

    unavailable_count = len(stops) - available_count
    return RouteResponse(
        total_selected=len(stops),
        available_count=available_count,
        unavailable_count=unavailable_count,
        estimated_minutes=max(10, available_count * 8),
        stops=stops,
    )


@router.post("/api/artworks/{artwork_id}/ask", response_model=AskResponse)
async def ask_artwork_guide(
    artwork_id: int,
    payload: AskRequest,
    _rl: None = Depends(enforce_ai_rate_limit),
    curator: AuthenticatedCurator | None = Depends(get_optional_curator),
):
    """Guida AI conversazionale multilingua ancorata alla scheda ufficiale del curatore."""
    with get_db() as conn:
        row = conn.execute(
            "SELECT * FROM artworks WHERE id = ?", (artwork_id,)
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Opera non trovata.")

    art = dict(row)
    status_desc = {
        "exhibited": f"Esposta attualmente in {art['floor_label']}, {art['room']}.",
        "on_loan": f"NON esposta: in prestito temporaneo. {art['status_note']}",
        "restoration": f"NON esposta: in restauro. {art['status_note']}",
    }[art["status"]]

    museum_name = _MUSEUM_NAMES.get(
        art.get("museum_id", "mann"),
        "MANN (Museo Archeologico Nazionale di Napoli)",
    )
    system_prompt = (
        f"Sei MusAI, guida museale ufficiale di {museum_name}. "
        f"Rispondi ESCLUSIVAMENTE in {_LANG_LABEL[payload.language]}. "
        f"{_TONE_INSTRUCTION[payload.tone]} "
        "Basa la risposta in modo fedele sui dati della scheda ufficiale del curatore qui sotto. "
        "Se il visitatore chiede informazioni non presenti o fuori contesto, dillo con onestà senza inventare fatti.\n\n"
        f"SCHEDA UFFICIALE:\n"
        f"- Opera: {art['title']} ({art['code']})\n"
        f"- Autore/Ambito: {art['artist']}\n"
        f"- Periodo: {art['period']}\n"
        f"- Stato e posizione: {status_desc}\n"
        f"- Riassunto: {art['summary']}\n"
        f"- Descrizione: {art['description']}"
    )

    # Solo un curatore autenticato può scegliere provider/model diversi dal default del server
    eff_provider = payload.provider if curator is not None else None
    eff_model = payload.model if curator is not None else None

    try:
        res = await generate_text(
            task_type="ask_guide",
            system_prompt=system_prompt,
            user_prompt=payload.question,
            temperature=0.3,
            provider_override=eff_provider,
            model_override=eff_model,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /ask (artwork_id=%s)", artwork_id)
        raise HTTPException(
            status_code=502,
            detail="Servizio guida AI temporaneamente non disponibile.",
        )

    created_at = utc_now_iso()
    with get_db() as conn:
        cur = conn.execute(
            """
            INSERT INTO visitor_questions
                (artwork_id, question, answer, language, tone, llm_provider, llm_model, latency_ms, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                artwork_id,
                payload.question,
                res.text,
                payload.language,
                payload.tone,
                res.provider,
                res.model,
                res.latency_ms,
                created_at,
            ),
        )
        qid = cur.lastrowid

    return AskResponse(
        question_id=qid,
        artwork_id=artwork_id,
        question=payload.question,
        answer=res.text,
        language=payload.language,
        tone=payload.tone,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )

import logging
import sqlite3
from hashlib import sha256

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Response, status
from pydantic import TypeAdapter

from ..database import get_db
from ..deps import (
    AuthenticatedCurator,
    enforce_ai_rate_limit,
    get_current_curator,
    get_optional_curator,
)
from ..llm import generate_text, parse_json_draft

logger = logging.getLogger("musai.artworks")
from ..schemas import (
    ArtworkAvailabilityRequest,
    ArtworkDoubtSummaryOut,
    ArtworkOut,
    ArtworkUpsertRequest,
    AskRequest,
    AskResponse,
    CuratorDraftRequest,
    CuratorDraftResponse,
    DoubtsAiSynthesisOut,
    RouteRequest,
    RouteResponse,
    RouteStopOut,
    VisitorQuestionOut,
)
from ..security import utc_now_iso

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
        row = conn.execute("SELECT * FROM artworks WHERE id = ?", (artwork_id,)).fetchone()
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
        raise HTTPException(status_code=404, detail="Nessuna opera trovata per gli ID indicati.")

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
            warning = art.status_note or "Opera temporaneamente in prestito presso un altro museo."
        else:
            warning = art.status_note or "Opera attualmente in restauro e non visibile in sala."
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
        row = conn.execute("SELECT * FROM artworks WHERE id = ?", (artwork_id,)).fetchone()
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


@router.post("/api/curator/artworks", response_model=ArtworkOut, status_code=status.HTTP_201_CREATED)
def create_artwork(
    payload: ArtworkUpsertRequest,
    _: AuthenticatedCurator = Depends(get_current_curator),
):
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
            row = conn.execute("SELECT * FROM artworks WHERE id = ?", (cur.lastrowid,)).fetchone()
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Codice inventario opera già esistente.")
    return ArtworkOut(**dict(row))


@router.put("/api/curator/artworks/{artwork_id}", response_model=ArtworkOut)
def update_artwork(
    artwork_id: int,
    payload: ArtworkUpsertRequest,
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    updated_at = utc_now_iso()
    try:
        with get_db() as conn:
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
            row = conn.execute("SELECT * FROM artworks WHERE id = ?", (artwork_id,)).fetchone()
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Codice inventario opera già esistente.")
    return ArtworkOut(**dict(row))


@router.patch("/api/curator/artworks/{artwork_id}/availability", response_model=ArtworkOut)
def update_artwork_availability(
    artwork_id: int,
    payload: ArtworkAvailabilityRequest,
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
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


@router.post("/api/curator/artworks/ai-draft", response_model=CuratorDraftResponse)
async def generate_curator_draft(
    payload: CuratorDraftRequest,
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    """Copilot Curatore: genera riassunto breve + scheda completa da appunti grezzi."""
    system_prompt = (
        "Sei un curatore museale senior. Trasforma gli appunti grezzi forniti in una scheda museale "
        "chiara e accurata in italiano. Restituisci SOLO un oggetto JSON valido con due chiavi: "
        '"summary" (1 frase incisiva max 180 caratteri) e "description" (testo divulgativo rigoroso di 80-130 parole). '
        "Nessun markdown o testo extra fuori dal JSON."
    )
    notes_block = (
        payload.raw_notes
        if payload.raw_notes
        else "Nessun appunto aggiuntivo: redigi una scheda chiara basandoti solo sui metadati ufficiali sopra, senza inventare dettagli non verificabili."
    )
    user_prompt = (
        f"Titolo: {payload.title}\n"
        f"Autore: {payload.artist or 'Non specificato'}\n"
        f"Periodo: {payload.period or 'Non specificato'}\n"
        f"Appunti del curatore:\n{notes_block}"
    )
    try:
        res = await generate_text(
            task_type="curator_draft",
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=0.2,
            provider_override=payload.provider,
            model_override=payload.model,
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


@router.get("/api/curator/doubts", response_model=list[ArtworkDoubtSummaryOut])
def list_curator_doubts(
    museum_id: str | None = Query(None),
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    """Dashboard Dubbi: opere ordinate per numero di domande ricevute dai visitatori."""
    sql = """
        SELECT a.id, a.title, a.room, a.status, COUNT(q.id) AS questions_count
        FROM artworks a
        LEFT JOIN visitor_questions q ON q.artwork_id = a.id
    """
    params: list[object] = []
    if museum_id and museum_id.strip():
        sql += " WHERE a.museum_id = ?"
        params.append(museum_id.strip().lower())
    sql += " GROUP BY a.id ORDER BY questions_count DESC, a.id ASC"

    with get_db() as conn:
        art_rows = conn.execute(sql, tuple(params)).fetchall()

        result: list[ArtworkDoubtSummaryOut] = []
        for art in art_rows:
            q_rows = conn.execute(
                """
                SELECT * FROM visitor_questions
                WHERE artwork_id = ?
                ORDER BY id DESC
                LIMIT 10
                """,
                (art["id"],),
            ).fetchall()
            result.append(
                ArtworkDoubtSummaryOut(
                    artwork_id=art["id"],
                    artwork_title=art["title"],
                    room=art["room"],
                    status=art["status"],
                    questions_count=art["questions_count"],
                    recent_questions=[VisitorQuestionOut(**dict(q)) for q in q_rows],
                )
            )
    return result


@router.post("/api/curator/artworks/{artwork_id}/doubts-summary", response_model=DoubtsAiSynthesisOut)
async def synthesize_artwork_doubts(
    artwork_id: int,
    provider: str | None = Query(None),
    model: str | None = Query(None),
    _: AuthenticatedCurator = Depends(get_current_curator),
):
    """Sintesi AI dei dubbi emersi dai visitatori su un'opera + suggerimento per aggiornare la scheda."""
    with get_db() as conn:
        art = conn.execute("SELECT title, description FROM artworks WHERE id = ?", (artwork_id,)).fetchone()
        if art is None:
            raise HTTPException(status_code=404, detail="Opera non trovata.")
        q_rows = conn.execute(
            "SELECT question, language FROM visitor_questions WHERE artwork_id = ? ORDER BY id DESC LIMIT 30",
            (artwork_id,),
        ).fetchall()

    if not q_rows:
        raise HTTPException(status_code=400, detail="Nessuna domanda registrata per questa opera.")

    q_list = "\n".join(f"- [{r['language']}] {r['question']}" for r in q_rows)
    system_prompt = (
        "Sei un analista museale AI. Analizza le domande reali poste dai visitatori su un'opera "
        "e restituisci in italiano: 1) i 2-3 dubbi ricorrenti emersi, 2) un suggerimento concreto su cosa "
        "aggiungere alla scheda ufficiale per chiarirli (max 130 parole)."
    )
    user_prompt = f"Opera: {art['title']}\nDomande ricevute:\n{q_list}"

    try:
        res = await generate_text(
            task_type="doubts_summary",
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=0.2,
            provider_override=provider,
            model_override=model,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /doubts-summary (artwork_id=%s)", artwork_id)
        raise HTTPException(
            status_code=502,
            detail="Servizio sintesi dubbi temporaneamente non disponibile.",
        )

    return DoubtsAiSynthesisOut(
        artwork_id=artwork_id,
        questions_analyzed=len(q_rows),
        synthesis=res.text,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )


@router.get("/api/metrics/summary")
def metrics_summary(_: AuthenticatedCurator = Depends(get_current_curator)):
    """Statistiche aggregate delle chiamate LLM (riservate ai curatori autenticati)."""
    with get_db() as conn:
        rows = conn.execute(
            """
            SELECT provider, model, task_type,
                   COUNT(*) AS calls,
                   ROUND(AVG(latency_ms), 1) AS avg_latency_ms,
                   MIN(latency_ms) AS min_latency_ms,
                   MAX(latency_ms) AS max_latency_ms,
                   ROUND(AVG(completion_tokens), 1) AS avg_completion_tokens
            FROM llm_metrics
            GROUP BY provider, model, task_type
            ORDER BY calls DESC
            """
        ).fetchall()
    return [dict(r) for r in rows]

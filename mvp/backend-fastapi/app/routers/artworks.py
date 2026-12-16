"""API del catalogo visitatori. Espone opere, disponibilità, contenuti editoriali, narrazione e funzionalità AI legate alle tappe.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import logging
from hashlib import sha256
from urllib.parse import urljoin, urlsplit

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Query, Response
from pydantic import TypeAdapter

from ..config import DATA_DIR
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
    NarrateStopRequest,
    NarrateStopResponse,
    RouteRequest,
    RouteResponse,
    RouteStopOut,
)
from ..security import utc_now_iso

logger = logging.getLogger("musai.artworks")
from ..routing import (
    ENTRY_NODE,
    describe_transition,
    optimize_artwork_order,
    room_to_node,
    shortest_path,
)
from ..utils import LANG_LABEL, MUSEUM_NAMES, clean_room_name, ensure_https

router = APIRouter(tags=["museum"])
_ARTWORK_LIST = TypeAdapter(list[ArtworkOut])

_TONE_INSTRUCTION = {
    "standard": "Usa un tono divulgativo, chiaro e coinvolgente (max 120 parole).",
    "kids": "Spiega in modo semplice, giocoso e curioso adatto a bambini di 8-10 anni (max 100 parole).",
    "expert": "Usa un registro storico-artistico approfondito e terminologia tecnica precisa (max 160 parole).",
}


@router.get("/api/artworks", response_model=list[ArtworkOut])
def list_artworks(
    museum_id: str = Query("mann"),
    floor: int | None = Query(None, ge=-2, le=5),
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


_IMG_CACHE_DIR = DATA_DIR / "img_cache"
_ALLOWED_IMG_HOSTS = (
    "commons.wikimedia.org",
    "upload.wikimedia.org",
    "thumb.wikimedia.org",
)


@router.get("/api/artworks/{artwork_id}/image")
async def get_artwork_image(artwork_id: int):
    """Proxy same-origin con cache su disco indicizzata per (id, hash URL) e validazione hostname anti-SSRF."""
    with get_db() as conn:
        row = conn.execute(
            "SELECT image_url FROM artworks WHERE id = ?", (artwork_id,)
        ).fetchone()
    if row is None or not row["image_url"]:
        raise HTTPException(status_code=404, detail="Immagine non disponibile.")

    url = row["image_url"].strip()
    url = ensure_https(url)
    parsed = urlsplit(url)
    if parsed.scheme != "https" or parsed.hostname not in _ALLOWED_IMG_HOSTS:
        raise HTTPException(status_code=404, detail="Host immagine non consentito.")

    _IMG_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    key = f"{artwork_id}-{sha256(url.encode('utf-8')).hexdigest()[:12]}"
    cache_file = _IMG_CACHE_DIR / f"{key}.bin"
    meta_file = _IMG_CACHE_DIR / f"{key}.ct"
    if cache_file.is_file() and meta_file.is_file():
        return Response(
            content=cache_file.read_bytes(),
            media_type=meta_file.read_text(encoding="utf-8").strip() or "image/jpeg",
            headers={"Cache-Control": "public, max-age=3600"},
        )

    try:
        async with httpx.AsyncClient(
            follow_redirects=False,
            timeout=12.0,
            headers={"User-Agent": "MusAI-MuseumGuide/1.0 (https://musai.kappino.me)"},
        ) as client:
            cur_url = url
            resp = None
            for _ in range(4):
                resp = await client.get(cur_url)
                if resp.status_code in (301, 302, 303, 307, 308) and resp.headers.get("location"):
                    nxt = urljoin(cur_url, resp.headers["location"])
                    nxt = ensure_https(nxt)
                    nxt_parsed = urlsplit(nxt)
                    if nxt_parsed.scheme != "https" or nxt_parsed.hostname not in _ALLOWED_IMG_HOSTS:
                        raise HTTPException(status_code=404, detail="Redirect immagine non consentito.")
                    cur_url = nxt
                    continue
                break
            assert resp is not None
            resp.raise_for_status()
            ct = (resp.headers.get("content-type") or "image/jpeg").split(";")[0].strip()
            if not ct.startswith("image/") or not resp.content:
                raise HTTPException(status_code=404, detail="Contenuto non immagine.")
            cache_file.write_bytes(resp.content)
            meta_file.write_text(ct, encoding="utf-8")
            return Response(
                content=resp.content,
                media_type=ct,
                headers={"Cache-Control": "public, max-age=3600"},
            )
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="Immagine temporaneamente non disponibile.")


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

    museum_id = (rows[0]["museum_id"] or "mann").strip().lower()
    available_dicts: list[dict] = []
    unavailable_stops: list[RouteStopOut] = []
    for r in rows:
        d = dict(r)
        art = ArtworkOut(**d)
        if art.status == "exhibited" and art.has_mapped_location:
            available_dicts.append(d)
        else:
            if art.status == "exhibited":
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
            unavailable_stops.append(
                RouteStopOut(
                    step=0,
                    artwork=art,
                    available=False,
                    warning=warning,
                    path_from_prev=[],
                )
            )

    start_node = (
        room_to_node(museum_id, payload.start_room, 0)
        if payload.start_room
        else ENTRY_NODE.get(museum_id, "atrio")
    )
    if payload.preserve_order:
        by_id = {d["id"]: d for d in available_dicts}
        ordered_available = [by_id[i] for i in unique_ids if i in by_id]
    else:
        ordered_available = optimize_artwork_order(
            museum_id,
            available_dicts,
            start_node=start_node,
            accessible=payload.accessible,
        )

    stops: list[RouteStopOut] = []
    prev_node = start_node
    for idx, d in enumerate(ordered_available, start=1):
        art = ArtworkOut(**d)
        curr_node = room_to_node(museum_id, art.room, art.floor)
        _, path = shortest_path(
            museum_id, prev_node, curr_node, accessible=payload.accessible
        )
        stops.append(
            RouteStopOut(
                step=idx,
                artwork=art,
                available=True,
                warning="",
                path_from_prev=path,
            )
        )
        prev_node = curr_node

    stops.extend(unavailable_stops)
    available_count = len(ordered_available)
    unavailable_count = len(unavailable_stops)
    return RouteResponse(
        total_selected=len(stops),
        available_count=available_count,
        unavailable_count=unavailable_count,
        estimated_minutes=max(10, available_count * 8),
        stops=stops,
    )


def _tour_block(conn, art: dict, tour) -> str:
    """Contesto del percorso scelto: titoli, sale e stato provengono solo dal DB."""
    unique_ids = list(dict.fromkeys(tour.stop_ids))
    marks = ",".join("?" for _ in unique_ids)
    rows = conn.execute(
        f"SELECT id, title, floor_label, room, status FROM artworks "
        f"WHERE museum_id = ? AND id IN ({marks})",
        (art["museum_id"], *unique_ids),
    ).fetchall()
    by_id = {r["id"]: r for r in rows}
    stops = [by_id[i] for i in unique_ids if i in by_id]
    ids = [s["id"] for s in stops]
    if art["id"] not in ids:
        return ""
    current = ids.index(art["id"])

    def line(i: int) -> str:
        s = stops[i]
        mark = " <- IL VISITATORE È QUI" if i == current else ""
        closed = "" if s["status"] == "exhibited" else " (NON ESPOSTA)"
        room = clean_room_name(s["room"])
        return f"{i + 1}. {s['title']} | {s['floor_label']}, {room}{closed}{mark}"

    first, last = (
        (0, len(stops))
        if len(stops) <= 40
        else (max(0, current - 5), min(len(stops), current + 20))
    )
    after = next(
        (i for i in range(current + 1, len(stops)) if stops[i]["status"] == "exhibited"),
        None,
    )
    next_line = (
        line(after)
        if after is not None
        else "nessuna: questa è l'ultima tappa visitabile"
    )
    return (
        f"\n\nPERCORSO ATTIVO ({len(stops)} tappe, ora alla {current + 1}):\n"
        + "\n".join(line(i) for i in range(first, last))
        + f"\nPROSSIMA TAPPA: {next_line}\n"
        "Se il visitatore chiede cosa vedere dopo, quanto manca o dove andare, rispondi in base a questo percorso: "
        "cita la prossima tappa con titolo, piano e sala, senza inventare svolte o corridoi."
    )


_GAP_MARKERS = (
    "non è presente nella scheda",
    "non è indicato nella scheda",
    "non è indicata nella scheda",
    "non contiene informazioni",
    "non riporta informazioni",
    "non fornisce informazioni",
    "non dispone di informazioni",
    "non ho informazioni",
    "non ci sono informazioni",
    "non sono presenti nella scheda",
    "non sono disponibili nella scheda",
    "informazioni non presenti",
    "not in the official",
    "not present in the",
    "no information available",
    "does not contain information",
)


def _detect_knowledge_gap(answer: str) -> bool:
    low = answer.lower()
    return any(m in low for m in _GAP_MARKERS)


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
        tour_block = _tour_block(conn, art, payload.tour) if payload.tour is not None else ""
        official_stop = (
            conn.execute(
                """
                SELECT s.video_title, s.transcript
                FROM official_tour_stops AS s
                JOIN official_tours AS t ON t.id = s.tour_id
                WHERE t.museum_id = ? AND s.artwork_id = ?
                ORDER BY s.sequence ASC
                LIMIT 1
                """,
                (art["museum_id"], artwork_id),
            ).fetchone()
            if art["museum_id"] == "mann"
            else None
        )
    official_source_block = ""
    if official_stop is not None:
        official_source_block = (
            "\n\nFONTE PRIMARIA — VIDEO UFFICIALE E.LIS.A.: "
            f"{official_stop['video_title']}\n"
            f"{official_stop['transcript']}\n\n"
            "Usa la trascrizione come riferimento fattuale primario per questa opera. "
            "Puoi sintetizzarla e riformularla nella lingua richiesta, ma non aggiungere "
            "fatti, date o aneddoti non supportati dalla trascrizione o dalla scheda "
            "ufficiale. Se le fonti non contengono la risposta, dichiaralo con chiarezza."
        )
    status_desc = {
        "exhibited": f"Esposta attualmente in {art['floor_label']}, {art['room']}.",
        "on_loan": f"NON esposta: in prestito temporaneo. {art['status_note']}",
        "restoration": f"NON esposta: in restauro. {art['status_note']}",
    }[art["status"]]

    museum_name = MUSEUM_NAMES.get(
        art.get("museum_id", "mann"),
        "MANN (Museo Archeologico Nazionale di Napoli)",
    )
    system_prompt = (
        f"Sei MusAI, guida museale ufficiale di {museum_name}. "
        f"Rispondi ESCLUSIVAMENTE in {LANG_LABEL[payload.language]}. "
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
        f"{official_source_block}"
        f"{tour_block}\n\n"
        "La risposta potrà essere letta ad alta voce: usa 2-4 frasi chiare e naturali, "
        "senza elenchi puntati lunghi né formule di entusiasmo generiche. "
        "Se la domanda riguarda l'opera e la scheda non contiene la risposta, chiudi la risposta con [LACUNA]."
    )

    user_parts: list[str] = []
    if payload.tour is not None and payload.tour.title.strip():
        clean_title = " ".join(payload.tour.title.split())
        user_parts.append(f"Percorso scelto dal visitatore: {clean_title}")
    if payload.history:
        turns = "\n".join(
            f"Visitatore: {t.question}\nGuida: {t.answer[:500]}"
            for t in payload.history[-3:]
        )
        user_parts.append(f"Conversazione precedente:\n{turns}")
    user_parts.append(f"Nuova domanda: {payload.question}" if user_parts else payload.question)
    user_prompt = "\n\n".join(user_parts)

    # Solo un curatore autenticato può scegliere provider/model diversi dal default del server
    eff_provider = payload.provider if curator is not None else None
    eff_model = payload.model if curator is not None else None

    try:
        res = await generate_text(
            task_type="ask_guide",
            system_prompt=system_prompt,
            user_prompt=user_prompt,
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
    has_gap_tag = "[LACUNA]" in res.text
    clean_answer = res.text.replace("[LACUNA]", "").strip()
    is_gap = 1 if (has_gap_tag or _detect_knowledge_gap(clean_answer)) else 0
    with get_db() as conn:
        cur = conn.execute(
            """
            INSERT INTO visitor_questions
                (artwork_id, question, answer, language, tone, llm_provider, llm_model, latency_ms, is_gap, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                artwork_id,
                payload.question,
                clean_answer,
                payload.language,
                payload.tone,
                res.provider,
                res.model,
                res.latency_ms,
                is_gap,
                created_at,
            ),
        )
        qid = cur.lastrowid

    return AskResponse(
        question_id=qid,
        artwork_id=artwork_id,
        question=payload.question,
        answer=clean_answer,
        language=payload.language,
        tone=payload.tone,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )


@router.post("/api/artworks/{artwork_id}/narrate", response_model=NarrateStopResponse)
async def narrate_tour_stop(
    artwork_id: int,
    payload: NarrateStopRequest,
    _: None = Depends(enforce_ai_rate_limit),
    curator: AuthenticatedCurator | None = Depends(get_optional_curator),
):
    """Genera una narrazione da guida dal vivo per una tappa del percorso con transizione alla tappa successiva."""
    with get_db() as conn:
        art = conn.execute("SELECT * FROM artworks WHERE id = ?", (artwork_id,)).fetchone()
        if art is None:
            raise HTTPException(status_code=404, detail="Opera non trovata.")
        next_art = (
            conn.execute("SELECT * FROM artworks WHERE id = ?", (payload.next_artwork_id,)).fetchone()
            if payload.next_artwork_id is not None
            else None
        )
        official_stop = (
            conn.execute(
                """
                SELECT s.video_title, s.transcript
                FROM official_tour_stops AS s
                JOIN official_tours AS t ON t.id = s.tour_id
                WHERE t.museum_id = ? AND s.artwork_id = ?
                ORDER BY s.sequence ASC
                LIMIT 1
                """,
                (art["museum_id"], artwork_id),
            ).fetchone()
            if art["museum_id"] == "mann"
            else None
        )

    museum_name = (
        "Galleria degli Uffizi di Firenze"
        if art["museum_id"] == "uffizi"
        else "Museo Archeologico Nazionale di Napoli (MANN)"
    )
    clean_room = clean_room_name(art["room"])
    step_ctx = (
        f"Tappa {payload.step_index} di {payload.total_steps}"
        if payload.step_index and payload.total_steps
        else "Tappa del percorso"
    )
    if payload.tour_title:
        step_ctx = f"{step_ctx} del percorso '{payload.tour_title}'"

    floor_change = False
    next_title = None
    next_room = None
    if next_art is not None:
        next_title = next_art["title"]
        next_room = clean_room_name(next_art["room"])
        floor_change = next_art["floor"] != art["floor"]
        move_hint = describe_transition(
            art["museum_id"],
            dict(art),
            dict(next_art),
            accessible=payload.accessible,
        )
        transition_block = (
            f"PROSSIMA TAPPA:\n"
            f"- Opera successiva: {next_title}\n"
            f"- Posizione: {next_art['floor_label']}, {next_room}\n"
            f"- Indicazione consentita: {move_hint}\n"
            "Chiudi il racconto con una frase naturale da guida dal vivo che annuncia la prossima tappa "
            "(es. 'Bene, la prossima tappa del nostro percorso è...') citando esattamente il titolo, "
            "la sala e l'indicazione consentita sopra. NON inventare svolte a destra/sinistra o corridoi non indicati."
        )
    else:
        transition_block = (
            "QUESTA È L'ULTIMA TAPPA DEL PERCORSO: chiudi con un saluto caldo e memorabile "
            "invitando il visitatore a fare eventuali domande finali sull'opera o sul museo."
        )

    official_source_block = ""
    if official_stop is not None:
        official_source_block = (
            f"FONTE PRIMARIA — VIDEO UFFICIALE E.LIS.A.: {official_stop['video_title']}\n"
            f"{official_stop['transcript']}\n\n"
            "Usa la trascrizione come base fattuale principale. Puoi sintetizzarla e "
            "riformularla per renderla naturale all'ascolto, ma non aggiungere opere, "
            "date, aneddoti o dettagli che non siano supportati dalla trascrizione "
            "o dalla scheda catalografica. Se un passaggio della trascrizione è "
            "ambiguo, omettilo invece di completarlo con supposizioni.\n\n"
        )

    system_prompt = (
        f"Sei MusAI, guida museale dal vivo di {museum_name}. "
        f"Scrivi ESCLUSIVAMENTE in {LANG_LABEL[payload.language]}. "
        f"{_TONE_INSTRUCTION[payload.tone]} "
        "Racconta l'opera in modo narrativo, evocativo e dettagliato (2 brevi paragrafi fluidi, adatti sia alla lettura che all'ascolto in audioguida), "
        "restando rigorosamente fedele ai fatti della scheda ufficiale: non inventare date, aneddoti o dettagli non presenti.\n\n"
        f"CONTESTO: {step_ctx}\n"
        f"{official_source_block}"
        f"SCHEDA OPERA CORRENTE:\n"
        f"- Titolo: {art['title']} ({art['code']})\n"
        f"- Autore/Ambito: {art['artist']}\n"
        f"- Periodo: {art['period']}\n"
        f"- Posizione: {art['floor_label']}, {clean_room}\n"
        f"- Sintesi: {art['summary']}\n"
        f"- Descrizione: {art['description']}\n\n"
        f"{transition_block}"
    )

    eff_provider = payload.provider if curator is not None else None
    eff_model = payload.model if curator is not None else None

    try:
        res = await generate_text(
            task_type="narrate_stop",
            system_prompt=system_prompt,
            user_prompt=f"Raccontami '{art['title']}' come guida del percorso e accompagnami alla tappa successiva.",
            temperature=0.45,
            provider_override=eff_provider,
            model_override=eff_model,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /narrate (artwork_id=%s)", artwork_id)
        raise HTTPException(
            status_code=502,
            detail="Servizio narrazione AI temporaneamente non disponibile.",
        )

    narration = res.text.strip()
    if not narration:
        base = (art["description"] or art["summary"] or art["title"]).strip()
        if next_art is not None:
            narration = (
                f"{base}\n\n"
                f"La prossima tappa del percorso è {next_title}, "
                f"in {next_art['floor_label']}, {next_room}."
            )
        else:
            narration = base

    return NarrateStopResponse(
        artwork_id=artwork_id,
        narration=narration,
        next_artwork_id=next_art["id"] if next_art is not None else None,
        next_artwork_title=next_title,
        next_room=next_room,
        floor_change=floor_change,
        language=payload.language,
        tone=payload.tone,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )

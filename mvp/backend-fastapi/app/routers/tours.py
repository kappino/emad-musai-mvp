"""API dei percorsi museali. Gestisce percorsi curati e personalizzati, selezione delle tappe e generazione di proposte tramite LLM.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import json
import logging
import re

from fastapi import APIRouter, Depends, HTTPException, Query, status

from ..database import get_db
from ..deps import (
    AuthenticatedCurator,
    enforce_ai_rate_limit,
    get_current_curator,
    get_optional_curator,
)
from ..llm import extract_json_object, generate_text
from ..schemas import (
    CustomTourPlanRequest,
    CustomTourPlanResponse,
    TourAiDraftRequest,
    TourAiDraftResponse,
    TourCreateIn,
    TourOut,
    UNMAPPED_COORDS,
)
from ..security import utc_now_iso

logger = logging.getLogger("musai.tours")
from ..routing import optimize_artwork_order
from ..utils import clean_room_name

router = APIRouter(prefix="/api/tours", tags=["tours"])


def _row_to_tour(row) -> TourOut:
    try:
        ids = [int(x) for x in json.loads(row["artwork_ids_json"] or "[]")]
    except Exception:
        ids = []
    return TourOut(
        id=row["id"],
        museum_id=row["museum_id"] if "museum_id" in row.keys() else "mann",
        title=row["title"],
        category=row["category"],
        description=row["description"],
        estimated_minutes=row["estimated_minutes"],
        artwork_ids=ids,
        created_at=row["created_at"],
    )


@router.get("", response_model=list[TourOut])
def list_tours(museum_id: str = Query("mann")):
    target_museum = museum_id.strip().lower()
    with get_db() as conn:
        rows = conn.execute(
            "SELECT * FROM curated_tours WHERE museum_id = ? ORDER BY id ASC",
            (target_museum,),
        ).fetchall()
        official = conn.execute(
            """
            SELECT id FROM official_tours
            WHERE museum_id = ?
            ORDER BY id ASC
            LIMIT 1
            """,
            (target_museum,),
        ).fetchone()
        official_ids = []
        if official is not None:
            official_ids = [
                int(stop["artwork_id"])
                for stop in conn.execute(
                    """
                    SELECT artwork_id
                    FROM official_tour_stops
                    WHERE tour_id = ?
                    ORDER BY sequence ASC
                    """,
                    (official["id"],),
                ).fetchall()
            ]

    tours = []
    for row in rows:
        tour = _row_to_tour(row)
        if (
            target_museum == "mann"
            and tour.title == "Benvenuto al MANN · Giro Completo"
            and official_ids
        ):
            tour = tour.model_copy(update={"artwork_ids": official_ids})
        tours.append(tour)
    return tours


@router.post("", response_model=TourOut, status_code=status.HTTP_201_CREATED)
def create_tour(
    payload: TourCreateIn,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    curator.assert_museum(payload.museum_id)
    target_museum = payload.museum_id.strip().lower()
    unique_ids = list(dict.fromkeys(payload.artwork_ids))
    now = utc_now_iso()
    with get_db() as conn:
        cur = conn.execute(
            """
            INSERT INTO curated_tours
                (museum_id, title, category, description, estimated_minutes, artwork_ids_json, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (
                target_museum,
                payload.title.strip(),
                payload.category,
                payload.description.strip(),
                payload.estimated_minutes,
                json.dumps(unique_ids),
                now,
            ),
        )
        row = conn.execute(
            "SELECT * FROM curated_tours WHERE id = ?", (cur.lastrowid,)
        ).fetchone()
    return _row_to_tour(row)


@router.delete("/{tour_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_tour(
    tour_id: int,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
        existing = conn.execute(
            "SELECT museum_id FROM curated_tours WHERE id = ?", (tour_id,)
        ).fetchone()
        if existing is None:
            raise HTTPException(status_code=404, detail="Percorso non trovato.")
        curator.assert_museum(existing["museum_id"])
        conn.execute("DELETE FROM curated_tours WHERE id = ?", (tour_id,))


@router.post("/ai-draft", response_model=TourAiDraftResponse)
async def ai_draft_tour(
    payload: TourAiDraftRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Genera una bozza di percorso tematico (titolo, descrizione, tappe) per il curatore."""
    with get_db() as conn:
        rows = conn.execute(
            """
            SELECT id, title, artist, period, floor_label, room, summary
            FROM artworks
            WHERE museum_id = ? AND status = 'exhibited'
            ORDER BY floor ASC, room_order ASC, id ASC
            LIMIT 60
            """,
            (curator.museum_id,),
        ).fetchall()
    if not rows:
        raise HTTPException(status_code=400, detail="Nessuna opera esposta disponibile.")

    valid_ids = {int(r["id"]) for r in rows}
    catalog_lines = "\n".join(
        f"- id={r['id']} | {r['title']} ({r['artist']}, {r['period']}) | {r['floor_label']}, {clean_room_name(r['room'])} | {r['summary'][:90]}"
        for r in rows
    )
    system_prompt = (
        "Sei un curatore museale senior. Crea un percorso tematico ordinato per piano/sala usando SOLO gli ID nel catalogo.\n"
        'Rispondi SOLO con JSON valido: {"title":"...","description":"...","artwork_ids":[1,2,...]}\n'
        "Scegli tra 4 e 10 opere coerenti col tema richiesto.\n\n"
        f"CATALOGO:\n{catalog_lines}"
    )
    try:
        res = await generate_text(
            task_type="tour_ai_draft",
            system_prompt=system_prompt,
            user_prompt=payload.prompt,
            temperature=0.35,
            json_mode=True,
        )
    except Exception:
        logger.exception("Errore LLM su /api/tours/ai-draft")
        raise HTTPException(
            status_code=502,
            detail="Servizio generazione percorsi AI temporaneamente non disponibile.",
        )

    parsed = extract_json_object(res.text)

    chosen_ids: list[int] = []
    for raw_id in parsed.get("artwork_ids") or []:
        try:
            aid = int(raw_id)
        except (TypeError, ValueError):
            continue
        if aid in valid_ids and aid not in chosen_ids:
            chosen_ids.append(aid)

    if not chosen_ids:
        chosen_ids = [int(r["id"]) for r in rows[:6]]

    return TourAiDraftResponse(
        title=(str(parsed.get("title") or "").strip() or payload.prompt[:60]),
        description=(str(parsed.get("description") or "").strip() or "Percorso tematico generato con assistente AI."),
        artwork_ids=chosen_ids,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )


@router.post("/custom-plan", response_model=CustomTourPlanResponse)
async def build_custom_tour_plan(
    payload: CustomTourPlanRequest,
    _: None = Depends(enforce_ai_rate_limit),
    curator: AuthenticatedCurator | None = Depends(get_optional_curator),
):
    """Compone un percorso su misura da una richiesta vocale/testuale scegliendo solo opere esposte e mappate."""
    museum_id = payload.museum_id.strip().lower()
    official_ids: list[int] | None = None

    with get_db() as conn:
        if museum_id == "mann":
            guide = conn.execute(
                """
                SELECT id, stop_count
                FROM official_tours
                WHERE museum_id = ?
                ORDER BY id ASC
                LIMIT 1
                """,
                (museum_id,),
            ).fetchone()
            if guide is None:
                raise HTTPException(
                    status_code=503,
                    detail="La sequenza ufficiale dell'audioguida MANN non è inizializzata.",
                )
            official_ids = [
                int(row["artwork_id"])
                for row in conn.execute(
                    """
                    SELECT artwork_id
                    FROM official_tour_stops
                    WHERE tour_id = ?
                    ORDER BY sequence ASC
                    """,
                    (guide["id"],),
                ).fetchall()
            ]
            if len(official_ids) != guide["stop_count"] or len(set(official_ids)) != guide["stop_count"]:
                raise HTTPException(
                    status_code=503,
                    detail="La sequenza ufficiale MANN è incompleta o non valida.",
                )

        rows = conn.execute(
            """
            SELECT id, title, artist, period, floor, floor_label, room, room_order, summary
            FROM artworks
            WHERE museum_id = ?
              AND status = 'exhibited'
              AND NOT (ABS(map_x - ?) < 1e-6 AND ABS(map_y - ?) < 1e-6)
            ORDER BY floor ASC, room_order ASC, id ASC
            """,
            (museum_id, UNMAPPED_COORDS[0], UNMAPPED_COORDS[1]),
        ).fetchall()

    if official_ids is not None:
        rows_by_id = {int(row["id"]): row for row in rows}
        # Per il MANN l'ordine editoriale della playlist è autorevole.
        # Una tappa non esposta/non mappata non viene sostituita con opere casuali.
        rows = [rows_by_id[artwork_id] for artwork_id in official_ids if artwork_id in rows_by_id]

    if not rows:
        raise HTTPException(status_code=404, detail="Nessuna opera esposta disponibile per questo museo.")

    # Pre-filtro per rilevanza lessicale + capolavori, max 50 opere nel prompt
    tokens = {
        t for t in re.findall(r"[a-zàèéìòù0-9]{3,}", payload.request_text.lower())
        if t not in {"con", "per", "una", "uno", "del", "della", "delle", "degli", "che", "minuti", "ore", "ora", "vorrei", "vedere"}
    }
    scored = []
    for idx, r in enumerate(rows):
        hay = f"{r['title']} {r['artist']} {r['period']} {r['room']} {r['summary']}".lower()
        hits = sum(1 for t in tokens if t in hay)
        is_core = 1 if "(Open Data)" not in r["room"] else 0
        scored.append((hits * 10 + is_core * 8, -idx, r))
    scored.sort(reverse=True)
    candidates = [r for _, _, r in scored[:25]]
    by_id = {r["id"]: r for r in rows}
    candidate_ids = {int(r["id"]) for r in candidates}

    catalog_lines = "\n".join(
        f"- id={r['id']} | {r['title']} ({r['artist']}, {r['period']}) | {r['floor_label']}, {clean_room_name(r['room'])} | {r['summary'][:110]}"
        for r in candidates
    )

    guide_constraint = (
        " Per il MANN il catalogo consentito è un sottoinsieme dei 43 contenuti della videoguida ufficiale E.LIS.A. "
        "Non aggiungere opere, non sostituire tappe e non inventare collegamenti narrativi. "
        "La sequenza restituita dal modello verrà ricondotta all'ordine ufficiale della playlist."
        if official_ids is not None
        else ""
    )
    system_prompt = (
        "Sei un curatore museale che compone percorsi su misura. "
        "Scegli SOLO opere presenti nella lista seguente (usa i loro ID numerici esatti). "
        "Calcola circa 6-8 minuti per opera (es. 30 min -> 4-5 opere, 40 min -> 5-6 opere, 1 ora -> 7-9 opere). "
        "Se il visitatore cita bambini o famiglia imposta tone='kids'; se chiede approfondimenti imposta tone='expert'; altrimenti 'standard'. "
        + guide_constraint
        + " Restituisci SOLO un oggetto JSON valido con le chiavi: "
        '{"title": str, "tone": "standard"|"kids"|"expert", "estimated_minutes": int, "rationale": str, "artwork_ids": [int, ...]}. '
        "Nessun testo o markdown fuori dal JSON.\n\n"
        f"OPERE ESPOSTE DISPONIBILI:\n{catalog_lines}"
    )

    eff_provider = payload.provider if curator is not None else None
    eff_model = payload.model if curator is not None else None

    try:
        res = await generate_text(
            task_type="custom_tour_plan",
            system_prompt=system_prompt,
            user_prompt=payload.request_text,
            temperature=0.25,
            provider_override=eff_provider,
            model_override=eff_model,
            json_mode=True,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /api/tours/custom-plan")
        raise HTTPException(
            status_code=502,
            detail="Servizio composizione percorso AI temporaneamente non disponibile.",
        )

    parsed = extract_json_object(res.text)

    raw_ids = parsed.get("artwork_ids") if isinstance(parsed.get("artwork_ids"), list) else []
    valid_ids = [
        item for item in dict.fromkeys(raw_ids)
        if type(item) is int and item in candidate_ids and item in by_id
    ]
    if not valid_ids:
        if official_ids is not None:
            # Il MANN non deve degradare silenziosamente a un tour arbitrario:
            # se l'LLM non produce una selezione valida, chiediamo di riprovare.
            raise HTTPException(
                status_code=502,
                detail="Non è stato possibile comporre un percorso valido dalla guida ufficiale MANN. Riprova con una richiesta più specifica.",
            )
        valid_ids = [int(row["id"]) for row in candidates[:5]]

    if official_ids is not None:
        official_position = {artwork_id: index for index, artwork_id in enumerate(official_ids)}
        valid_ids.sort(key=lambda artwork_id: official_position[artwork_id])
    else:
        ordered_arts = optimize_artwork_order(
            museum_id,
            [dict(by_id[artwork_id]) for artwork_id in valid_ids],
            accessible=payload.accessible,
        )
        valid_ids = [int(artwork["id"]) for artwork in ordered_arts]
    tone = parsed.get("tone") if parsed.get("tone") in ("standard", "kids", "expert") else "standard"
    title = str(parsed.get("title") or "Percorso su misura").strip()[:100] or "Percorso su misura"
    rationale = str(parsed.get("rationale") or "Itinerario composto in base alle tue preferenze tra le opere esposte.").strip()[:320]
    est_min = parsed.get("estimated_minutes")
    if not isinstance(est_min, int) or est_min < 10 or est_min > 240:
        est_min = max(15, len(valid_ids) * 7)

    return CustomTourPlanResponse(
        museum_id=museum_id,
        title=title,
        tone=tone,
        estimated_minutes=est_min,
        rationale=rationale,
        artwork_ids=valid_ids,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )

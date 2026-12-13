import logging
import re

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from ..database import get_db
from ..deps import (
    AuthenticatedCurator,
    enforce_ai_rate_limit,
    get_optional_curator,
)
from ..llm import generate_text

logger = logging.getLogger("musai.assistant")
router = APIRouter(prefix="/api/assistant", tags=["assistant"])

_MUSEUM_META = {
    "mann": "MANN — Museo Archeologico Nazionale di Napoli (Livello 0 Farnese/Campania Romana, Livello 1 Mosaici, Livello 2 Meridiana/Affreschi/Papiri)",
    "uffizi": "Galleria degli Uffizi di Firenze (2° Piano Galleria: Giotto A4, Botticelli A11-A12, Leonardo A35, Michelangelo/Raffaello A38; 1° Piano Nobile: Tiziano D23, Caravaggio E4-E5)",
}


class AssistantChatIn(BaseModel):
    museum_id: str = Field(default="mann", min_length=2, max_length=40)
    message: str = Field(..., min_length=2, max_length=600)
    language: str = Field(default="it", pattern="^(it|en|es|fr)$")
    provider: str | None = None
    model: str | None = None


class SuggestedArtworkOut(BaseModel):
    id: int
    title: str
    room: str
    floor_label: str
    status: str


class AssistantChatOut(BaseModel):
    reply: str
    suggested_artworks: list[SuggestedArtworkOut]
    llm_provider: str
    llm_model: str
    latency_ms: int


def _select_relevant_artworks(all_rows: list, message: str, limit: int = 36) -> list:
    """Seleziona sempre i capolavori principali + le opere Open Data più pertinenti alla domanda."""
    q_tokens = {
        tok
        for tok in re.findall(r"[a-zA-ZÀ-ÿ0-9]{4,}", message.lower())
        if tok not in {"dove", "quale", "quali", "sono", "trov", "sala", "piano", "opera", "opere", "museo", "posso", "vedere"}
    }
    flagships = []
    scored_others = []
    for row in all_rows:
        is_open_data = "(Open Data)" in row["room"]
        if not is_open_data:
            flagships.append(row)
        else:
            hay = f"{row['title']} {row['artist']} {row['room']} {row['period']} {row['code']}".lower()
            hits = sum(1 for tok in q_tokens if tok in hay)
            scored_others.append((hits, row))

    scored_others.sort(key=lambda pair: (-pair[0], pair[1]["floor"], pair[1]["room_order"]))
    remaining = max(0, limit - len(flagships))
    return flagships + [row for _, row in scored_others[:remaining]]


@router.post("/chat", response_model=AssistantChatOut)
async def museum_assistant_chat(
    payload: AssistantChatIn,
    _rl: None = Depends(enforce_ai_rate_limit),
    curator: AuthenticatedCurator | None = Depends(get_optional_curator),
):
    """Assistente conversazionale globale in-app: ricerca su tutto il catalogo del museo
    (flagship + opere Open Data pertinenti) e propone collegamenti rapidi."""
    mid = payload.museum_id.strip().lower()
    with get_db() as conn:
        all_artworks = conn.execute(
            """
            SELECT id, code, title, artist, period, floor, room_order, floor_label, room, status, status_note
            FROM artworks
            WHERE museum_id = ?
            ORDER BY CASE WHEN room LIKE '%Open Data%' THEN 1 ELSE 0 END, floor ASC, room_order ASC
            """,
            (mid,),
        ).fetchall()
        tours = conn.execute(
            "SELECT title, category, estimated_minutes FROM curated_tours WHERE museum_id = ?",
            (mid,),
        ).fetchall()

    artworks = _select_relevant_artworks(all_artworks, payload.message, limit=36)
    catalog_lines = []
    for a in artworks:
        st = (
            "ESPOSTA"
            if a["status"] == "exhibited"
            else f"NON ESPOSTA ({a['status']}: {a['status_note']})"
        )
        catalog_lines.append(
            f"- [ID {a['id']}] {a['title']} ({a['artist']}) | {a['floor_label']}, {a['room'].replace(' (Open Data)', '')} | {st}"
        )

    tours_lines = [
        f"- {t['title']} ({t['category']}, ~{t['estimated_minutes']} min)"
        for t in tours
    ]

    museum_desc = _MUSEUM_META.get(mid, _MUSEUM_META["mann"])
    lang_map = {"it": "italiano", "en": "English", "es": "español", "fr": "français"}
    system_prompt = (
        f"Sei l'assistente ufficiale in-app di {museum_desc} ({len(all_artworks)} opere in catalogo). "
        f"Rispondi in {lang_map.get(payload.language, 'italiano')} in modo chiaro, pratico e sintetico (max 110 parole). "
        "Aiuta il visitatore a orientarsi tra le sale, trovare opere specifiche, verificare se un'opera è in prestito/restauro "
        "o scegliere un percorso in base al tempo disponibile. Usa SOLO i dati reali qui sotto senza inventare sale o orari.\n\n"
        "OPERE PERTINENTI E PRINCIPALI IN CATALOGO:\n"
        + "\n".join(catalog_lines)
        + "\n\nPERCORSI TEMATICI DISPONIBILI:\n"
        + ("\n".join(tours_lines) if tours_lines else "- Percorsi circolari a tempo (30 min, 1 ora, 2 ore, Tutto)")
    )

    eff_provider = payload.provider if curator is not None else None
    eff_model = payload.model if curator is not None else None

    try:
        res = await generate_text(
            task_type="assistant_chat",
            system_prompt=system_prompt,
            user_prompt=payload.message,
            temperature=0.3,
            provider_override=eff_provider,
            model_override=eff_model,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        logger.exception("Errore chiamata LLM su /api/assistant/chat")
        raise HTTPException(
            status_code=502,
            detail="Servizio assistente temporaneamente non disponibile.",
        )

    # Estrae fino a 3 opere pertinenti menzionate nella domanda o nella risposta per offrire tap diretti
    haystack = f"{payload.message} {res.text}".lower()
    matched: list[SuggestedArtworkOut] = []
    for a in artworks:
        title_low = a["title"].lower()
        artist_low = a["artist"].lower()
        tokens = [
            tok
            for tok in (title_low.split() + artist_low.split())
            if len(tok) >= 5 and tok not in ("della", "delle", "degli", "scultore", "copia", "romano", "bottega")
        ]
        if title_low in haystack or any(tok in haystack for tok in tokens):
            matched.append(
                SuggestedArtworkOut(
                    id=a["id"],
                    title=a["title"],
                    room=a["room"].replace(" (Open Data)", ""),
                    floor_label=a["floor_label"],
                    status=a["status"],
                )
            )
        if len(matched) >= 3:
            break

    return AssistantChatOut(
        reply=res.text,
        suggested_artworks=matched,
        llm_provider=res.provider,
        llm_model=res.model,
        latency_ms=res.latency_ms,
    )

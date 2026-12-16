"""API dell'assistente conversazionale globale. Seleziona il contesto museale e le opere pertinenti prima di formulare una risposta con il modello linguistico.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import logging
import re

from fastapi import APIRouter, Depends, HTTPException

from ..database import get_db
from ..deps import (
    AuthenticatedCurator,
    enforce_ai_rate_limit,
    get_optional_curator,
)
from ..llm import generate_text
from ..schemas import AssistantChatIn, AssistantChatOut, SuggestedArtworkOut

logger = logging.getLogger("musai.assistant")
from ..utils import LANG_LABEL, clean_room_name

router = APIRouter(prefix="/api/assistant", tags=["assistant"])

_MUSEUM_META = {
    "mann": "MANN — Museo Archeologico Nazionale di Napoli (Livello 0 Farnese/Campania Romana, Livello 1 Mosaici, Livello 2 Meridiana/Affreschi/Papiri)",
    "uffizi": "Galleria degli Uffizi di Firenze (2° Piano Galleria: Giotto A4, Botticelli A11-A12, Leonardo A35, Michelangelo/Raffaello A38; 1° Piano Nobile: Tiziano D23, Caravaggio E4-E5)",
}



def _select_relevant_official_transcripts(rows, message: str, limit: int = 4) -> list:
    """Seleziona le trascrizioni E.LIS.A. pertinenti alle opere candidate."""
    tokens = {
        token
        for token in re.findall(r"[a-zàèéìòù0-9]{3,}", message.lower())
        if token not in {
            "dove", "quale", "quali", "sono", "trova", "trovare", "sala",
            "piano", "opera", "opere", "museo", "posso", "vedere", "vorrei",
            "parlami", "dimmi", "raccontami", "della", "delle", "degli",
            "che", "con", "per", "una", "uno",
        }
    }
    scored = []
    for row in rows:
        source_text = (
            f"{row['artwork_title']} {row['video_title']} {row['transcript']}"
        ).lower()
        hits = sum(1 for token in tokens if token in source_text)
        scored.append((hits, int(row["sequence"]), row))

    relevant = [item for item in scored if item[0] > 0]
    if relevant:
        relevant.sort(key=lambda item: (-item[0], item[1]))
        selected = relevant[:limit]
    else:
        scored.sort(key=lambda item: item[1])
        selected = scored[:min(3, limit)]
    return [item[2] for item in selected]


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
            SELECT id, code, title, artist, period, floor, room_order, floor_label, room, status, status_note, summary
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
        official_transcripts = []
        artwork_ids = list(dict.fromkeys(int(a["id"]) for a in artworks))
        if mid == "mann" and artwork_ids:
            placeholders = ",".join("?" for _ in artwork_ids)
            transcript_rows = conn.execute(
                f"""
                SELECT s.sequence, s.video_title, s.transcript,
                       a.title AS artwork_title
                FROM official_tour_stops AS s
                JOIN official_tours AS t ON t.id = s.tour_id
                JOIN artworks AS a ON a.id = s.artwork_id
                WHERE t.museum_id = ? AND s.artwork_id IN ({placeholders})
                ORDER BY s.sequence ASC
                """,
                (mid, *artwork_ids),
            ).fetchall()
            official_transcripts = _select_relevant_official_transcripts(
                transcript_rows,
                payload.message,
            )
    catalog_lines = []
    for a in artworks:
        st = (
            "ESPOSTA"
            if a["status"] == "exhibited"
            else f"NON ESPOSTA ({a['status']}: {a['status_note']})"
        )
        catalog_lines.append(
            f"- [ID {a['id']}] {a['title']} ({a['artist']}) | {a['floor_label']}, {clean_room_name(a['room'])} | {st} | Scheda: {a['summary'][:220]}"
        )

    tours_lines = [
        f"- {t['title']} ({t['category']}, ~{t['estimated_minutes']} min)"
        for t in tours
    ]

    museum_desc = _MUSEUM_META.get(mid, _MUSEUM_META["mann"])
    official_source_block = ""
    if official_transcripts:
        transcript_sections = [
            f"- Tappa {row['sequence']} · {row['artwork_title']} — {row['video_title']}\n{row['transcript']}"
            for row in official_transcripts
        ]
        official_source_block = (
            "\n\nFONTE PRIMARIA — TRASCRIZIONI VIDEO UFFICIALI E.LIS.A.:\n"
            + "\n\n".join(transcript_sections)
            + "\n\nPer le opere MANN usa queste trascrizioni come fonte storico-artistica primaria; "
              "riformulale nella lingua richiesta senza inventare dettagli. Per stato e collocazione "
              "fa fede la scheda catalografica riportata sopra."
        )
    system_prompt = (
        f"Sei l'assistente ufficiale in-app di {museum_desc} ({len(all_artworks)} opere in catalogo). "
        f"Rispondi in {LANG_LABEL.get(payload.language, 'italiano')} in modo chiaro, pratico e sintetico (max 110 parole). "
        "Aiuta il visitatore a orientarsi tra le sale, trovare opere specifiche, verificare se un'opera è in prestito/restauro "
        "o scegliere un percorso in base al tempo disponibile. Usa SOLO i dati reali qui sotto senza inventare sale o orari.\n\n"
        "OPERE PERTINENTI E PRINCIPALI IN CATALOGO:\n"
        + "\n".join(catalog_lines)
        + official_source_block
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
                    room=clean_room_name(a["room"]),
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

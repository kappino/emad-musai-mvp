"""API di analisi per il curatore. Aggrega domande dei visitatori, lacune informative, statistiche e report direzionali del singolo museo.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import logging
from collections import defaultdict

from fastapi import APIRouter, Depends, HTTPException, Query

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..llm import generate_text
from ..schemas import (
    ArtworkDoubtSummaryOut,
    CuratorReportOut,
    DoubtsAiSynthesisOut,
    ReportArtworkStat,
    ReportGapItem,
    VisitorQuestionOut,
)
from ..security import utc_now_iso
from ..utils import clean_room_name

logger = logging.getLogger("musai.curator.insights")
router = APIRouter()

@router.get("/api/curator/doubts", response_model=list[ArtworkDoubtSummaryOut])
def list_curator_doubts(
    museum_id: str | None = Query(None),
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Dashboard Dubbi: opere del solo museo del curatore ordinate per numero di domande."""
    if museum_id and museum_id.strip():
        curator.assert_museum(museum_id)
    effective_museum = curator.museum_id.strip().lower()
    sql = """
        SELECT a.id, a.title, a.room, a.status,
               COUNT(q.id) AS questions_count,
               COALESCE(SUM(q.is_gap), 0) AS gaps_count
        FROM artworks a
        LEFT JOIN visitor_questions q ON q.artwork_id = a.id
        WHERE a.museum_id = ?
        GROUP BY a.id ORDER BY gaps_count DESC, questions_count DESC, a.id ASC
    """
    params: list[object] = [effective_museum]

    with get_db() as conn:
        art_rows = conn.execute(sql, tuple(params)).fetchall()

        art_ids_with_q = [art["id"] for art in art_rows if art["questions_count"] > 0]
        questions_by_art: dict[int, list[VisitorQuestionOut]] = defaultdict(list)

        if art_ids_with_q:
            placeholders = ",".join("?" for _ in art_ids_with_q)
            q_rows = conn.execute(
                f"""
                WITH ranked AS (
                    SELECT *,
                           ROW_NUMBER() OVER (PARTITION BY artwork_id ORDER BY is_gap DESC, id DESC) AS rn
                    FROM visitor_questions
                    WHERE artwork_id IN ({placeholders})
                )
                SELECT id, artwork_id, question, answer, language, tone,
                       llm_provider, llm_model, latency_ms, is_gap, created_at
                FROM ranked
                WHERE rn <= 10
                ORDER BY artwork_id ASC, is_gap DESC, id DESC
                """,
                tuple(art_ids_with_q),
            ).fetchall()
            for q in q_rows:
                qd = dict(q)
                qd["is_gap"] = bool(qd.get("is_gap", 0))
                questions_by_art[q["artwork_id"]].append(VisitorQuestionOut(**qd))

        return [
            ArtworkDoubtSummaryOut(
                artwork_id=art["id"],
                artwork_title=art["title"],
                room=art["room"],
                status=art["status"],
                questions_count=art["questions_count"],
                gaps_count=art["gaps_count"],
                recent_questions=questions_by_art[art["id"]],
            )
            for art in art_rows
        ]


@router.get("/api/curator/report", response_model=CuratorReportOut)
def get_curator_report(
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Report direzionale aggregato per il museo del curatore (lingue, top opere, lacune schede)."""
    museum_id = curator.museum_id.strip().lower()
    with get_db() as conn:
        stats = conn.execute(
            """
            SELECT COUNT(*) AS total,
                   SUM(CASE WHEN status = 'exhibited' THEN 1 ELSE 0 END) AS exhibited,
                   SUM(CASE WHEN status != 'exhibited' THEN 1 ELSE 0 END) AS unavailable,
                   SUM(CASE WHEN LENGTH(description) >= 160 AND description NOT LIKE '%Fonte Open Data%' THEN 1 ELSE 0 END) AS enriched
            FROM artworks WHERE museum_id = ?
            """,
            (museum_id,),
        ).fetchone()

        q_stats = conn.execute(
            """
            SELECT COUNT(q.id) AS total_q,
                   COALESCE(SUM(q.is_gap), 0) AS total_gaps
            FROM visitor_questions q
            JOIN artworks a ON a.id = q.artwork_id
            WHERE a.museum_id = ?
            """,
            (museum_id,),
        ).fetchone()

        lang_rows = conn.execute(
            """
            SELECT q.language, COUNT(*) AS cnt
            FROM visitor_questions q
            JOIN artworks a ON a.id = q.artwork_id
            WHERE a.museum_id = ?
            GROUP BY q.language ORDER BY cnt DESC
            """,
            (museum_id,),
        ).fetchall()

        tone_rows = conn.execute(
            """
            SELECT q.tone, COUNT(*) AS cnt
            FROM visitor_questions q
            JOIN artworks a ON a.id = q.artwork_id
            WHERE a.museum_id = ?
            GROUP BY q.tone ORDER BY cnt DESC
            """,
            (museum_id,),
        ).fetchall()

        top_art_rows = conn.execute(
            """
            SELECT a.id, a.title, a.room,
                   COUNT(q.id) AS questions_count,
                   COALESCE(SUM(q.is_gap), 0) AS gaps_count
            FROM artworks a
            JOIN visitor_questions q ON q.artwork_id = a.id
            WHERE a.museum_id = ?
            GROUP BY a.id
            ORDER BY questions_count DESC, gaps_count DESC
            LIMIT 5
            """,
            (museum_id,),
        ).fetchall()

        top_gap_rows = conn.execute(
            """
            SELECT q.artwork_id, a.title AS artwork_title, a.room,
                   q.question, q.language, q.created_at
            FROM visitor_questions q
            JOIN artworks a ON a.id = q.artwork_id
            WHERE a.museum_id = ? AND q.is_gap = 1
            ORDER BY q.id DESC
            LIMIT 5
            """,
            (museum_id,),
        ).fetchall()

        unasked = conn.execute(
            """
            SELECT COUNT(*) FROM artworks a
            WHERE a.museum_id = ? AND a.status = 'exhibited'
              AND NOT EXISTS (SELECT 1 FROM visitor_questions q WHERE q.artwork_id = a.id)
            """,
            (museum_id,),
        ).fetchone()[0]

    total_q = q_stats["total_q"] or 0
    total_gaps = q_stats["total_gaps"] or 0
    gap_rate = round((total_gaps / total_q) * 100.0, 1) if total_q > 0 else 0.0

    return CuratorReportOut(
        museum_id=museum_id,
        generated_at=utc_now_iso(),
        total_artworks=stats["total"] or 0,
        exhibited_artworks=stats["exhibited"] or 0,
        unavailable_artworks=stats["unavailable"] or 0,
        enriched_artworks=stats["enriched"] or 0,
        total_questions=total_q,
        total_gaps=total_gaps,
        gap_rate_pct=gap_rate,
        unasked_exhibited_artworks=unasked,
        languages_breakdown={r["language"]: r["cnt"] for r in lang_rows},
        tones_breakdown={r["tone"]: r["cnt"] for r in tone_rows},
        top_artworks=[
            ReportArtworkStat(
                artwork_id=r["id"],
                title=r["title"],
                room=clean_room_name(r["room"]),
                questions_count=r["questions_count"],
                gaps_count=r["gaps_count"],
            )
            for r in top_art_rows
        ],
        top_gaps=[
            ReportGapItem(
                artwork_id=r["artwork_id"],
                artwork_title=r["artwork_title"],
                room=clean_room_name(r["room"]),
                question=r["question"],
                language=r["language"],
                created_at=r["created_at"],
            )
            for r in top_gap_rows
        ],
    )


@router.post(
    "/api/curator/artworks/{artwork_id}/doubts-summary",
    response_model=DoubtsAiSynthesisOut,
)
async def synthesize_artwork_doubts(
    artwork_id: int,
    provider: str | None = Query(None),
    model: str | None = Query(None),
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Sintesi AI dei dubbi emersi dai visitatori su un'opera + suggerimento per aggiornare la scheda."""
    with get_db() as conn:
        art = conn.execute(
            "SELECT museum_id, title, description FROM artworks WHERE id = ?",
            (artwork_id,),
        ).fetchone()
        if art is None:
            raise HTTPException(status_code=404, detail="Opera non trovata.")
        curator.assert_museum(art["museum_id"])
        q_rows = conn.execute(
            "SELECT question, language FROM visitor_questions WHERE artwork_id = ? ORDER BY id DESC LIMIT 30",
            (artwork_id,),
        ).fetchall()

    if not q_rows:
        raise HTTPException(
            status_code=400, detail="Nessuna domanda registrata per questa opera."
        )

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
        logger.exception(
            "Errore chiamata LLM su /doubts-summary (artwork_id=%s)", artwork_id
        )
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

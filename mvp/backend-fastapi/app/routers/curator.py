import logging
import re
import sqlite3
from collections import defaultdict
from urllib.parse import quote

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query, status

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..llm import generate_text, parse_json_draft
from ..schemas import (
    ArtworkAvailabilityRequest,
    ArtworkDoubtSummaryOut,
    ArtworkOut,
    ArtworkUpsertRequest,
    CuratorDraftRequest,
    CuratorDraftResponse,
    CuratorReportOut,
    DoubtsAiSynthesisOut,
    MapEdgeCreateRequest,
    MapEdgeOut,
    MapGraphOut,
    MapNodeCreateRequest,
    MapNodeOut,
    OpenDataCandidateOut,
    OpenDataImportRequest,
    OpenDataImportResponse,
    OpenDataPreviewRequest,
    OpenDataPreviewResponse,
    ReportArtworkStat,
    ReportGapItem,
    UNMAPPED_COORDS,
    VisitorQuestionOut,
)
from ..security import utc_now_iso

logger = logging.getLogger("musai.curator")
from ..utils import clean_room_name, ensure_https

router = APIRouter(tags=["curator"])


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
            # 1. Tentativo diretto
            direct_url = f"https://it.wikipedia.org/api/rest_v1/page/summary/{quote(clean.replace(' ', '_'))}"
            resp = await client.get(direct_url)
            if resp.status_code == 200:
                data = resp.json()
                if data.get("type") != "disambiguation" and (data.get("extract") or "").strip():
                    return data["extract"].strip()[:1200]

            # 2. Fallback: ricerca per titolo (+ autore se presente)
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


_DEFAULT_MUSEUM_QID = {"mann": "Q637248", "uffizi": "Q51252"}


@router.post("/api/curator/opendata/preview", response_model=OpenDataPreviewResponse)
async def preview_opendata_artworks(
    payload: OpenDataPreviewRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Interroga in tempo reale Wikidata SPARQL per scoprire opere Open Data del museo."""
    qid = (payload.qid or _DEFAULT_MUSEUM_QID.get(curator.museum_id, "")).strip().upper()
    if not re.fullmatch(r"Q\d+", qid):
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
        item_qid = uri.rsplit("/", 1)[-1].upper()
        if not re.fullmatch(r"Q\d+", item_qid) or item_qid in seen_qids:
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
            qid = item.qid.strip().upper()
            if not re.fullmatch(r"Q\d+", qid):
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


# --- Spatial CMS: Nodi e Archi della planimetria curatore ---


def _slugify_node_key(label: str, floor: int) -> str:
    base = re.sub(r"[^a-z0-9]+", "_", label.strip().lower()).strip("_")
    return base or f"nodo_f{floor}"


@router.get("/api/curator/map/graph", response_model=MapGraphOut)
def get_curator_map_graph(
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
        nodes = [
            MapNodeOut(**dict(r))
            for r in conn.execute(
                "SELECT id, museum_id, floor, node_key, label, node_type, x, y, radius "
                "FROM map_nodes WHERE museum_id = ? ORDER BY floor ASC, id ASC",
                (curator.museum_id,),
            ).fetchall()
        ]
        edges = [
            MapEdgeOut(
                id=r["id"],
                museum_id=r["museum_id"],
                from_node_id=r["from_node_id"],
                to_node_id=r["to_node_id"],
                weight=r["weight"],
                requires_stairs=bool(r["requires_stairs"]),
            )
            for r in conn.execute(
                "SELECT id, museum_id, from_node_id, to_node_id, weight, requires_stairs "
                "FROM map_edges WHERE museum_id = ? ORDER BY id ASC",
                (curator.museum_id,),
            ).fetchall()
        ]
    return MapGraphOut(museum_id=curator.museum_id, nodes=nodes, edges=edges)


@router.post(
    "/api/curator/map/nodes",
    response_model=MapNodeOut,
    status_code=status.HTTP_201_CREATED,
)
def create_map_node(
    payload: MapNodeCreateRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    node_key = (
        re.sub(r"[^a-z0-9_-]+", "_", payload.node_key.strip().lower()).strip("_")
        if payload.node_key.strip()
        else _slugify_node_key(payload.label, payload.floor)
    )
    now = utc_now_iso()
    with get_db() as conn:
        try:
            cur = conn.execute(
                """
                INSERT INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    curator.museum_id,
                    payload.floor,
                    node_key,
                    payload.label,
                    payload.node_type,
                    payload.x,
                    payload.y,
                    payload.radius,
                    now,
                ),
            )
        except sqlite3.IntegrityError:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Esiste già un nodo con chiave '{node_key}' per questo museo.",
            )
        row = conn.execute(
            "SELECT id, museum_id, floor, node_key, label, node_type, x, y, radius "
            "FROM map_nodes WHERE id = ?",
            (cur.lastrowid,),
        ).fetchone()
    return MapNodeOut(**dict(row))


@router.delete("/api/curator/map/nodes/{node_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_map_node(
    node_id: int,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
        existing = conn.execute(
            "SELECT id, museum_id FROM map_nodes WHERE id = ?", (node_id,)
        ).fetchone()
        if existing is None:
            raise HTTPException(status_code=404, detail="Nodo non trovato.")
        curator.assert_museum(existing["museum_id"])
        conn.execute("DELETE FROM map_nodes WHERE id = ?", (node_id,))


@router.post(
    "/api/curator/map/edges",
    response_model=MapEdgeOut,
    status_code=status.HTTP_201_CREATED,
)
def create_map_edge(
    payload: MapEdgeCreateRequest,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    if payload.from_node_id == payload.to_node_id:
        raise HTTPException(
            status_code=400, detail="Un arco non può collegare un nodo a sé stesso."
        )
    with get_db() as conn:
        a = conn.execute(
            "SELECT id, museum_id, node_type FROM map_nodes WHERE id = ?",
            (payload.from_node_id,),
        ).fetchone()
        b = conn.execute(
            "SELECT id, museum_id, node_type FROM map_nodes WHERE id = ?",
            (payload.to_node_id,),
        ).fetchone()
        if a is None or b is None:
            raise HTTPException(status_code=404, detail="Nodo sorgente o destinazione non trovato.")
        curator.assert_museum(a["museum_id"])
        curator.assert_museum(b["museum_id"])

        req_stairs = payload.requires_stairs or (
            a["node_type"] == "stairs" or b["node_type"] == "stairs"
        )
        n1, n2 = sorted((payload.from_node_id, payload.to_node_id))
        try:
            cur = conn.execute(
                """
                INSERT INTO map_edges (museum_id, from_node_id, to_node_id, weight, requires_stairs)
                VALUES (?, ?, ?, ?, ?)
                """,
                (curator.museum_id, n1, n2, payload.weight, 1 if req_stairs else 0),
            )
        except sqlite3.IntegrityError:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Collegamento già presente tra questi due nodi.",
            )
        row = conn.execute(
            "SELECT id, museum_id, from_node_id, to_node_id, weight, requires_stairs "
            "FROM map_edges WHERE id = ?",
            (cur.lastrowid,),
        ).fetchone()
    return MapEdgeOut(
        id=row["id"],
        museum_id=row["museum_id"],
        from_node_id=row["from_node_id"],
        to_node_id=row["to_node_id"],
        weight=row["weight"],
        requires_stairs=bool(row["requires_stairs"]),
    )


@router.delete("/api/curator/map/edges/{edge_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_map_edge(
    edge_id: int,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    with get_db() as conn:
        existing = conn.execute(
            "SELECT id, museum_id FROM map_edges WHERE id = ?", (edge_id,)
        ).fetchone()
        if existing is None:
            raise HTTPException(status_code=404, detail="Arco non trovato.")
        curator.assert_museum(existing["museum_id"])
        conn.execute("DELETE FROM map_edges WHERE id = ?", (edge_id,))


@router.post("/api/curator/map/seed-from-catalog", response_model=MapGraphOut)
def seed_map_from_catalog(
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    """Genera in 1 click nodi sala, ascensori e collegamenti base dalle opere già mappate."""
    mid = curator.museum_id
    now = utc_now_iso()
    with get_db() as conn:
        rows = conn.execute(
            """
            SELECT floor, room, MIN(room_order) AS ord, AVG(map_x) AS mx, AVG(map_y) AS my
            FROM artworks
            WHERE museum_id = ?
              AND room NOT LIKE '%(Open Data)%'
              AND NOT (ABS(map_x - 0.5) < 0.001 AND ABS(map_y - 0.5) < 0.001)
            GROUP BY floor, room
            ORDER BY floor ASC, ord ASC
            """,
            (mid,),
        ).fetchall()

        entry_floor = 2 if mid == "uffizi" else 0
        entry_x, entry_y = (0.15, 0.94) if mid == "mann" else (0.50, 0.88)
        conn.execute(
            """
            INSERT OR IGNORE INTO map_nodes
                (museum_id, floor, node_key, label, node_type, x, y, radius, created_at)
            VALUES (?, ?, 'ingresso', 'Ingresso', 'entrance', ?, ?, 0.045, ?)
            """,
            (mid, entry_floor, entry_x, entry_y, now),
        )

        by_floor: dict[int, list[str]] = defaultdict(list)
        for r in rows:
            fl = int(r["floor"])
            lbl = clean_room_name(r["room"])
            key = f"f{fl}_{_slugify_node_key(lbl, fl)}"[:64]
            conn.execute(
                """
                INSERT OR IGNORE INTO map_nodes
                    (museum_id, floor, node_key, label, node_type, x, y, radius, created_at)
                VALUES (?, ?, ?, ?, 'room', ?, ?, 0.05, ?)
                """,
                (mid, fl, key, lbl, float(r["mx"]), float(r["my"]), now),
            )
            by_floor[fl].append(key)

        # Crea i 2 blocchi verticali reali MANN (Centrale 0<->1<->2 + Est -1<->0<->1<->2)
        mann_central = {
            0: ((0.44, 0.36), (0.50, 0.39)),
            1: ((0.405, 0.24), (0.48, 0.78)),
            2: ((0.435, 0.08), (0.50, 0.08)),
        }
        mann_east = {
            -1: ((0.65, 0.22), (0.72, 0.13)),
            0: ((0.84, 0.42), (0.81, 0.42)),
            1: ((0.89, 0.52), (0.85, 0.52)),
            2: ((0.815, 0.16), (0.79, 0.16)),
        }
        floors = sorted(by_floor.keys())
        if len(floors) > 1:
            for fl in floors:
                if mid == "mann":
                    if fl in mann_central:
                        (ex, ey), (sx, sy) = mann_central[fl]
                        conn.execute(
                            "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'elevator', ?, ?, 0.04, ?)",
                            (mid, fl, f"ascensore_c_f{fl}", f"Ascensore Centrale Liv. {fl}", ex, ey, now),
                        )
                        conn.execute(
                            "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'stairs', ?, ?, 0.04, ?)",
                            (mid, fl, f"scale_c_f{fl}", f"Scalone Centrale Liv. {fl}", sx, sy, now),
                        )
                    if fl in mann_east:
                        (ex, ey), (sx, sy) = mann_east[fl]
                        conn.execute(
                            "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'elevator', ?, ?, 0.04, ?)",
                            (mid, fl, f"ascensore_e_f{fl}", f"Ascensore Est Liv. {fl}", ex, ey, now),
                        )
                        conn.execute(
                            "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'stairs', ?, ?, 0.04, ?)",
                            (mid, fl, f"scale_e_f{fl}", f"Scale Est Liv. {fl}", sx, sy, now),
                        )
                else:
                    conn.execute(
                        "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'elevator', 0.46, 0.50, 0.04, ?)",
                        (mid, fl, f"ascensore_c_f{fl}", f"Ascensore Liv. {fl}", now),
                    )
                    conn.execute(
                        "INSERT OR IGNORE INTO map_nodes (museum_id, floor, node_key, label, node_type, x, y, radius, created_at) VALUES (?, ?, ?, ?, 'stairs', 0.52, 0.50, 0.04, ?)",
                        (mid, fl, f"scale_c_f{fl}", f"Scalone Liv. {fl}", now),
                    )

        key_to_id = {
            r["node_key"]: r["id"]
            for r in conn.execute(
                "SELECT id, node_key FROM map_nodes WHERE museum_id = ?", (mid,)
            ).fetchall()
        }

        def link(k1: str, k2: str, w: float = 12.0, stairs: int = 0) -> None:
            id1, id2 = key_to_id.get(k1), key_to_id.get(k2)
            if not id1 or not id2 or id1 == id2:
                return
            a, b = sorted((id1, id2))
            conn.execute(
                """
                INSERT OR IGNORE INTO map_edges (museum_id, from_node_id, to_node_id, weight, requires_stairs)
                VALUES (?, ?, ?, ?, ?)
                """,
                (mid, a, b, w, stairs),
            )

        for fl, keys in by_floor.items():
            if fl == entry_floor and keys:
                link("ingresso", keys[0], 10.0)
            for a, b in zip(keys, keys[1:]):
                # Evita diagonali attraverso cortili su MANN Liv. 0 (16->30) e Liv. 2 (117->130)
                if mid == "mann" and fl == 0 and ("sala_16" in a and "sala_30" in b):
                    link(a, keys[0], 12.0)  # passa dall'Atrio
                    link(keys[0], b, 12.0)
                    continue
                if mid == "mann" and fl == 2 and ("sala_117" in a and "sala_130" in b):
                    s139 = next((k for k in keys if "sala_139" in k), None)
                    if s139:
                        link(a, s139, 10.0)
                    continue
                link(a, b, 12.0)
            if len(floors) > 1 and keys:
                if mid == "mann" and fl == -1:
                    # Livello -1: collega ascensore/scale Est solo a Sala 17 (inizio sezione)
                    s17 = next((k for k in keys if "sala_17" in k), keys[0])
                    link(f"ascensore_e_f{fl}", s17, 10.0, stairs=0)
                    link(f"scale_e_f{fl}", s17, 10.0, stairs=1)
                elif mid == "mann" and fl == 0:
                    # Livello 0: Centrale collegato all'Atrio/Scalone, Est collegato a Sala 16
                    link(f"ascensore_c_f{fl}", keys[0], 12.0, stairs=0)
                    link(f"scale_c_f{fl}", keys[0], 12.0, stairs=1)
                    s16 = next((k for k in keys if "sala_16" in k), keys[-1])
                    link(f"ascensore_e_f{fl}", s16, 10.0, stairs=0)
                    link(f"scale_e_f{fl}", s16, 10.0, stairs=1)
                    link("ingresso", keys[0], 10.0, stairs=0)
                elif mid == "mann" and fl == 1:
                    # Livello 1: Mosaici (57-65) collegati solo al blocco Centrale (nessuna diagonale verso Est)
                    link(f"ascensore_c_f{fl}", keys[0], 12.0, stairs=0)
                    link(f"scale_c_f{fl}", keys[0], 12.0, stairs=1)
                elif mid == "mann" and fl == 2:
                    # Livello 2: Centrale collegato ad Affreschi/Papiri, Est collegato a Sala 96/85
                    link(f"ascensore_c_f{fl}", keys[0], 15.0, stairs=0)
                    link(f"scale_c_f{fl}", keys[0], 15.0, stairs=1)
                    s96 = next((k for k in keys if "sala_96" in k or "sala_85" in k), keys[-1])
                    link(f"ascensore_e_f{fl}", s96, 12.0, stairs=0)
                    link(f"scale_e_f{fl}", s96, 12.0, stairs=1)
                else:
                    link(f"ascensore_c_f{fl}", keys[0], 15.0, stairs=0)
                    link(f"scale_c_f{fl}", keys[0], 15.0, stairs=1)

        # Collega verticalmente Centrale (0<->1<->2) ed Est (-1<->0<->1<->2)
        for prefix in ("c", "e"):
            vert_floors = [f for f in floors if f"ascensore_{prefix}_f{f}" in key_to_id]
            for f1, f2 in zip(vert_floors, vert_floors[1:]):
                link(f"ascensore_{prefix}_f{f1}", f"ascensore_{prefix}_f{f2}", 25.0, stairs=0)
                link(f"scale_{prefix}_f{f1}", f"scale_{prefix}_f{f2}", 35.0, stairs=1)

    return get_curator_map_graph(curator=curator)

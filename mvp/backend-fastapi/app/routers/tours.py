import json

from fastapi import APIRouter, Depends, HTTPException, Query, status

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..schemas import TourCreateIn, TourOut
from ..security import utc_now_iso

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
    with get_db() as conn:
        rows = conn.execute(
            "SELECT * FROM curated_tours WHERE museum_id = ? ORDER BY id ASC",
            (museum_id.strip().lower(),),
        ).fetchall()
    return [_row_to_tour(r) for r in rows]


@router.post("", response_model=TourOut, status_code=status.HTTP_201_CREATED)
def create_tour(
    payload: TourCreateIn,
    curator: AuthenticatedCurator = Depends(get_current_curator),
):
    target_museum = payload.museum_id.strip().lower()
    if target_museum != curator.museum_id.strip().lower():
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accesso negato: questo account curatore appartiene a un altro museo.",
        )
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
        if existing["museum_id"].strip().lower() != curator.museum_id.strip().lower():
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Accesso negato: questo percorso appartiene a un altro museo.",
            )
        conn.execute("DELETE FROM curated_tours WHERE id = ?", (tour_id,))

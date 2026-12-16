"""API del CMS spaziale. Gestisce nodi, archi, planimetrie e generazione della rete di collegamenti a partire dal catalogo.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import re
import sqlite3
from collections import defaultdict

from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_db
from ..deps import AuthenticatedCurator, get_current_curator
from ..schemas import (
    MapEdgeCreateRequest,
    MapEdgeOut,
    MapGraphOut,
    MapNodeCreateRequest,
    MapNodeOut,
)
from ..security import utc_now_iso
from ..utils import clean_room_name

router = APIRouter()

# --- CMS spaziale: nodi e archi della planimetria del curatore ---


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

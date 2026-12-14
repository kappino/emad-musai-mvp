"""Diagnostica dell'algoritmo di routing su grafo (ordine audioguida vs ottimizzato, connettivita, accessibilita)."""

import json
import os
import random
import sys
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1] / "mvp" / "backend-fastapi"
sys.path.insert(0, str(BACKEND_DIR))

if "DB_PATH" not in os.environ:
    sandbox = Path("/tmp/musai_curator_sandbox.db")
    if sandbox.exists():
        os.environ["DB_PATH"] = str(sandbox)

from app.database import get_db, init_db
from app.routing import _resolve_graph, optimize_artwork_order, room_to_node, shortest_path


def _evaluate_sequence(museum_id: str, seq: list[dict], accessible: bool = False) -> tuple[float, int, bool]:
    if not seq:
        return 0.0, 0, True
    _, prev, _ = _resolve_graph(museum_id)
    total_cost = 0.0
    inf_edges = 0
    stairs_used = False
    for art in seq:
        curr = room_to_node(museum_id, str(art["room"]), int(art["floor"]))
        cost, path = shortest_path(museum_id, prev, curr, accessible=accessible)
        if cost == float("inf"):
            inf_edges += 1
        else:
            total_cost += cost
        if any(n.startswith("scale_") or n.startswith("scalone_") for n in path):
            stairs_used = True
        prev = curr
    return total_cost, inf_edges, not stairs_used


def main() -> None:
    init_db()
    with get_db() as conn:
        arts_by_id = {
            r["id"]: dict(r)
            for r in conn.execute("SELECT * FROM artworks WHERE museum_id = 'mann'").fetchall()
        }
        tours = conn.execute(
            "SELECT title, artwork_ids_json FROM curated_tours WHERE museum_id = 'mann' ORDER BY id ASC"
        ).fetchall()

    print(f"{'Tour / Selezione':<52} | {'Tappe':>5} | {'Audio (s)':>9} | {'Ottim (s)':>9} | {'Inf':>3} | {'Acc OK':>6}")
    print("-" * 98)

    for t in tours:
        ids = json.loads(t["artwork_ids_json"] or "[]")
        seq = [arts_by_id[i] for i in ids if i in arts_by_id]
        c_audio, inf_a, _ = _evaluate_sequence("mann", seq, accessible=False)
        opt_seq = optimize_artwork_order("mann", seq, accessible=False)
        c_opt, inf_o, _ = _evaluate_sequence("mann", opt_seq, accessible=False)
        opt_acc = optimize_artwork_order("mann", seq, accessible=True)
        _, inf_acc, no_stairs = _evaluate_sequence("mann", opt_acc, accessible=True)
        acc_ok = "OK" if (inf_acc == 0 and no_stairs) else "FAIL"
        print(f"{t['title'][:52]:<52} | {len(seq):>5} | {c_audio:>9.1f} | {c_opt:>9.1f} | {inf_a + inf_o:>3} | {acc_ok:>6}")

    # 3 selezioni casuali da 6-10 opere mappate
    mapped = [a for a in arts_by_id.values() if "(Open Data)" not in a["room"] and a["status"] == "exhibited"]
    rng = random.Random(42)
    for idx, k in enumerate((6, 8, 10), start=1):
        sample = rng.sample(mapped, min(k, len(mapped)))
        c_raw, inf_r, _ = _evaluate_sequence("mann", sample, accessible=False)
        opt_seq = optimize_artwork_order("mann", sample, accessible=False)
        c_opt, inf_o, _ = _evaluate_sequence("mann", opt_seq, accessible=False)
        opt_acc = optimize_artwork_order("mann", sample, accessible=True)
        _, inf_acc, no_stairs = _evaluate_sequence("mann", opt_acc, accessible=True)
        acc_ok = "OK" if (inf_acc == 0 and no_stairs) else "FAIL"
        label = f"Selezione casuale #{idx} ({k} opere)"
        print(f"{label:<52} | {len(sample):>5} | {c_raw:>9.1f} | {c_opt:>9.1f} | {inf_r + inf_o:>3} | {acc_ok:>6}")


if __name__ == "__main__":
    main()

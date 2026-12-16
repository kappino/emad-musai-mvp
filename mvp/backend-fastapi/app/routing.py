"""Motore di navigazione museale. Rappresenta i musei come grafi pesati, calcola cammini minimi e ottimizza la sequenza di visita rispettando l'accessibilità.

Confini del modulo: i modelli descrivono i dati, le primitive di sicurezza restano centralizzate
e il motore di navigazione non dipende dalla presentazione Flutter.
"""

from __future__ import annotations

import heapq
import re
from collections import defaultdict

from .database import get_db

# Struttura: identificativo museo -> nodi -> (nodo adiacente, peso in secondi, richiede scale).
GraphType = dict[str, list[tuple[str, float, bool]]]

ENTRY_NODE: dict[str, str] = {
    "mann": "atrio",
    "uffizi": "ingresso",
}


def _add_edge(g: GraphType, a: str, b: str, weight: float = 10.0, requires_stairs: bool = False) -> None:
    g.setdefault(a, []).append((b, weight, requires_stairs))
    g.setdefault(b, []).append((a, weight, requires_stairs))


def _add_chain(g: GraphType, nodes: list[str], weight: float = 10.0) -> None:
    for a, b in zip(nodes, nodes[1:]):
        _add_edge(g, a, b, weight=weight, requires_stairs=False)


def _build_mann_graph() -> GraphType:
    g: GraphType = {}

    # --- Livello 0: Atrio, Collezione Farnese, Gemme Farnese, Campania Romana ---
    _add_edge(g, "atrio", "hub_floor_0", 5.0)
    # Ala destra (Farnese 1-8, 11-16, 25-29 + Gemme 9-10)
    _add_chain(g, ["atrio", "sala_1", "sala_2", "sala_3", "sala_4", "sala_5", "sala_6", "sala_7"])
    _add_edge(g, "sala_1", "sala_7", 10.0)
    _add_chain(g, ["sala_7", "sala_8", "sala_11", "sala_12", "sala_13", "sala_14", "sala_15", "sala_16"])
    _add_chain(g, ["sala_11", "sala_9", "sala_10"])
    _add_chain(g, ["sala_16", "sala_25", "sala_26", "sala_27", "sala_28", "sala_29", "atrio"])
    _add_edge(g, "sala_8", "sala_29", 12.0)

    # Ala sinistra (Campania Romana 30, 32-35, 38-45, 49)
    _add_chain(g, ["atrio", "sala_30", "sala_32", "sala_33", "sala_34"])
    _add_chain(g, ["sala_30", "sala_35", "sala_38", "sala_39", "sala_40", "sala_41", "sala_42", "sala_44", "sala_45", "atrio"])
    _add_edge(g, "sala_45", "sala_49", 10.0)
    _add_edge(g, "sala_34", "sala_38", 12.0)

    # --- Livello -1: Collezione Egizia (Sale 17-23) ---
    _add_edge(g, "hub_floor_-1", "sala_17", 5.0)
    _add_chain(g, ["sala_17", "sala_18", "sala_19", "sala_20", "sala_21", "sala_22", "sala_23"])

    # --- Livello 1: Mosaici (57-64), Gabinetto Segreto (65), Numismatica (51-56) ---
    _add_edge(g, "hub_floor_1", "sala_57", 5.0)
    _add_chain(g, ["sala_57", "sala_58", "sala_59", "sala_60", "sala_61", "sala_62", "sala_63", "sala_64", "sala_57"])
    _add_edge(g, "sala_61", "sala_65", 10.0)
    _add_edge(g, "sala_62", "sala_65", 10.0)
    _add_chain(g, ["hub_floor_1", "sala_51", "sala_52", "sala_53", "sala_54", "sala_55", "sala_56"])

    # --- Livello 2: Meridiana, Affreschi (66-78), Iside (79-84), Vita Quotidiana (85-89), Pompei (90-96), Papiri (114-117), Magna Grecia (130-143) ---
    _add_edge(g, "hub_floor_2", "salone_meridiana", 5.0)
    _add_chain(g, ["salone_meridiana", "sala_66", "sala_67", "sala_68", "sala_69", "sala_70", "sala_71", "sala_72", "sala_73", "sala_74", "sala_75", "sala_77", "sala_78"])
    _add_chain(g, ["sala_75", "sala_79", "sala_80", "sala_81", "sala_82", "sala_83", "sala_84"])
    _add_chain(g, ["salone_meridiana", "sala_89", "sala_88", "sala_87", "sala_86", "sala_85", "sala_96"])
    _add_edge(g, "sala_84", "sala_85", 10.0)
    _add_chain(g, ["sala_89", "sala_90", "sala_91", "sala_92", "sala_93", "sala_94", "sala_95", "sala_96"])
    # Villa dei Papiri (114-117)
    _add_chain(g, ["salone_meridiana", "sala_114", "sala_115", "sala_116", "sala_117"])
    # Magna Grecia (130-143) & Preistoria (122-128)
    _add_chain(g, ["salone_meridiana", "sala_130", "sala_131", "sala_132", "sala_133", "sala_134", "sala_135", "sala_136", "sala_137", "sala_138", "sala_139", "sala_140", "sala_141", "sala_142", "sala_143", "salone_meridiana"])
    _add_edge(g, "sala_117", "sala_139", 12.0)
    _add_chain(g, ["sala_135", "sala_122", "sala_123", "sala_124", "sala_125", "sala_126", "sala_127", "sala_128", "salone_meridiana"])

    # --- Collegamenti verticali (Scalone = 35s requires_stairs=True | Ascensore = 25s requires_stairs=False) ---
    # Livello 0 <-> Livello -1
    _add_edge(g, "atrio", "scalone_0_-1", 17.5, requires_stairs=True)
    _add_edge(g, "scalone_0_-1", "hub_floor_-1", 17.5, requires_stairs=True)
    _add_edge(g, "atrio", "ascensore_0_-1", 12.5, requires_stairs=False)
    _add_edge(g, "ascensore_0_-1", "hub_floor_-1", 12.5, requires_stairs=False)
    # Livello 0 <-> Livello 1
    _add_edge(g, "atrio", "scalone_0_1", 17.5, requires_stairs=True)
    _add_edge(g, "scalone_0_1", "hub_floor_1", 17.5, requires_stairs=True)
    _add_edge(g, "atrio", "ascensore_0_1", 12.5, requires_stairs=False)
    _add_edge(g, "ascensore_0_1", "hub_floor_1", 12.5, requires_stairs=False)
    # Livello 1 <-> Livello 2
    _add_edge(g, "hub_floor_1", "scalone_1_2", 17.5, requires_stairs=True)
    _add_edge(g, "scalone_1_2", "hub_floor_2", 17.5, requires_stairs=True)
    _add_edge(g, "hub_floor_1", "ascensore_1_2", 12.5, requires_stairs=False)
    _add_edge(g, "ascensore_1_2", "hub_floor_2", 12.5, requires_stairs=False)

    return g


def _build_uffizi_graph() -> GraphType:
    g: GraphType = {}
    # 2° Piano Galleria (A4 Giotto -> A11-12 Botticelli -> A35 Leonardo -> A38 Michelangelo/Raffaello)
    _add_edge(g, "ingresso", "hub_floor_2", 10.0)
    _add_chain(g, ["hub_floor_2", "sala_2", "sala_4", "sala_10", "sala_11", "sala_12", "sala_14", "sala_35", "sala_38", "sala_41"])
    _add_chain(g, ["hub_floor_2", "sala_a4", "sala_a11", "sala_a12", "sala_a35", "sala_a38"])
    # 1° Piano Nobile (Tiziano D23 / 83 -> Caravaggio E4-E5 / 90)
    _add_chain(g, ["hub_floor_1", "sala_83", "sala_90"])
    _add_chain(g, ["hub_floor_1", "sala_d23", "sala_e4", "sala_e5"])
    # Collegamenti verticali 2° Piano <-> 1° Piano
    _add_edge(g, "hub_floor_2", "scalone_2_1", 17.5, requires_stairs=True)
    _add_edge(g, "scalone_2_1", "hub_floor_1", 17.5, requires_stairs=True)
    _add_edge(g, "hub_floor_2", "ascensore_2_1", 12.5, requires_stairs=False)
    _add_edge(g, "ascensore_2_1", "hub_floor_1", 12.5, requires_stairs=False)
    return g


MUSEUM_GRAPHS: dict[str, GraphType] = {
    "mann": _build_mann_graph(),
    "uffizi": _build_uffizi_graph(),
}


def _load_db_graph(museum_id: str) -> tuple[GraphType, str, dict[str, tuple[str, int]]] | None:
    """Carica il grafo custom da map_nodes/map_edges se definito per il museo, altrimenti None."""
    mid = museum_id.strip().lower()
    try:
        with get_db() as conn:
            nodes = conn.execute(
                "SELECT id, node_key, label, node_type, floor FROM map_nodes WHERE museum_id = ? ORDER BY id ASC",
                (mid,),
            ).fetchall()
            if not nodes:
                return None
            edges = conn.execute(
                "SELECT from_node_id, to_node_id, weight, requires_stairs FROM map_edges WHERE museum_id = ?",
                (mid,),
            ).fetchall()
    except Exception:
        return None

    id_to_key = {r["id"]: r["node_key"] for r in nodes}
    label_meta = {r["node_key"]: (r["label"], int(r["floor"])) for r in nodes}
    g: GraphType = {r["node_key"]: [] for r in nodes}
    entry = next((r["node_key"] for r in nodes if r["node_type"] == "entrance"), nodes[0]["node_key"])
    for e in edges:
        k1 = id_to_key.get(e["from_node_id"])
        k2 = id_to_key.get(e["to_node_id"])
        if k1 and k2:
            _add_edge(g, k1, k2, weight=float(e["weight"]), requires_stairs=bool(e["requires_stairs"]))
    return g, entry, label_meta


def _resolve_graph(museum_id: str) -> tuple[GraphType | None, str, dict[str, tuple[str, int]]]:
    mid = museum_id.strip().lower()
    db_loaded = _load_db_graph(mid)
    if db_loaded is not None:
        return db_loaded
    return MUSEUM_GRAPHS.get(mid), ENTRY_NODE.get(mid, "atrio"), {}


def room_to_node(museum_id: str, room: str, floor: int) -> str:
    """Normalizza il nome della sala in un nodo del grafo del museo, con fallback all'hub di piano."""
    mid = museum_id.strip().lower()
    graph, entry, label_meta = _resolve_graph(mid)
    if not graph:
        return f"hub_floor_{floor}"

    low = (room or "").strip().lower()
    # Cerca prima una corrispondenza esatta con etichetta o chiave del grafo personalizzato nel database.
    if label_meta:
        for key, (lbl, n_floor) in label_meta.items():
            if n_floor == floor and (low == lbl.lower() or low == key.lower() or lbl.lower() in low):
                return key
        for key, (lbl, _) in label_meta.items():
            if low == lbl.lower() or low == key.lower():
                return key

    if "atrio" in low or "ingresso" in low or "scalone" in low:
        if entry in graph:
            return entry
    if "meridiana" in low and "salone_meridiana" in graph:
        return "salone_meridiana"

    # Cerca prima i codici alfanumerici degli Uffizi (A11, D23, E4), poi i numeri delle sale.
    m_alpha = re.search(r"\b([a-e]\d{1,2})\b", low)
    if m_alpha:
        cand = f"sala_{m_alpha.group(1)}"
        if cand in graph:
            return cand

    m_num = re.search(r"\b(\d{1,3})\b", low)
    if m_num:
        cand = f"sala_{m_num.group(1)}"
        if cand in graph:
            return cand

    hub = f"hub_floor_{floor}"
    if hub in graph:
        return hub
    return entry


def shortest_path(
    museum_id: str,
    start: str,
    goal: str,
    accessible: bool = False,
) -> tuple[float, list[str]]:
    """Dijkstra su grafo pesato. Se accessible=True ignora gli archi con requires_stairs=True."""
    graph, _, _ = _resolve_graph(museum_id)
    if not graph or start not in graph or goal not in graph:
        return (float("inf"), [])
    if start == goal:
        return (0.0, [start])

    pq: list[tuple[float, str]] = [(0.0, start)]
    dist: dict[str, float] = {start: 0.0}
    prev: dict[str, str] = {}

    while pq:
        cost, node = heapq.heappop(pq)
        if cost > dist.get(node, float("inf")):
            continue
        if node == goal:
            path = [goal]
            cur = goal
            while cur in prev:
                cur = prev[cur]
                path.append(cur)
            path.reverse()
            return (cost, path)

        for nxt, w, req_stairs in graph.get(node, ()):
            if accessible and req_stairs:
                continue
            new_cost = cost + w
            if new_cost < dist.get(nxt, float("inf")):
                dist[nxt] = new_cost
                prev[nxt] = node
                heapq.heappush(pq, (new_cost, nxt))

    return (float("inf"), [])


def _route_cost(order: list[str], start_node: str, dist_matrix: dict[tuple[str, str], float]) -> float:
    total = dist_matrix.get((start_node, order[0]), 1e6)
    for a, b in zip(order, order[1:]):
        total += dist_matrix.get((a, b), 1e6)
    return total


def optimize_artwork_order(
    museum_id: str,
    artworks: list[dict],
    start_node: str | None = None,
    accessible: bool = False,
) -> list[dict]:
    """Raggruppa per sala e ottimizza l'ordine di visita (Nearest Neighbor + 2-opt su Dijkstra)."""
    if len(artworks) <= 1:
        return list(artworks)

    mid = museum_id.strip().lower()
    graph, default_entry, _ = _resolve_graph(mid)
    if not graph:
        return sorted(
            artworks,
            key=lambda a: (int(a.get("floor", 0)), int(a.get("room_order", 0)), int(a.get("id", 0))),
        )

    entry = start_node if (start_node and start_node in graph) else default_entry

    # 1. Raggruppa opere nella stessa sala per evitare avanti-indietro
    grouped: dict[str, list[dict]] = defaultdict(list)
    for art in artworks:
        node = room_to_node(mid, str(art.get("room", "")), int(art.get("floor", 0)))
        grouped[node].append(art)

    for node in grouped:
        grouped[node].sort(key=lambda a: (int(a.get("room_order", 0)), int(a.get("id", 0))))

    nodes = list(grouped.keys())
    if len(nodes) == 1:
        return grouped[nodes[0]]

    # 2. Matrice distanze minime con Dijkstra
    all_nodes = list(dict.fromkeys([entry, *nodes]))
    dist_matrix: dict[tuple[str, str], float] = {}
    for a in all_nodes:
        for b in all_nodes:
            if a == b:
                dist_matrix[(a, b)] = 0.0
            else:
                d, _ = shortest_path(mid, a, b, accessible=accessible)
                dist_matrix[(a, b)] = d if d < float("inf") else 1e6

    # 3. Nearest Neighbor dal nodo iniziale
    remaining = set(nodes)
    order: list[str] = []
    current = entry
    while remaining:
        nxt = min(remaining, key=lambda n: (dist_matrix[(current, n)], n))
        order.append(nxt)
        remaining.remove(nxt)
        current = nxt

    # 4. 2-opt locale (solo se >= 4 sale distinte)
    if len(order) >= 4:
        improved = True
        best_cost = _route_cost(order, entry, dist_matrix)
        while improved:
            improved = False
            for i in range(len(order) - 1):
                for j in range(i + 2, len(order)):
                    cand = order[:i] + list(reversed(order[i : j + 1])) + order[j + 1 :]
                    cand_cost = _route_cost(cand, entry, dist_matrix)
                    if cand_cost + 1e-6 < best_cost:
                        order = cand
                        best_cost = cand_cost
                        improved = True

    result: list[dict] = []
    for node in order:
        result.extend(grouped[node])
    return result


def _format_node_label(node: str) -> str:
    if node == "atrio":
        return "Atrio"
    if node == "ingresso":
        return "Ingresso"
    if node == "salone_meridiana":
        return "Salone della Meridiana"
    if node.startswith("sala_"):
        return f"Sala {node[5:].upper()}"
    if node.startswith("ascensore_"):
        return "ascensore"
    if node.startswith("scalone_"):
        return "scalone"
    return node.replace("_", " ")


def describe_transition(
    museum_id: str,
    from_art: dict,
    to_art: dict,
    accessible: bool = False,
) -> str:
    """Genera un'indicazione di spostamento reale basata sui nodi del cammino minimo."""
    mid = museum_id.strip().lower()
    from_floor = int(from_art.get("floor", 0))
    to_floor = int(to_art.get("floor", 0))
    from_node = room_to_node(mid, str(from_art.get("room", "")), from_floor)
    to_node = room_to_node(mid, str(to_art.get("room", "")), to_floor)

    if from_node == to_node and from_floor == to_floor:
        return "resta nella stessa sala"

    cost, path = shortest_path(mid, from_node, to_node, accessible=accessible)
    to_label = _format_node_label(to_node)
    from_label = _format_node_label(from_node)

    if from_floor != to_floor:
        via = "prendi l'ascensore" if accessible else "usa lo scalone o l'ascensore"
        return (
            f"{via} "
            f"da {from_art.get('floor_label', f'Livello {from_floor}')} "
            f"a {to_art.get('floor_label', f'Livello {to_floor}')} verso {to_label}"
        )

    if cost < float("inf") and len(path) > 2:
        mids = [
            _format_node_label(n)
            for n in path[1:-1]
            if not n.startswith("hub_floor_")
        ]
        if mids:
            return f"da {from_label} attraversa {', '.join(mids[:3])} per raggiungere {to_label}"

    return f"prosegui sullo stesso piano da {from_label} verso {to_label}"

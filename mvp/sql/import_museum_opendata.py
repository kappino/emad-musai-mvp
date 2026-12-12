#!/usr/bin/env python3
"""
ETL universale Open Data (Wikidata SPARQL + Wikimedia Commons) per MusAI.
Permette di fare onboarding di QUALSIASI museo del mondo a partire dal suo QID Wikidata:
  - MANN Napoli:         Q637248
  - Galleria Uffizi:     Q51252
  - Museo Capodimonte:   Q2495679
  - Van Gogh Museum:     Q224124
  - Louvre:              Q19675

Esempi:
  python import_museum_opendata.py --qid Q637248 --limit 100 --dry-run
  python import_museum_opendata.py --qid Q637248 --limit 100 --sqlite ../backend-fastapi/data/musai.db
"""
import argparse
import re
import sqlite3
from datetime import datetime, timezone

import httpx

SPARQL_ENDPOINT = "https://query.wikidata.org/sparql"
HEADERS = {
    "User-Agent": "MusAI-EMAD-OpenData-Importer/1.0 (https://github.com/kappino/emad-musai-mvp)",
    "Accept": "application/sparql-results+json",
}

# Numeri di inventario già presenti nel seed calibrato MANN (per evitare duplicati)
SEED_INV_NUMBERS = {
    "6001", "6374", "6033", "6020", "6009", "6011",
    "6002", "9991", "10020", "9084", "5626", "27611",
}


def build_query(qid: str, limit: int) -> str:
    return f"""
SELECT ?item ?itemLabel ?itemDescription ?inv ?creatorLabel ?inception ?image ?sitelinks WHERE {{
  ?item wdt:P195 wd:{qid} .
  ?item wdt:P18 ?image .
  ?item wikibase:sitelinks ?sitelinks .
  OPTIONAL {{ ?item wdt:P217 ?inv . }}
  OPTIONAL {{ ?item wdt:P170 ?creator . }}
  OPTIONAL {{ ?item wdt:P571 ?inception . }}
  SERVICE wikibase:label {{ bd:serviceParam wikibase:language "it,en". }}
}}
ORDER BY DESC(?sitelinks)
LIMIT {limit * 3}
"""


def clean_period(raw: str) -> str:
    if not raw:
        return "Epoca classica"
    m = re.match(r"^(-?)(\d{4})-", raw)
    if not m:
        return raw[:40]
    sign, year = m.group(1), int(m.group(2))
    return f"{year} a.C." if sign == "-" else f"{year} d.C."


def commons_thumb_url(raw_url: str, width: int = 500) -> str:
    if "Special:FilePath/" in raw_url:
        return f"{raw_url}?width={width}"
    return raw_url


def infer_mann_section(title: str, desc: str, idx: int) -> tuple[int, str, str, int, float, float]:
    """Assegna piano/sezione coerente con la planimetria ufficiale del MANN in base al tipo opera."""
    blob = f"{title} {desc}".lower()
    jitter_x = ((idx * 37) % 100) / 1000.0 - 0.05
    jitter_y = ((idx * 53) % 100) / 1000.0 - 0.05

    if any(k in blob for k in ("mosaic", "mosaico")):
        return (1, "Livello 1", "Sezione Mosaici (Open Data)", 59 + (idx % 5), 0.25 + jitter_x, 0.45 + jitter_y)
    if any(k in blob for k in ("affresco", "fresco", "pittura", "dipinto", "painting")):
        return (2, "Livello 2", "Sezione Affreschi (Open Data)", 68 + (idx % 8), 0.75 + jitter_x, 0.72 + jitter_y)
    if any(k in blob for k in ("papiri", "ercolano", "herculaneum", "bronzo", "bronze")):
        return (2, "Livello 2", "Villa dei Papiri (Open Data)", 115 + (idx % 3), 0.25 + jitter_x, 0.16 + jitter_y)
    if any(k in blob for k in ("vaso", "anfora", "cratere", "ceramica", "vase")):
        return (2, "Livello 2", "Magna Grecia (Open Data)", 132 + (idx % 8), 0.24 + jitter_x, 0.65 + jitter_y)
    if any(k in blob for k in ("cammeo", "intaglio", "agata", "gemma", "gem", "cameo")):
        return (0, "Livello 0", "Gemme Farnese (Open Data)", 9, 0.945, 0.84)
    return (0, "Livello 0", "Collezione Farnese / Scultura (Open Data)", 15 + (idx % 12), 0.72 + jitter_x, 0.50 + jitter_y)


def fetch_museum_artworks(qid: str, limit: int) -> list[dict]:
    resp = httpx.get(
        SPARQL_ENDPOINT,
        params={"query": build_query(qid, limit), "format": "json"},
        headers=HEADERS,
        timeout=45.0,
    )
    resp.raise_for_status()
    rows = resp.json()["results"]["bindings"]

    seen_qids: set[str] = set()
    artworks: list[dict] = []
    for row in rows:
        item_qid = row["item"]["value"].rsplit("/", 1)[-1]
        if item_qid in seen_qids:
            continue
        title = row.get("itemLabel", {}).get("value", "").strip()
        if not title or re.fullmatch(r"Q\d+", title):
            continue
        seen_qids.add(item_qid)

        inv = row.get("inv", {}).get("value", "").strip()
        inv_digits = "".join(re.findall(r"\d+", inv))
        if qid == "Q637248" and inv_digits in SEED_INV_NUMBERS:
            continue

        code = f"WD-{item_qid}" if not inv else f"MANN-{re.sub(r'[^A-Za-z0-9]+', '', inv)[:12]}"
        desc = row.get("itemDescription", {}).get("value", "").strip()
        raw_creator = row.get("creatorLabel", {}).get("value", "").strip()
        creator = (
            "Autore anonimo"
            if (not raw_creator or raw_creator.startswith("http"))
            else raw_creator
        )
        period = clean_period(row.get("inception", {}).get("value", ""))
        image = commons_thumb_url(row["image"]["value"])
        sitelinks = int(row.get("sitelinks", {}).get("value", "0"))

        artworks.append(
            {
                "qid": item_qid,
                "code": code,
                "title": title,
                "artist": creator,
                "period": period,
                "summary": desc or f"Opera della collezione del museo ({item_qid}).",
                "description": (
                    f"{title}. {desc[0].upper() + desc[1:] + '. ' if desc else ''}"
                    f"Autore: {creator}. Datazione: {period}. "
                    f"Fonte Open Data: Wikidata ({item_qid}) · Wikimedia Commons."
                ),
                "image_url": image,
                "sitelinks": sitelinks,
            }
        )
        if len(artworks) >= limit:
            break
    return artworks


def upsert_sqlite(db_path: str, artworks: list[dict]) -> int:
    conn = sqlite3.connect(db_path)
    existing_titles = {
        r[0].strip().lower()
        for r in conn.execute("SELECT title FROM artworks").fetchall()
    }
    now = datetime.now(timezone.utc).isoformat()
    inserted = 0
    for idx, art in enumerate(artworks, start=1):
        norm_title = art["title"].strip().lower()
        if any(
            norm_title in t or t in norm_title
            for t in existing_titles
            if len(t) > 5 and len(norm_title) > 5
        ):
            continue
        floor, flabel, room, rorder, mx, my = infer_mann_section(
            art["title"], art["summary"], idx
        )
        cur = conn.execute(
            """
            INSERT OR IGNORE INTO artworks (
                code, title, artist, period, floor, floor_label, room, room_order,
                map_x, map_y, status, status_note, summary, description, image_url, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'exhibited', '', ?, ?, ?, ?)
            """,
            (
                art["code"],
                art["title"],
                art["artist"],
                art["period"],
                floor,
                flabel,
                room,
                rorder,
                round(min(max(mx, 0.10), 0.94), 3),
                round(min(max(my, 0.12), 0.90), 3),
                art["summary"],
                art["description"],
                art["image_url"],
                now,
            ),
        )
        if cur.rowcount > 0:
            existing_titles.add(norm_title)
            inserted += 1
    conn.commit()
    conn.close()
    return inserted


def main() -> None:
    parser = argparse.ArgumentParser(
        description="MusAI Universal Museum Open Data Importer (Wikidata SPARQL)"
    )
    parser.add_argument("--qid", default="Q637248", help="Wikidata QID del museo (default: Q637248 = MANN)")
    parser.add_argument("--limit", type=int, default=120, help="Numero massimo di opere da estrarre")
    parser.add_argument("--sqlite", default="", help="Percorso DB SQLite in cui importare")
    parser.add_argument("--dry-run", action="store_true", help="Mostra anteprima senza scrivere sul DB")
    args = parser.parse_args()

    items = fetch_museum_artworks(args.qid, args.limit)
    print(f"Estratte {len(items)} opere reali da Wikidata ({args.qid}) con foto CC.")

    if args.sqlite and not args.dry_run:
        added = upsert_sqlite(args.sqlite, items)
        print(f"Importate {added} nuove opere in {args.sqlite} (duplicati saltati).")
    else:
        for i, a in enumerate(items[:15], start=1):
            print(f"  {i:2d}. [{a['code']}] {a['title']} — {a['artist']} ({a['period']})")


if __name__ == "__main__":
    main()

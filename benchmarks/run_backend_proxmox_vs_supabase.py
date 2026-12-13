#!/usr/bin/env python3
"""
Benchmark riproducibile Backend: FastAPI Self-Hosted su Proxmox (musai.kappino.me)
vs Supabase BaaS Cloud (eu-central-1).

Misura scenari reali di un visitatore museale:
  1) Catalogo completo (keep-alive, N=30) + ETag 304 Not Modified (FastAPI)
  2) Ricerca filtrata ("Farnese", 1:1 stesso sottoinsieme)
  3) Lettura singola opera (MANN-6001, 1:1 ~1 KB payload)
  4) Cold start TCP+TLS (N=10, nuova connessione per richiesta)

Uso:
  SUPABASE_URL=https://<proj>.supabase.co SUPABASE_KEY=<publishable_key> \
    ../mvp/backend-fastapi/.venv/bin/python run_backend_proxmox_vs_supabase.py \
    --proxmox-url https://musai.kappino.me \
    --out results_proxmox_vs_supabase.json
"""
import argparse
import json
import os
import statistics
import time
from datetime import datetime, timezone
from pathlib import Path

import httpx


def pct(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    s = sorted(values)
    k = (len(s) - 1) * (p / 100.0)
    f = int(k)
    c = min(f + 1, len(s) - 1)
    return round(s[f] + (s[c] - s[f]) * (k - f), 1)


def summarize(name: str, latencies: list[float], payload_bytes: int, item_count: int, errors: int) -> dict:
    return {
        "scenario": name,
        "runs": len(latencies) + errors,
        "errors": errors,
        "items": item_count,
        "payload_bytes": payload_bytes,
        "min_ms": round(min(latencies), 1) if latencies else 0.0,
        "p50_ms": pct(latencies, 50),
        "avg_ms": round(statistics.mean(latencies), 1) if latencies else 0.0,
        "p95_ms": pct(latencies, 95),
        "p99_ms": pct(latencies, 99),
        "max_ms": round(max(latencies), 1) if latencies else 0.0,
    }


def bench_warm(name: str, url: str, headers: dict[str, str], runs: int) -> dict:
    latencies: list[float] = []
    errors = 0
    payload_bytes = 0
    items = 0
    h = {"User-Agent": "MusAI-Benchmark/2.0", **headers}
    with httpx.Client(timeout=15.0, headers=h) as client:
        for _ in range(2):
            client.get(url)
        for _ in range(runs):
            t0 = time.perf_counter()
            try:
                r = client.get(url)
                r.raise_for_status()
                latencies.append((time.perf_counter() - t0) * 1000.0)
                payload_bytes = len(r.content)
                data = r.json()
                items = len(data) if isinstance(data, list) else 1
            except Exception:
                errors += 1
    return summarize(name, latencies, payload_bytes, items, errors)


def bench_etag_304(name: str, url: str, runs: int) -> dict:
    latencies: list[float] = []
    errors = 0
    h = {"User-Agent": "MusAI-Benchmark/2.0"}
    with httpx.Client(timeout=15.0, headers=h) as client:
        first = client.get(url)
        first.raise_for_status()
        etag = first.headers.get("etag", "")
        if not etag:
            return summarize(name, [], 0, 0, runs)
        for _ in range(runs):
            t0 = time.perf_counter()
            try:
                r = client.get(url, headers={"If-None-Match": etag})
                if r.status_code != 304:
                    errors += 1
                else:
                    latencies.append((time.perf_counter() - t0) * 1000.0)
            except Exception:
                errors += 1
    return summarize(name, latencies, 0, 0, errors)


def bench_cold(name: str, url: str, headers: dict[str, str], runs: int) -> dict:
    latencies: list[float] = []
    errors = 0
    payload_bytes = 0
    items = 0
    h = {"User-Agent": "MusAI-Benchmark/2.0", "Connection": "close", **headers}
    for _ in range(runs):
        t0 = time.perf_counter()
        try:
            with httpx.Client(timeout=15.0, headers=h) as client:
                r = client.get(url)
                r.raise_for_status()
                latencies.append((time.perf_counter() - t0) * 1000.0)
                payload_bytes = len(r.content)
                data = r.json()
                items = len(data) if isinstance(data, list) else 1
        except Exception:
            errors += 1
    return summarize(name, latencies, payload_bytes, items, errors)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--proxmox-url", default="https://musai.kappino.me")
    parser.add_argument("--supabase-url", default=os.getenv("SUPABASE_URL", ""))
    parser.add_argument("--supabase-key", default=os.getenv("SUPABASE_KEY", ""))
    parser.add_argument("--runs", type=int, default=30)
    parser.add_argument("--cold-runs", type=int, default=10)
    parser.add_argument("--out", default="results_proxmox_vs_supabase.json")
    args = parser.parse_args()

    p_url = args.proxmox_url.rstrip("/")
    s_url = args.supabase_url.rstrip("/")
    sb_headers = {"apikey": args.supabase_key}
    if args.supabase_key and not args.supabase_key.startswith("sb_publishable_"):
        sb_headers["Authorization"] = f"Bearer {args.supabase_key}"

    scenarios: list[dict] = []

    # 1. Catalogo completo (warm keep-alive)
    scenarios.append(bench_warm("proxmox_catalog_mann_123", f"{p_url}/api/artworks?museum_id=mann", {}, args.runs))
    scenarios.append(bench_etag_304("proxmox_catalog_mann_etag_304", f"{p_url}/api/artworks?museum_id=mann", args.runs))
    scenarios.append(bench_warm("proxmox_catalog_uffizi_50", f"{p_url}/api/artworks?museum_id=uffizi", {}, args.runs))
    if s_url and args.supabase_key:
        scenarios.append(
            bench_warm(
                "supabase_catalog_mann_12",
                f"{s_url}/rest/v1/artworks?select=*&order=floor.asc,room_order.asc",
                sb_headers,
                args.runs,
            )
        )

    # 2. Ricerca filtrata ("Farnese") — confronto diretto
    scenarios.append(bench_warm("proxmox_search_farnese", f"{p_url}/api/artworks?museum_id=mann&q=Farnese", {}, args.runs))
    if s_url and args.supabase_key:
        scenarios.append(
            bench_warm(
                "supabase_search_farnese",
                f"{s_url}/rest/v1/artworks?select=*&title=ilike.*Farnese*",
                sb_headers,
                args.runs,
            )
        )

    # 3. Single artwork point lookup (1:1 ~1 KB payload)
    scenarios.append(bench_warm("proxmox_single_artwork", f"{p_url}/api/artworks/1", {}, args.runs))
    if s_url and args.supabase_key:
        scenarios.append(
            bench_warm(
                "supabase_single_artwork",
                f"{s_url}/rest/v1/artworks?select=*&code=eq.MANN-6001",
                sb_headers,
                args.runs,
            )
        )

    # 4. Cold start TCP + TLS (nuova connessione)
    scenarios.append(bench_cold("proxmox_cold_tls_single", f"{p_url}/api/artworks/1", {}, args.cold_runs))
    if s_url and args.supabase_key:
        scenarios.append(
            bench_cold(
                "supabase_cold_tls_single",
                f"{s_url}/rest/v1/artworks?select=*&code=eq.MANN-6001",
                sb_headers,
                args.cold_runs,
            )
        )

    report = {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "proxmox_url": p_url,
        "supabase_region": "eu-central-1",
        "scenarios": scenarios,
    }
    out = Path(args.out)
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nSaved report -> {out.resolve()}\n")
    for s in scenarios:
        print(
            f"{s['scenario']:32s} | items={s['items']:3d} | bytes={s['payload_bytes']:6d} | "
            f"p50={s['p50_ms']:6.1f} ms | p95={s['p95_ms']:6.1f} ms | p99={s['p99_ms']:6.1f} ms | err={s['errors']}"
        )


if __name__ == "__main__":
    main()

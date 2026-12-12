#!/usr/bin/env python3
"""
Benchmark riproducibile per MusAI (Task 4 EMAD):
1) Backend latency: FastAPI self-hosted vs Supabase REST (p50 / p95 / p99 ms)
2) Multi-LLM comparison: Groq vs Gemini vs Local llama-server (Qwen3.6-35B-A3B)

Esempio d'uso:
  ../mvp/backend-fastapi/.venv/bin/python run_benchmark.py \
    --fastapi-url http://127.0.0.1:8001 \
    --llm-targets groq:llama-3.3-70b-versatile local:qwen3.6-35b-a3b
"""
import argparse
import json
import statistics
import time
from pathlib import Path

import httpx

TEST_PROMPTS = [
    {"id": "P1_IT_STD", "artwork_id": 1, "language": "it", "tone": "standard", "question": "Cosa tiene nascosto Ercole dietro la schiena e perché sembra stanco?"},
    {"id": "P2_EN_STD", "artwork_id": 9, "language": "en", "tone": "standard", "question": "How big is the Alexander Mosaic and where was it discovered?"},
    {"id": "P3_IT_KIDS", "artwork_id": 8, "language": "it", "tone": "kids", "question": "Perché i romani mettevano un cane disegnato sul pavimento di casa?"},
    {"id": "P4_IT_EXPERT", "artwork_id": 6, "language": "it", "tone": "expert", "question": "In che modo il Doriforo esprime il concetto di chiasmo nel Canone di Policleto?"},
    {"id": "P5_LOAN_STATUS", "artwork_id": 3, "language": "it", "tone": "standard", "question": "Posso vedere il Busto di Caracalla oggi in sala?"},
    {"id": "P6_OUT_OF_SCOPE", "artwork_id": 1, "language": "it", "tone": "standard", "question": "Quanto costa il biglietto della metropolitana di Napoli?"},
]


def percentile(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    s = sorted(values)
    k = (len(s) - 1) * (p / 100.0)
    f = int(k)
    c = min(f + 1, len(s) - 1)
    return round(s[f] + (s[c] - s[f]) * (k - f), 1)


def bench_backend(name: str, url: str, headers: dict[str, str], runs: int) -> dict:
    latencies: list[float] = []
    errors = 0
    with httpx.Client(timeout=15.0) as client:
        for _ in range(runs):
            t0 = time.perf_counter()
            try:
                r = client.get(url, headers=headers)
                r.raise_for_status()
                latencies.append((time.perf_counter() - t0) * 1000.0)
            except Exception:
                errors += 1
    return {
        "backend": name,
        "runs": runs,
        "errors": errors,
        "p50_ms": percentile(latencies, 50),
        "p95_ms": percentile(latencies, 95),
        "p99_ms": percentile(latencies, 99),
        "mean_ms": round(statistics.mean(latencies), 1) if latencies else 0.0,
    }


def bench_llm(fastapi_url: str, provider: str, model: str) -> dict:
    results = []
    latencies: list[float] = []
    with httpx.Client(timeout=60.0) as client:
        for p in TEST_PROMPTS:
            t0 = time.perf_counter()
            try:
                resp = client.post(
                    f"{fastapi_url}/api/artworks/{p['artwork_id']}/ask",
                    json={
                        "question": p["question"],
                        "language": p["language"],
                        "tone": p["tone"],
                        "provider": provider,
                        "model": model,
                    },
                )
                resp.raise_for_status()
                data = resp.json()
                ms = round((time.perf_counter() - t0) * 1000.0, 1)
                latencies.append(ms)
                results.append({
                    "prompt_id": p["id"],
                    "status": "ok",
                    "e2e_ms": ms,
                    "llm_ms": data.get("latency_ms", 0),
                    "answer_preview": data.get("answer", "")[:180],
                })
            except Exception as exc:
                results.append({"prompt_id": p["id"], "status": f"error: {exc}"})
    return {
        "provider": provider,
        "model": model,
        "p50_ms": percentile(latencies, 50),
        "p95_ms": percentile(latencies, 95),
        "mean_ms": round(statistics.mean(latencies), 1) if latencies else 0.0,
        "prompts": results,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="MusAI Backend & Multi-LLM Benchmark")
    parser.add_argument("--fastapi-url", default="http://127.0.0.1:8001")
    parser.add_argument("--supabase-url", default="")
    parser.add_argument("--supabase-key", default="")
    parser.add_argument("--runs", type=int, default=20)
    parser.add_argument("--llm-targets", nargs="*", default=[])
    parser.add_argument("--out", default="results.json")
    args = parser.parse_args()

    report: dict = {"backends": [], "llms": []}
    report["backends"].append(
        bench_backend("FastAPI Self-Hosted", f"{args.fastapi_url}/api/artworks", {}, args.runs)
    )
    if args.supabase_url and args.supabase_key:
        sb_headers = {"apikey": args.supabase_key}
        if not args.supabase_key.startswith("sb_publishable_"):
            sb_headers["Authorization"] = f"Bearer {args.supabase_key}"
        report["backends"].append(
            bench_backend(
                "Supabase BaaS",
                f"{args.supabase_url.rstrip('/')}/rest/v1/artworks?select=*",
                sb_headers,
                args.runs,
            )
        )

    for target in args.llm_targets:
        provider, model = target.split(":", 1)
        report["llms"].append(bench_llm(args.fastapi_url, provider, model))

    out_path = Path(args.out)
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Benchmark salvato in {out_path.resolve()}")
    for b in report["backends"]:
        print(f"  [Backend] {b['backend']}: p50={b['p50_ms']}ms p95={b['p95_ms']}ms errors={b['errors']}")
    for m in report["llms"]:
        print(f"  [LLM] {m['provider']}/{m['model']}: p50={m['p50_ms']}ms p95={m['p95_ms']}ms")


if __name__ == "__main__":
    main()

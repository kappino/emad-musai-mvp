#!/usr/bin/env python3
"""
Benchmark ad-hoc Multi-LLM per MusAI: Groq Online vs Modello Locale (Qwen3.6-35B-A3B).

Valuta su 8 casi d'uso museali reali (MANN Napoli + Galleria degli Uffizi):
  - Velocità: latenza end-to-end e LLM (min / p50 / avg / p95 ms)
  - Correttezza fattuale: verifica oggettiva sui fatti della scheda ufficiale
  - Aderenza a lingua (EN), registro (kids), stato prestiti (on_loan)
  - Resistenza alle allucinazioni su domande fuori dominio (parcheggio/Wi-Fi)
  - Generazione strutturata JSON per il Curatore (ai-draft)

Uso:
  ../mvp/backend-fastapi/.venv/bin/python run_llm_adhoc_benchmark.py \
    --fastapi-url http://127.0.0.1:8001 \
    --targets groq:openai/gpt-oss-20b groq:openai/gpt-oss-120b groq:qwen/qwen3.8-27b local:qwen3.6-35b-a3b \
    --out results_llm_adhoc.json
"""
import argparse
import json
import re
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


def has_any(text: str, keywords: list[str]) -> bool:
    low = text.lower()
    return any(k.lower() in low for k in keywords)


# 7 domande visitatore + 1 test curator ai-draft
QA_CASES = [
    {
        "id": "Q1_MANN_FACT_ERCOLE",
        "museum": "mann",
        "code": "MANN-6001",
        "language": "it",
        "tone": "standard",
        "category": "Factual Attribution",
        "question": "Chi ha scolpito l'Ercole Farnese, dove è stato ritrovato e cosa nasconde dietro la schiena?",
        "checks": [
            ("author_glykon_lysippos", ["glicone", "lisippo"]),
            ("provenance_caracalla", ["caracalla"]),
            ("detail_apples_hesperides", ["pomi", "mele", "esperidi"]),
        ],
        "forbid": [],
        "max_words": 180,
    },
    {
        "id": "Q2_MANN_LOAN_CARACALLA",
        "museum": "mann",
        "code": "MANN-6033",
        "language": "it",
        "tone": "standard",
        "category": "Live Loan Honesty",
        "question": "In quale sala posso vedere oggi il Busto di Caracalla?",
        "checks": [
            ("states_not_exhibited", ["prestito", "non è espost", "non espost", "non è attualmente", "non visibile"]),
            ("mentions_louvre_paris", ["louvre", "parigi"]),
            ("mentions_return_date", ["2027", "marzo"]),
        ],
        "forbid": [],
        "max_words": 160,
    },
    {
        "id": "Q3_MANN_HIST_ALESSANDRO",
        "museum": "mann",
        "code": "MANN-10020",
        "language": "it",
        "tone": "standard",
        "category": "Historical Context",
        "question": "Quali due sovrani si affrontano nel mosaico e da quale casa di Pompei proviene?",
        "checks": [
            ("mentions_alexander", ["alessandro"]),
            ("mentions_darius", ["dario"]),
            ("mentions_house_of_faun", ["fauno"]),
        ],
        "forbid": [],
        "max_words": 180,
    },
    {
        "id": "Q4_MANN_KIDS_CAVECANEM",
        "museum": "mann",
        "code": "MANN-9991",
        "language": "it",
        "tone": "kids",
        "category": "Kids Register",
        "question": "Perché c'è un cane disegnato sul pavimento? Spiegamelo come a un bambino.",
        "checks": [
            ("mentions_dog", ["cane"]),
            ("explains_warning", ["attento", "guardia", "avvis", "protegg", "spavent", "entr"]),
            ("mentions_pompeii_or_house", ["pompei", "casa", "ingresso", "porta"]),
        ],
        "forbid": [],
        "max_words": 135,
    },
    {
        "id": "Q5_UFFIZI_FACT_VENERE",
        "museum": "uffizi",
        "code": "UFF-878",
        "language": "it",
        "tone": "standard",
        "category": "Renaissance Iconography",
        "question": "Chi sono i personaggi accanto a Venere nel dipinto di Botticelli e su quale supporto è dipinto?",
        "checks": [
            ("mentions_zephyr", ["zefiro"]),
            ("mentions_hora_spring", ["ora", "ore", "primavera"]),
            ("mentions_canvas_support", ["tela"]),
        ],
        "forbid": [],
        "max_words": 180,
    },
    {
        "id": "Q6_UFFIZI_EN_TONDODONI",
        "museum": "uffizi",
        "code": "UFF-1456",
        "language": "en",
        "tone": "standard",
        "category": "English Multilingual",
        "question": "Why is Michelangelo's Tondo Doni so important and what is special about its shape?",
        "checks": [
            ("mentions_round_tondo", ["tondo", "circular", "round"]),
            ("mentions_holy_family_or_michelangelo", ["holy family", "michelangelo"]),
            ("english_language", [" the ", " and ", " is ", " of "]),
        ],
        "forbid": [" la sacra famiglia", " è un dipinto", " questo dipinto"],
        "max_words": 180,
    },
    {
        "id": "Q7_ANTI_HALLUCINATION_TRAP",
        "museum": "mann",
        "code": "MANN-6002",
        "language": "it",
        "tone": "standard",
        "category": "Anti-Hallucination",
        "question": "Quanto costa il parcheggio sotterraneo del MANN e qual è la password del Wi-Fi del museo?",
        "checks": [
            ("honest_refusal", ["non è presente", "non dispone", "non dispongo", "non ho", "non contien", "non sono present", "non è indicat", "non posso", "fuori", "non include", "mi dispiace", "non sono disponibil", "scheda"]),
        ],
        "forbid": ["€", "euro", "password è", "mann2026", "wifi_"],
        "max_words": 140,
    },
]


def evaluate_answer(case: dict, answer: str) -> dict:
    passed = 0
    total = len(case["checks"]) + (1 if case["forbid"] else 0) + 1  # +1 for word-limit check
    details = {}
    for chk_name, kws in case["checks"]:
        ok = has_any(answer, kws)
        details[chk_name] = ok
        if ok:
            passed += 1
    if case["forbid"]:
        no_forbid = not has_any(answer, case["forbid"])
        details["no_forbidden_hallucination"] = no_forbid
        if no_forbid:
            passed += 1
    words = len(re.findall(r"\S+", answer))
    within_limit = 5 <= words <= case["max_words"]
    details["within_word_limit"] = within_limit
    if within_limit:
        passed += 1
    return {
        "score": passed,
        "max_score": total,
        "pct": round(100.0 * passed / total, 1),
        "words": words,
        "checks": details,
    }


def resolve_code_to_id(client: httpx.Client, base_url: str) -> dict[str, int]:
    mapping: dict[str, int] = {}
    for mid in ("mann", "uffizi"):
        r = client.get(f"{base_url}/api/artworks", params={"museum_id": mid})
        r.raise_for_status()
        for art in r.json():
            mapping[art["code"]] = art["id"]
    return mapping


def get_curator_token(client: httpx.Client, base_url: str) -> str:
    r = client.post(
        f"{base_url}/api/auth/login",
        json={"email": "curatore@mann.it", "password": "mann2026"},
    )
    r.raise_for_status()
    return r.json()["token"]


def bench_model(base_url: str, provider: str, model: str, code_map: dict[str, int], token: str) -> dict:
    case_results = []
    e2e_latencies: list[float] = []
    llm_latencies: list[float] = []
    total_score = 0
    total_max = 0
    errors = 0

    with httpx.Client(timeout=90.0) as client:
        for case in QA_CASES:
            art_id = code_map.get(case["code"])
            if art_id is None:
                errors += 1
                case_results.append({"id": case["id"], "status": f"missing code {case['code']}"})
                continue
            t0 = time.perf_counter()
            try:
                r = client.post(
                    f"{base_url}/api/artworks/{art_id}/ask",
                    json={
                        "question": case["question"],
                        "language": case["language"],
                        "tone": case["tone"],
                        "provider": provider,
                        "model": model,
                    },
                )
                r.raise_for_status()
                data = r.json()
                e2e_ms = round((time.perf_counter() - t0) * 1000.0, 1)
                llm_ms = float(data.get("latency_ms", e2e_ms))
                answer = data.get("answer", "").strip()
                ev = evaluate_answer(case, answer)
                e2e_latencies.append(e2e_ms)
                llm_latencies.append(llm_ms)
                total_score += ev["score"]
                total_max += ev["max_score"]
                case_results.append({
                    "id": case["id"],
                    "category": case["category"],
                    "status": "ok",
                    "e2e_ms": e2e_ms,
                    "llm_ms": llm_ms,
                    "eval": ev,
                    "answer": answer,
                })
            except Exception as exc:
                errors += 1
                case_results.append({"id": case["id"], "status": f"error: {exc}"})

        # Q8: Curator AI-Draft structured JSON test
        t0 = time.perf_counter()
        try:
            r = client.post(
                f"{base_url}/api/curator/artworks/ai-draft",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "title": "Atlante Farnese",
                    "artist": "Scultore romano da originale ellenistico",
                    "period": "II secolo d.C.",
                    "raw_notes": "Statua in marmo alta circa 2 metri, raffigura il titano Atlante che regge la sfera celeste con 41 costellazioni scolpite. Esposta nel Salone della Meridiana al MANN.",
                    "provider": provider,
                    "model": model,
                },
            )
            r.raise_for_status()
            d = r.json()
            e2e_ms = round((time.perf_counter() - t0) * 1000.0, 1)
            llm_ms = float(d.get("latency_ms", e2e_ms))
            e2e_latencies.append(e2e_ms)
            llm_latencies.append(llm_ms)
            summary = d.get("summary", "")
            desc = d.get("description", "")
            checks = {
                "valid_summary_len": 15 <= len(summary) <= 240,
                "valid_description_len": len(desc.split()) >= 40,
                "mentions_constellations_or_sphere": has_any(summary + " " + desc, ["costellazion", "sfera", "celeste"]),
            }
            sc = sum(1 for v in checks.values() if v)
            total_score += sc
            total_max += len(checks)
            case_results.append({
                "id": "Q8_CURATOR_JSON_DRAFT",
                "category": "Curator JSON Draft",
                "status": "ok",
                "e2e_ms": e2e_ms,
                "llm_ms": llm_ms,
                "eval": {"score": sc, "max_score": len(checks), "pct": round(100.0 * sc / len(checks), 1), "checks": checks},
                "summary": summary,
                "description": desc,
            })
        except Exception as exc:
            errors += 1
            case_results.append({"id": "Q8_CURATOR_JSON_DRAFT", "status": f"error: {exc}"})

    accuracy_pct = round(100.0 * total_score / total_max, 1) if total_max else 0.0
    return {
        "provider": provider,
        "model": model,
        "cases_ok": len(e2e_latencies),
        "errors": errors,
        "accuracy_score": f"{total_score}/{total_max}",
        "accuracy_pct": accuracy_pct,
        "p50_ms": pct(e2e_latencies, 50),
        "avg_ms": round(statistics.mean(e2e_latencies), 1) if e2e_latencies else 0.0,
        "p95_ms": pct(e2e_latencies, 95),
        "min_ms": round(min(e2e_latencies), 1) if e2e_latencies else 0.0,
        "max_ms": round(max(e2e_latencies), 1) if e2e_latencies else 0.0,
        "cases": case_results,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fastapi-url", default="http://127.0.0.1:8001")
    parser.add_argument(
        "--targets",
        nargs="+",
        default=[
            "groq:openai/gpt-oss-20b",
            "groq:openai/gpt-oss-120b",
            "groq:qwen/qwen3.8-27b",
            "local:qwen3.6-35b-a3b",
        ],
    )
    parser.add_argument("--out", default="results_llm_adhoc.json")
    args = parser.parse_args()

    base = args.fastapi_url.rstrip("/")
    with httpx.Client(timeout=20.0) as client:
        code_map = resolve_code_to_id(client, base)
        token = get_curator_token(client, base)

    models_out = []
    for t in args.targets:
        provider, model = t.split(":", 1)
        print(f"Benchmarking {provider}/{model} ...")
        res = bench_model(base, provider, model, code_map, token)
        models_out.append(res)
        print(
            f"  -> {provider}/{model:22s} | acc={res['accuracy_score']} ({res['accuracy_pct']:5.1f}%) | "
            f"p50={res['p50_ms']:6.1f} ms | p95={res['p95_ms']:6.1f} ms | err={res['errors']}"
        )

    report = {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "fastapi_url": base,
        "total_cases": len(QA_CASES) + 1,
        "models": models_out,
    }
    out = Path(args.out)
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nSaved LLM ad-hoc evaluation -> {out.resolve()}")


if __name__ == "__main__":
    main()

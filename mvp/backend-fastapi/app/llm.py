"""Livello di integrazione multi-LLM. Uniforma le chiamate ai provider remoti e locali, raccoglie metriche e normalizza risposte testuali o JSON.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import json
import logging
import re
import time
from dataclasses import dataclass

import httpx

logger = logging.getLogger("musai.llm")

ALLOWED_MODELS: dict[str, set[str]] = {
    "groq": {"openai/gpt-oss-20b", "openai/gpt-oss-120b", "qwen/qwen3.8-27b"},
    "gemini": {"gemini-2.5-flash", "gemini-2.5-pro"},
    "local": {"qwen3.5:4b-q4_K_M", "qwen3.6-35b-a3b"},
}

from .config import (
    GEMINI_API_KEY,
    GEMINI_MODEL,
    GROQ_API_KEY,
    GROQ_BASE_URL,
    LLM_MODEL,
    LLM_PROVIDER,
    LLM_TIMEOUT_SECONDS,
    LOCAL_LLM_BASE_URL,
    LOCAL_LLM_MODEL,
    LOCAL_LLM_TIMEOUT_SECONDS,
    LOCAL_LLM_NUM_PREDICT,
)
from .database import get_db
from .security import utc_now_iso


@dataclass(frozen=True)
class LlmResult:
    text: str
    provider: str
    model: str
    latency_ms: int
    prompt_tokens: int = 0
    completion_tokens: int = 0


def _record_metric(task_type: str, res: LlmResult) -> None:
    try:
        with get_db() as conn:
            conn.execute(
                """
                INSERT INTO llm_metrics
                    (task_type, provider, model, latency_ms, prompt_tokens, completion_tokens, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    task_type,
                    res.provider,
                    res.model,
                    res.latency_ms,
                    res.prompt_tokens,
                    res.completion_tokens,
                    utc_now_iso(),
                ),
            )
    except Exception:
        pass


async def _call_openai_compatible(
    *,
    base_url: str,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float,
    json_mode: bool = False,
) -> tuple[str, int, int]:
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"

    payload: dict = {
        "model": model,
        "temperature": temperature,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
    }
    if "gpt-oss" in model.lower():
        payload["reasoning_effort"] = "low"
    if json_mode:
        payload["response_format"] = {"type": "json_object"}
    async with httpx.AsyncClient(timeout=LLM_TIMEOUT_SECONDS) as client:
        resp = await client.post(f"{base_url}/chat/completions", headers=headers, json=payload)
        resp.raise_for_status()
        data = resp.json()

    text = (data["choices"][0]["message"]["content"] or "").strip()
    usage = data.get("usage") or {}
    return text, int(usage.get("prompt_tokens", 0)), int(usage.get("completion_tokens", 0))


async def _call_ollama_native(
    *,
    base_url: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float,
    json_mode: bool = False,
) -> tuple[str, int, int]:
    """Invia una chat all'API nativa Ollama, disabilitando esplicitamente il thinking."""
    payload: dict = {
        "model": model,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
        "stream": False,
        "think": False,
        "options": {
            "temperature": temperature,
            "num_predict": LOCAL_LLM_NUM_PREDICT,
        },
    }
    if json_mode:
        payload["format"] = "json"

    async with httpx.AsyncClient(timeout=LOCAL_LLM_TIMEOUT_SECONDS) as client:
        resp = await client.post(
            f"{base_url}/api/chat",
            headers={"Content-Type": "application/json"},
            json=payload,
        )
        resp.raise_for_status()
        data = resp.json()

    message = data.get("message") or {}
    text = (message.get("content") or "").strip()
    if not text:
        raise RuntimeError("Ollama ha restituito una risposta senza contenuto testuale.")
    return (
        text,
        int(data.get("prompt_eval_count", 0)),
        int(data.get("eval_count", 0)),
    )


async def _call_gemini(
    *,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float,
    json_mode: bool = False,
) -> tuple[str, int, int]:
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    headers = {
        "Content-Type": "application/json",
        "x-goog-api-key": api_key,
    }
    payload = {
        "systemInstruction": {"parts": [{"text": system_prompt}]},
        "contents": [{"role": "user", "parts": [{"text": user_prompt}]}],
        "generationConfig": {"temperature": temperature},
    }
    async with httpx.AsyncClient(timeout=LLM_TIMEOUT_SECONDS) as client:
        resp = await client.post(url, headers=headers, json=payload)
        resp.raise_for_status()
        data = resp.json()

    candidates = data.get("candidates") or []
    parts = candidates[0]["content"]["parts"] if candidates else []
    text = "".join(p.get("text", "") for p in parts).strip()
    usage = data.get("usageMetadata") or {}
    return (
        text,
        int(usage.get("promptTokenCount", 0)),
        int(usage.get("candidatesTokenCount", 0)),
    )


async def generate_text(
    *,
    task_type: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.3,
    provider_override: str | None = None,
    model_override: str | None = None,
    json_mode: bool = False,
) -> LlmResult:
    """Client Multi-LLM dinamico: supporta Groq, Gemini e Ollama locale."""
    provider = (provider_override or LLM_PROVIDER).lower()
    if provider not in ALLOWED_MODELS:
        raise ValueError(f"Provider LLM non supportato: {provider}")
    if model_override:
        default_by_provider = {"groq": LLM_MODEL, "gemini": GEMINI_MODEL, "local": LOCAL_LLM_MODEL}
        allowed = ALLOWED_MODELS[provider] | {default_by_provider[provider]}
        if model_override not in allowed:
            raise ValueError(f"Modello LLM non consentito per {provider}.")
    t0 = time.perf_counter()

    if provider == "groq":
        model = model_override or LLM_MODEL
        if not GROQ_API_KEY:
            elapsed = int((time.perf_counter() - t0) * 1000)
            return LlmResult(
                text=(
                    "[Modalità offline/demo: GROQ_API_KEY non configurata nel server] "
                    "Configura GROQ_API_KEY in .env oppure passa a LLM_PROVIDER=local/gemini."
                ),
                provider="fallback",
                model="none",
                latency_ms=elapsed,
            )
        text, p_tok, c_tok = await _call_openai_compatible(
            base_url=GROQ_BASE_URL,
            api_key=GROQ_API_KEY,
            model=model,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=temperature,
            json_mode=json_mode,
        )
    elif provider == "gemini":
        model = model_override or GEMINI_MODEL
        if not GEMINI_API_KEY:
            elapsed = int((time.perf_counter() - t0) * 1000)
            return LlmResult(
                text="[Modalità offline/demo: GEMINI_API_KEY non configurata nel server]",
                provider="fallback",
                model="none",
                latency_ms=elapsed,
            )
        text, p_tok, c_tok = await _call_gemini(
            api_key=GEMINI_API_KEY,
            model=model,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=temperature,
        )
    elif provider == "local":
        model = model_override or LOCAL_LLM_MODEL
        text, p_tok, c_tok = await _call_ollama_native(
            base_url=LOCAL_LLM_BASE_URL,
            model=model,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            temperature=temperature,
            json_mode=json_mode,
        )
    else:
        raise ValueError(f"Provider LLM non supportato: {provider}")

    elapsed = int((time.perf_counter() - t0) * 1000)
    res = LlmResult(
        text=text,
        provider=provider,
        model=model,
        latency_ms=elapsed,
        prompt_tokens=p_tok,
        completion_tokens=c_tok,
    )
    _record_metric(task_type, res)
    return res


def extract_json_object(raw_text: str) -> dict:
    """Estrae il primo oggetto JSON valido da una risposta testuale LLM."""
    cleaned = raw_text.strip()
    if cleaned.startswith("```"):
        cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned, flags=re.IGNORECASE)
        cleaned = re.sub(r"\s*```$", "", cleaned).strip()
    match = re.search(r"\{.*\}", cleaned, flags=re.DOTALL)
    if not match:
        return {}
    try:
        parsed = json.loads(match.group(0))
        return parsed if isinstance(parsed, dict) else {}
    except Exception:
        return {}


def parse_json_draft(raw_text: str, fallback_title: str) -> tuple[str, str]:
    """Estrae {'summary': ..., 'description': ...} dalla risposta JSON dell'LLM."""
    obj = extract_json_object(raw_text)
    if obj:
        summary = str(obj.get("summary", "")).strip()
        description = str(obj.get("description", "")).strip()
        if summary and description:
            return summary, description
    # Ripiega su un risultato minimo e valido quando il modello non restituisce JSON.
    lines = [line.strip() for line in raw_text.splitlines() if line.strip()]
    summary = lines[0][:280] if lines else f"Scheda sintetica di {fallback_title}."
    description = raw_text.strip() or summary
    return summary, description

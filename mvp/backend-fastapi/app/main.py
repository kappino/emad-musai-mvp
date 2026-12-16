"""Punto di ingresso FastAPI. Registra middleware, gestione errori, endpoint vocali e QR, router applicativi e distribuzione della PWA.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import io
import logging
import os
import re
from collections import OrderedDict
from contextlib import asynccontextmanager
from hashlib import sha256
from pathlib import Path
from typing import Literal

import edge_tts
import httpx
import segno
from fastapi import Depends, FastAPI, File, Form, HTTPException, Query, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, RedirectResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from .config import (
    BASE_DIR,
    GEMINI_MODEL,
    GROQ_API_KEY,
    LLM_MODEL,
    LLM_PROVIDER,
    LOCAL_LLM_MODEL,
    PUBLIC_BASE_URL,
)
from .database import init_db
from .deps import enforce_ai_rate_limit
from .routers import artworks, assistant, auth, curator, tours

logger = logging.getLogger("musai.main")

_TTS_VOICES = {
    "it": "it-IT-IsabellaNeural",
    "en": "en-US-AriaNeural",
    "es": "es-ES-ElviraNeural",
    "fr": "fr-FR-DeniseNeural",
}
_tts_cache: OrderedDict[str, bytes] = OrderedDict()
_TTS_CACHE_MAX = 96


class TtsRequest(BaseModel):
    text: str = Field(..., min_length=2, max_length=2200)
    language: Literal["it", "en", "es", "fr"] = "it"


@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db()
    yield


app = FastAPI(title="MusAI Museum Guide API (MANN & Uffizi)", version="1.1.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["ETag"],
)


@app.middleware("http")
async def pwa_no_stale_cache(request: Request, call_next):
    response = await call_next(request)
    p = request.url.path
    if p.startswith("/app/") and (
        p.endswith((".js", ".html", ".json", ".otf", ".ttf", ".wasm"))
        or p == "/app/"
    ):
        response.headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
    return response


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(_: Request, exc: RequestValidationError):
    errors = exc.errors()
    if errors:
        first = errors[0]
        loc = first.get("loc", ())
        field = loc[-1] if loc else "input"
        msg = first.get("msg", "Valore non valido")
        return JSONResponse(status_code=422, content={"detail": f"{field}: {msg}"})
    return JSONResponse(status_code=422, content={"detail": "Dati non validi."})


def _configured_llm_model() -> str | None:
    """Restituisce il modello predefinito del provider realmente selezionato."""
    provider = LLM_PROVIDER.strip().lower()
    return {
        "groq": LLM_MODEL,
        "gemini": GEMINI_MODEL,
        "local": LOCAL_LLM_MODEL,
    }.get(provider)


@app.get("/api/health")
def health():
    return {
        "status": "ok",
        "llm_provider": LLM_PROVIDER,
        "llm_model": _configured_llm_model(),
    }


@app.post("/api/tts")
async def synthesize_speech(
    payload: TtsRequest,
    _: None = Depends(enforce_ai_rate_limit),
):
    """Sintesi vocale neurale (Microsoft Edge Neural Voices) con cache LRU in memoria."""
    clean = re.sub(r"[*_`#]", "", payload.text)
    clean = re.sub(r"\s+", " ", clean).strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Testo vuoto.")

    voice = _TTS_VOICES[payload.language]
    cache_key = sha256(f"{voice}:{clean}".encode("utf-8")).hexdigest()
    cached = _tts_cache.get(cache_key)
    if cached is not None:
        _tts_cache.move_to_end(cache_key)
        return Response(
            content=cached,
            media_type="audio/mpeg",
            headers={"Cache-Control": "public, max-age=86400"},
        )

    try:
        comm = edge_tts.Communicate(clean, voice, rate="+0%")
        buf = bytearray()
        async for chunk in comm.stream():
            if chunk["type"] == "audio":
                buf.extend(chunk["data"])
        audio_bytes = bytes(buf)
        if not audio_bytes:
            raise RuntimeError("Empty audio stream")
    except Exception:
        logger.exception("Errore sintesi vocale /api/tts")
        raise HTTPException(
            status_code=502,
            detail="Sintesi vocale neurale temporaneamente non disponibile.",
        )

    _tts_cache[cache_key] = audio_bytes
    while len(_tts_cache) > _TTS_CACHE_MAX:
        _tts_cache.popitem(last=False)

    return Response(
        content=audio_bytes,
        media_type="audio/mpeg",
        headers={"Cache-Control": "public, max-age=86400"},
    )


_STT_PROMPT = (
    "MANN, Museo Archeologico Nazionale di Napoli, Galleria degli Uffizi, "
    "Ercole Farnese, Toro Farnese, Atlante Farnese, Doriforo, Busto di Caracalla, "
    "Mosaico di Alessandro, Venere Callipigia, Gruppo dei Tirannicidi, "
    "Tondo Doni, Michelangelo, Botticelli, Nascita di Venere, Primavera, "
    "Caravaggio, Leonardo da Vinci, Tiziano, Giotto, Sala, Piano."
)
_STT_MAX_BYTES = 8 * 1024 * 1024


@app.post("/api/stt")
async def transcribe_speech(
    file: UploadFile = File(...),
    language: str = Form("it"),
    _: None = Depends(enforce_ai_rate_limit),
):
    """Trascrizione vocale ad alta precisione tramite Groq Whisper (whisper-large-v3-turbo)."""
    if not GROQ_API_KEY:
        raise HTTPException(
            status_code=503,
            detail="Trascrizione vocale non configurata sul server.",
        )
    audio_bytes = await file.read(_STT_MAX_BYTES + 1)
    if not audio_bytes:
        raise HTTPException(status_code=400, detail="Audio vuoto.")
    if len(audio_bytes) > _STT_MAX_BYTES:
        raise HTTPException(status_code=413, detail="Audio troppo lungo (max 8 MB).")

    lang = language.strip().lower()[:2]
    if lang not in {"it", "en", "es", "fr"}:
        lang = "it"
    filename = file.filename or "audio.webm"
    content_type = file.content_type or "audio/webm"

    try:
        async with httpx.AsyncClient(timeout=20.0) as client:
            resp = await client.post(
                "https://api.groq.com/openai/v1/audio/transcriptions",
                headers={"Authorization": f"Bearer {GROQ_API_KEY}"},
                data={
                    "model": "whisper-large-v3-turbo",
                    "language": lang,
                    "temperature": "0",
                    "prompt": _STT_PROMPT,
                },
                files={"file": (filename, audio_bytes, content_type)},
            )
            resp.raise_for_status()
            text = (resp.json().get("text") or "").strip()
    except Exception:
        logger.exception("Errore trascrizione /api/stt")
        raise HTTPException(
            status_code=502,
            detail="Trascrizione vocale temporaneamente non disponibile.",
        )

    return {"text": text, "language": lang}


def build_qr_target_url(request: Request, museum: str) -> str:
    """Costruisce l'URL di destinazione del QR senza fidarsi di X-Forwarded-Host non verificati."""
    if PUBLIC_BASE_URL:
        return f"{PUBLIC_BASE_URL}/app/?museum={museum}"
    return f"{request.url.scheme}://{request.url.netloc}/app/?museum={museum}"


@app.get("/api/qr.svg")
def qr_svg(
    request: Request,
    museum: str = Query(default="mann", pattern="^(mann|uffizi)$"),
):
    target_url = build_qr_target_url(request, museum)
    qr = segno.make(target_url, error="m")
    buf = io.BytesIO()
    dark = "#9B2B23" if museum == "mann" else "#6E5220"
    qr.save(buf, kind="svg", scale=5, border=2, dark=dark, light="#FFFFFF", xmldecl=False)
    return Response(
        content=buf.getvalue(),
        media_type="image/svg+xml",
        headers={"Cache-Control": "no-store"},
    )


@app.get("/app")
def redirect_app_slash():
    return RedirectResponse(url="/app/", status_code=307)


@app.get("/kiosk")
def redirect_kiosk(museum: str = Query(default="mann", pattern="^(mann|uffizi)$")):
    return RedirectResponse(url=f"/kiosk.html?museum={museum}", status_code=307)


app.include_router(auth.router)
app.include_router(artworks.router)
app.include_router(curator.router)
app.include_router(tours.router)
app.include_router(assistant.router)

_WEB_PWA_DIR = Path(
    os.getenv("WEB_PWA_DIR", str(BASE_DIR.parent / "frontend-flutter" / "build" / "web"))
).resolve()
if _WEB_PWA_DIR.is_dir():
    app.mount("/app", StaticFiles(directory=str(_WEB_PWA_DIR), html=True), name="pwa")

_LANDING_DIR = Path(
    os.getenv("LANDING_DIR", str(BASE_DIR.parent / "landing"))
).resolve()
if _LANDING_DIR.is_dir():
    app.mount("/", StaticFiles(directory=str(_LANDING_DIR), html=True), name="landing")
elif _WEB_PWA_DIR.is_dir():
    app.mount("/", StaticFiles(directory=str(_WEB_PWA_DIR), html=True), name="pwa_root")

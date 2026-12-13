import io
import os
from contextlib import asynccontextmanager
from pathlib import Path

import segno
from fastapi import FastAPI, Query, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, RedirectResponse, Response
from fastapi.staticfiles import StaticFiles

from .config import BASE_DIR, LLM_MODEL, LLM_PROVIDER, PUBLIC_BASE_URL
from .database import init_db
from .routers import artworks, assistant, auth, curator, tours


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
        p.endswith((".js", ".html", ".json")) or p == "/app/"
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


@app.get("/api/health")
def health():
    return {"status": "ok", "llm_provider": LLM_PROVIDER, "llm_model": LLM_MODEL}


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

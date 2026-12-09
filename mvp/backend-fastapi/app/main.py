from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .config import LLM_MODEL, LLM_PROVIDER
from .database import init_db
from .routers import artworks, auth


@asynccontextmanager
async def lifespan(_: FastAPI):
    init_db()
    yield


app = FastAPI(title="MusAI Museum Guide API (MANN Pilot)", version="1.0.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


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


app.include_router(auth.router)
app.include_router(artworks.router)

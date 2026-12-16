"""Configurazione centralizzata del backend. Carica variabili d'ambiente e definisce percorsi, sessioni, provider LLM, endpoint e limiti operativi.

Confini del modulo: le operazioni specifiche restano qui; autenticazione, accesso ai dati
ed elaborazione condivisa sono delegate ai componenti comuni quando disponibili.
"""

import os
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")

DATA_DIR = Path(os.getenv("DATA_DIR", BASE_DIR / "data"))
DB_PATH = Path(os.getenv("DB_PATH", DATA_DIR / "musai.db"))
SQL_DIR = Path(os.getenv("SQL_DIR", BASE_DIR.parent / "sql"))

SESSION_TTL_DAYS = int(os.getenv("SESSION_TTL_DAYS", "7"))

# Configurazione dinamica multi-LLM.
LLM_PROVIDER = os.getenv("LLM_PROVIDER", "groq").strip().lower()
LLM_MODEL = os.getenv("LLM_MODEL", "openai/gpt-oss-20b").strip()
LLM_TIMEOUT_SECONDS = float(os.getenv("LLM_TIMEOUT_SECONDS", "30"))

GROQ_API_KEY = os.getenv("GROQ_API_KEY", "").strip()
GROQ_BASE_URL = os.getenv("GROQ_BASE_URL", "https://api.groq.com/openai/v1").rstrip("/")

GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "").strip()
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-2.5-flash").strip()

LOCAL_LLM_BASE_URL = os.getenv("LOCAL_LLM_BASE_URL", "http://127.0.0.1:11435").rstrip("/")
LOCAL_LLM_TIMEOUT_SECONDS = float(os.getenv("LOCAL_LLM_TIMEOUT_SECONDS", "60"))
LOCAL_LLM_NUM_PREDICT = int(os.getenv("LOCAL_LLM_NUM_PREDICT", "512"))
LOCAL_LLM_MODEL = os.getenv("LOCAL_LLM_MODEL", "qwen3.5:4b-q4_K_M").strip()

CURATOR_DEMO_EMAIL = os.getenv("CURATOR_DEMO_EMAIL", "curatore@mann.it").strip().lower()
CURATOR_DEMO_PASSWORD = os.getenv("CURATOR_DEMO_PASSWORD", "mann2026")
UFFIZI_CURATOR_EMAIL = os.getenv("UFFIZI_CURATOR_EMAIL", "curatore@uffizi.it").strip().lower()
UFFIZI_CURATOR_PASSWORD = os.getenv("UFFIZI_CURATOR_PASSWORD", "uffizi2026")
PUBLIC_BASE_URL = os.getenv("PUBLIC_BASE_URL", "").strip().rstrip("/")
AI_RATE_LIMIT_PER_MIN = int(os.getenv("AI_RATE_LIMIT_PER_MIN", "120"))

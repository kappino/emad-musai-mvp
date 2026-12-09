# MusAI — Guida Museale AI (Pilota MANN Napoli)

Progetto MVP per il corso **Enterprise Mobile Application Development (EMAD)**, Università degli Studi di Salerno (a.a. 2026-2027).  
**Autore:** Crescenzo Esposito

---

## Panoramica del Prodotto
**MusAI** risolve in un unico ecosistema "Zero Hardware" i tre problemi del contesto museale:
1. **Curatore — AI Copilot Catalogo:** da appunti grezzi genera riassunto breve e scheda completa via LLM; gestisce **Sala** e **Stato live** (*Esposta / In prestito / In restauro*).
2. **Visitatore — Opere Focus, Mappa & Guida AI Adattiva:** seleziona le opere che non vuole perdersi, riceve un **percorso ordinato per piano e sala** con mappa schematica del MANN (e alert immediati per opere in prestito/restauro), e dialoga con una guida AI multilingua (`IT/EN/ES/FR`) e adattiva (`Standard / Bambini / Esperto`) ancorata alla scheda ufficiale.
3. **Feedback Loop — Dashboard Dubbi:** ogni domanda dei visitatori viene registrata per opera e sintetizzata con l'AI per i curatori.

---

## Struttura del Repository / Archivio
```text
task4/
├── docs/
│   ├── DEVLOG.md                  # Diario di ricerca, Customer Discovery, ADR e benchmark
│   └── lean_canvas.html           # Sorgente HTML/CSS del Lean Canvas
├── deliverables/
│   ├── CrescenzoEsposito_LeanCanvas.pdf
│   └── CrescenzoEsposito_PitchDeck.pdf
├── mvp/
│   ├── sql/
│   │   ├── schema_sqlite.sql      # Schema SQLite (curators, sessions, artworks, visitor_questions, llm_metrics)
│   │   ├── seed_mann.sql          # 12 opere reali del MANN (Open Data MiC/ICCD + Wikimedia CC)
│   │   └── supabase_setup.sql     # Schema PostgreSQL + Row Level Security (RLS) per Supabase
│   ├── backend-fastapi/           # Back-end A: FastAPI + SQLite + Multi-LLM dinamico (Groq/Gemini/Local)
│   └── frontend-flutter/          # Client Flutter Android (Repository Pattern: FastAPI <-> Supabase)
├── benchmarks/
│   └── run_benchmark.py           # Harness riproducibile per latenza Backend e Multi-LLM
└── screenshots/                   # Screenshot reali dell'app su smartphone Android
```

---

## Avvio rapido (Back-end FastAPI + Multi-LLM)
1. Copia `.env.example` in `.env` e imposta la tua chiave (es. `GROQ_API_KEY`, mai committata in git):
   ```bash
   cd mvp/backend-fastapi
   cp .env.example .env
   ```
2. Avvia in locale:
   ```bash
   uv venv --python 3.12 .venv
   uv pip install --python .venv/bin/python -r requirements.txt
   .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8001 --reload
   ```
   - Swagger UI: `http://localhost:8001/docs`
   - Curatore demo precaricato: `curatore@mann.it` / `mann2026`
   - Cambia provider LLM in `.env` (`LLM_PROVIDER=groq|gemini|local`) senza toccare il codice.

## Avvio Client Flutter (Dual-Backend)
- **Con FastAPI (default, via `adb reverse tcp:8001 tcp:8001`):**
  ```bash
  cd mvp/frontend-flutter
  flutter pub get
  flutter run --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=http://127.0.0.1:8001
  ```
- **Con Supabase + Groq:**
  Esegui `mvp/sql/supabase_setup.sql` + `seed_mann.sql` nello SQL Editor di Supabase, poi:
  ```bash
  flutter run \
    --dart-define=BACKEND=supabase \
    --dart-define=SUPABASE_URL=https://<PROJECT>.supabase.co \
    --dart-define=SUPABASE_ANON_KEY=<ANON_KEY> \
    --dart-define=GROQ_API_KEY=<GROQ_KEY>
  ```

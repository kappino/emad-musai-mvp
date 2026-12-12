# MusAI — Guida Museale AI (Pilota MANN Napoli)

Progetto MVP per il corso **Enterprise Mobile Application Development (EMAD)**, Università degli Studi di Salerno (a.a. 2026-2027).  
**Autore:** Crescenzo Esposito

---

## Panoramica del Prodotto
**MusAI** risolve in un unico ecosistema "Zero Hardware" i tre problemi del contesto museale:
1. **Curatore — AI Copilot Catalogo:** da appunti grezzi genera riassunto breve e scheda completa via LLM; gestisce **Sala** e **Stato live** (*Esposta / In prestito / In restauro*).
2. **Visitatore — Opere Focus, Mappa & Guida AI Adattiva:** seleziona le opere che non vuole perdersi e riceve un **percorso ordinato per piano e sala**. Quando una tappa diventa indisponibile, può sostituirla con un’opera esposta sullo stesso piano. La guida AI risponde in `IT/EN/ES/FR`, con registro `Standard / Bambini / Esperto`, usando la scheda dell’opera.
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
- **Con Supabase + Groq (variante sperimentale per il MANN):**
  Esegui `mvp/sql/supabase_setup.sql` e `mvp/sql/seed_mann_postgres.sql` nello SQL Editor di Supabase, poi:
  ```bash
  flutter run \
    --dart-define=BACKEND=supabase \
    --dart-define=SUPABASE_URL=https://<PROJECT>.supabase.co \
    --dart-define=SUPABASE_ANON_KEY=<ANON_KEY> \
    --dart-define=GROQ_API_KEY=<GROQ_KEY>
  ```

## Demo in aula · Il percorso cambia durante la visita

> **«Sono qui per vedere l’Ercole Farnese. Se oggi non è in sala, come continuo la visita?»**

Mostra la mappa del visitatore e il pannello del curatore in due sessioni del browser. La demo usa FastAPI, il catalogo dimostrativo del MANN e una simulazione di cambio stato.

[Anteprima della mappa dopo il cambio di stato](screenshots/percorso-adattivo.png)

1. **Visitatore.** Cerca *Ercole Farnese* e aggiungilo al percorso. Apri **Mappa** e lascia la pagina visibile.
2. **Curatore.** In un’altra finestra, apri **Curatore → Opere**. Dal menu dell’Ercole Farnese scegli **Segna In restauro**.
3. **Visitatore.** Attendi l’aggiornamento della mappa attiva, che controlla i dati ogni 15 secondi, oppure premi **Aggiorna disponibilità**. La mappa mostra il nuovo stato e propone un’opera esposta sullo stesso piano. Premi **Sostituisci tappa** per aggiornare il percorso e vedere il nuovo pin.
4. **Ripeti.** Prima della prossima demo, rimetti l’Ercole Farnese su **Esposta** e ricrea il percorso del visitatore.

### Avvio della demo web

Da `task4`, genera l’app web per servirla insieme all’API. Il database temporaneo viene inizializzato con i dati inclusi nel progetto.

```bash
(cd mvp/frontend-flutter && flutter build web --base-href /app/ --dart-define=API_BASE_URL=)
cd mvp/backend-fastapi
musai_demo_data="$(mktemp -d)"
DATA_DIR="$musai_demo_data" DB_PATH="$musai_demo_data/musai.db" \
  .venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8001
```

Apri `http://127.0.0.1:8001/app/?tab=map` per il visitatore e `http://127.0.0.1:8001/app/?tab=curator` in un profilo separato per il curatore. Se hai configurato credenziali personalizzate in `.env`, usa quelle. Il cambio di percorso funziona anche senza una chiave LLM.

Per il pitch, puoi dire che la mappa controlla la disponibilità ogni 15 secondi e che FastAPI risponde con `304 Not Modified` e senza corpo quando il catalogo è invariato. Se il numero di visitatori cresce, il server può inviare con SSE il solo evento di cambio stato e ridurre anche il numero di richieste.

### Primo pilota proposto

Con un museo partner, mappa a mano un piano e coinvolgi un curatore nella gestione degli aggiornamenti. Durante il test, misura quanto impiega il visitatore a trovare una tappa valida, quante persone accettano l’alternativa e quali indicazioni chiedono ancora al personale. Per il curatore, misura il tempo fra il cambio di disponibilità e la sua comparsa sulla mappa. I dati servono per decidere se estendere il prodotto agli altri piani.

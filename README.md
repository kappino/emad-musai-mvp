# MusAI — Guida Museale AI Multi-Museo (MANN Napoli & Galleria degli Uffizi)

Progetto MVP per il corso **Enterprise Mobile Application Development (EMAD)**, Università degli Studi di Salerno (a.a. 2026-2027).  
**Autore:** Crescenzo Esposito  
**Istanza live (Proxmox self-hosted):** `https://musai.kappino.me` (Landing + QR Code su `/`, Flutter Web PWA su `/app/`)

---

## Panoramica del Prodotto
**MusAI** è una guida museale **Open Data First** e **Zero Hardware** (niente beacon, distribuzione BYOD via QR Code + APK Android) progettata per due attori:

1. **Curatore Museale (Back-office & Data Flywheel):**
   - **Zero doppio data-entry:** importazione automatica dai cataloghi Open Data esistenti (Wikidata SPARQL / MiC / Wikimedia CC) tramite `mvp/sql/import_museum_opendata.py` — già operativa su **123 opere reali del MANN** e **50 della Galleria degli Uffizi** (**173 totali**).
   - **Bozza automatica schede (`/api/curator/artworks/ai-draft`):** genera riassunto e scheda da appunti grezzi mantenendo la revisione umana.
   - **Stato live opere (`PATCH /api/curator/artworks/{id}/availability`):** segna in 1 tap *Esposta / In prestito / In restauro* e aggiorna i percorsi dei visitatori.
   - **Percorsi tematici combinabili (`/api/tours`):** crea itinerari per collezione, piano o tema che i visitatori possono unire.
   - **Dashboard Dubbi (`/api/curator/doubts` + sintesi):** raccoglie le domande reali poste in sala e sintetizza i temi ricorrenti per migliorare didascalie e segnaletica.
   - **Impostazioni sistema (Admin):** schermata in-app (`Impostazioni sistema`) con pallini di stato live, cambio endpoint backend e switcher runtime dei modelli LLM (`Groq / Local / Gemini`).

2. **Visitatore (Esperienza BYOD in sala):**
   - **Home editoriale & Poster Percorsi:** accesso immediato a percorsi a tempo (`30m / 1h / 2h / Tutto`) e itinerari tematici.
   - **Player Audioguida (`TourPlayerScreen`):** foto opera a tutto schermo, sintesi vocale TTS multilingua (`flutter_tts`), toggle *Leggi testo / Mostra opera*, domande rapide e barra Q&A contestuale (`IT / EN / ES / FR`, registri `Standard / Bambini / Esperto`).
   - **Planimetrie ufficiali interattive & Percorso Adattivo:** mappe ufficiali PDF (MANN Livelli 0–2, Uffizi 2° e 1° Piano) con clustering per sala, ricerca, controllo disponibilità via `ETag / 304 Not Modified` ogni 15 s e sostituzione in 1 tap delle tappe non esposte.
   - **Assistente globale in-app (`/api/assistant/chat`):** chat contestuale con jump diretti su opera e planimetria.

---

## Struttura del Repository
```text
task4/
├── README.md
├── docs/
│   ├── DEVLOG.md                              # Ricerca, Customer Discovery, ADR e cronologia benchmark
│   ├── lean_canvas.html                       # Sorgente HTML/CSS del Lean Canvas
│   └── pitch_deck.html                        # Sorgente HTML/CSS del Pitch Deck (11 slide 16:9)
├── deliverables/
│   ├── CrescenzoEsposito_LeanCanvas.pdf
│   └── CrescenzoEsposito_PitchDeck.pdf
├── mvp/
│   ├── landing/                               # Landing page editoriale su / con QR Code live per museo
│   ├── sql/
│   │   ├── schema_sqlite.sql                  # Schema SQLite (curators, sessions, artworks, visitor_questions, llm_metrics, curated_tours)
│   │   ├── seed_mann.sql                      # 12 capolavori MANN calibrati + metadati ufficiali
│   │   ├── seed_opendata_mann.sql             # 111 opere reali MANN da Wikidata (auto-caricate su clone pulito)
│   │   ├── seed_uffizi.sql                    # 10 capolavori Uffizi calibrati (mappe Ott. 2026)
│   │   ├── seed_opendata_uffizi.sql           # 40 opere reali Uffizi da Wikidata (auto-caricate su clone pulito)
│   │   ├── import_museum_opendata.py          # Importer universale SPARQL Wikidata + Wikimedia CC
│   │   ├── supabase_setup.sql                 # Schema PostgreSQL + RLS con allowlist curatori + GRANT
│   │   └── seed_mann_postgres.sql             # Seed PostgreSQL per Supabase SQL Editor
│   ├── backend-fastapi/                       # Back-end A: FastAPI + SQLite + Multi-LLM + Docker (Proxmox)
│   │   ├── app/                               # main.py, config.py, database.py, llm.py, schemas.py, routers/
│   │   ├── tests/                             # Test automatici availability, multi-museo, ETag 304
│   │   ├── Dockerfile & docker-compose.yml    # Deploy container non-root (--proxy-headers)
│   │   └── .env.example                       # Template variabili ambiente (zero segreti committati)
│   └── frontend-flutter/                      # Client Flutter Android + Web PWA (Repository Pattern)
│       ├── lib/                               # config, models, providers, repositories, screens, services, theme, widgets
│       ├── assets/images/                     # 22 foto CC opere + 5 planimetrie ufficiali MANN/Uffizi
│       ├── web/                               # PWA manifest, splash e deep-linking ?museum=&tab=
│       └── test/                              # Widget & unit test percorso adattivo
├── benchmarks/
│   ├── run_backend_proxmox_vs_supabase.py     # Benchmark 10 scenari: Proxmox HTTPS vs Supabase eu-central-1
│   ├── run_llm_adhoc_benchmark.py             # Benchmark 8 casi ad-hoc: Groq Online vs Qwen3.6 locale (velocità + accuratezza)
│   ├── run_benchmark.py                       # Harness legacy combinato
│   └── results_*.json                         # Output JSON reali misurati
└── screenshots/                               # Screenshot reali dell'applicazione
```

---

## Endpoint Principali (FastAPI)
- `GET /` — Landing page editoriale (`mvp/landing/`)
- `GET /app/` — Flutter Web PWA (supporta `?museum=mann|uffizi` e `?tab=map|curator`)
- `GET /api/health` — Stato backend, provider e modello LLM attivo
- `GET /api/qr.svg?museum=mann|uffizi` — Generazione SVG self-hosted del QR Code verso `/app/?museum=...`
- `GET /api/artworks?museum_id=mann|uffizi&floor=&q=` — Catalogo opere con `ETag` / `304 Not Modified` e `Cache-Control: no-store`
- `GET /api/artworks/{id}` — Dettaglio singola opera
- `POST /api/route` — Calcolo percorso Focus ordinato con verifica disponibilità
- `POST /api/artworks/{id}/ask` — Guida AI multilingua/multi-tono con override opzionale `provider`/`model`
- `GET / POST / DELETE /api/tours` — Gestione percorsi tematici stackabili
- `POST /api/assistant/chat` — Assistente globale in-app con suggerimenti cliccabili
- `POST /api/auth/login`, `GET /api/auth/me`, `POST /api/auth/logout` — Autenticazione curatore (Argon2 + Bearer token)
- `POST/PUT /api/curator/artworks`, `PATCH /api/curator/artworks/{id}/availability` — Gestione catalogo e stato live
- `POST /api/curator/artworks/ai-draft`, `GET /api/curator/doubts`, `POST /api/curator/artworks/{id}/doubts-summary` — Strumenti editoriali e analisi dubbi

---

## Avvio Rapido

### 1. Back-end FastAPI (Locale o Docker su Proxmox)
```bash
cd mvp/backend-fastapi
cp .env.example .env   # imposta GROQ_API_KEY (file ignorato da git)
```
**In locale:**
```bash
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python -r requirements.txt
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8001 --reload
```
**Via Docker (es. Proxmox LXC + Cloudflare Tunnel):**
```bash
mkdir -p web
docker compose up -d --build
```
- Swagger UI: `http://localhost:8001/docs`
- Curatore locale (configurabile via `CURATOR_DEMO_EMAIL` / `CURATOR_DEMO_PASSWORD` in `.env`; sull'istanza live usare una password dedicata).
- **Sicurezza:** chiavi LLM solo lato server (`x-goog-api-key` in header per Gemini), risposte 502 sanitizzate, allowlist modelli e override `provider`/`model` riservato ai curatori autenticati, `/api/metrics/summary` autenticato, rate limit per IP (`30 req/min` AI, `10 req/min` login; header proxy accettati solo da loopback/rete privata).
- **Build Web per Docker:** se nell'archivio di consegna `mvp/web-pwa/` è omesso per ridurre la dimensione, rigeneralo prima del `docker compose up --build` con:
  ```bash
  (cd mvp/frontend-flutter && flutter build web --release --base-href /app/ --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=)
  cp -r mvp/frontend-flutter/build/web mvp/web-pwa
  ```

### 2. Client Flutter (Android APK & Web PWA)
- **Android APK puntato al server Proxmox (default):**
  ```bash
  cd mvp/frontend-flutter
  flutter pub get
  flutter build apk --release --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=https://musai.kappino.me
  ```
- **Web PWA montata su `/app/` (same-origin):**
  ```bash
  flutter build web --release --base-href /app/ --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=
  ```
- **Variante Supabase BaaS (sperimentale MANN):**
  Esegui `mvp/sql/supabase_setup.sql` (include allowlist `curator_emails` per RLS) e `mvp/sql/seed_mann_postgres.sql` nello SQL Editor di Supabase. *Nota di sicurezza:* in questa variante sperimentale la chiave Groq è passata lato client; in produzione va spostata in una **Supabase Edge Function**.
  ```bash
  flutter run \
    --dart-define=BACKEND=supabase \
    --dart-define=SUPABASE_URL=https://<PROJECT>.supabase.co \
    --dart-define=SUPABASE_ANON_KEY=<PUBLISHABLE_KEY> \
    --dart-define=GROQ_API_KEY=<GROQ_KEY>
  ```

---

## Benchmark Reali Misurati (2026-12-13)

### 1. Backend (misura da singolo punto di rete): FastAPI su Proxmox (`https://musai.kappino.me`) vs Supabase (`eu-central-1`)
Misurati con `benchmarks/run_backend_proxmox_vs_supabase.py` (`N=30` warm keep-alive, `N=10` cold TCP+TLS, `0` errori su 260 richieste, file `benchmarks/results_proxmox_vs_supabase.json`). I cataloghi completi hanno dimensione diversa (`123` opere su Proxmox vs `12` su Supabase); il confronto a parità di payload (`~1 KB`) è riportato nelle righe **Singola opera 1:1** e **Cold Start TLS**:

| Scenario | Elementi | Payload | **p50** | **p95** | **p99** |
|---|---:|---:|---:|---:|---:|
| **FastAPI Proxmox — Catalogo MANN completo** | 123 | 90,7 KB | **102,1 ms** | **127,8 ms** | **135,7 ms** |
| **FastAPI Proxmox — Polling `ETag 304 Not Modified`** | 0 | **0 B** | **66,8 ms** | **87,6 ms** | **97,2 ms** |
| **Supabase `eu-central-1` — Catalogo MANN** | 12 | 11,2 KB | 120,5 ms | 167,5 ms | 180,8 ms |
| **FastAPI Proxmox — Singola opera (`MANN-6001`, 1:1)** | 1 | 1,04 KB | **71,6 ms** | **89,9 ms** | **92,6 ms** |
| **Supabase `eu-central-1` — Singola opera (`MANN-6001`, 1:1)** | 1 | 1,01 KB | 73,9 ms | 92,6 ms | 153,5 ms |
| **FastAPI Proxmox — Cold Start TCP+TLS (`N=10`)** | 1 | 1,04 KB | **153,2 ms** | **165,1 ms** | **165,6 ms** |
| **Supabase `eu-central-1` — Cold Start TCP+TLS (`N=10`)** | 1 | 1,01 KB | 177,3 ms | 247,1 ms | 247,3 ms |

### 2. Smoke Test Multi-LLM Ad-Hoc (8 casi museali MANN + Uffizi): Groq Online vs Locale (`Qwen3.6-35B-A3B` su RTX 5070 Ti)
Smoke test di qualità e latenza (`benchmarks/run_llm_adhoc_benchmark.py` → `benchmarks/results_llm_adhoc.json`) su 8 casi rappresentativi (attribuzione fattuale, prestito `on_loan`, contesto storico, registro `kids`, inglese `EN`, trappola parcheggio/Wi-Fi, bozza JSON curatore — `0` allucinazioni osservate su questi 8 casi):

| Provider / Modello | **p50** | **avg** | **p95** | **Accuratezza (rubrica / umana)** | Costo API / Privacy |
|---|---:|---:|---:|---:|---|
| **Groq · `qwen/qwen3.8-27b`** | **589,4 ms** | 703,6 ms | **1160,1 ms** | 30/31 (31/31 umana · 0 allucinazioni) | Cloud Groq (basso) |
| **Groq · `openai/gpt-oss-20b`** | 869,6 ms | 1017,9 ms | 1543,6 ms | **31/31 (100%)** | Cloud Groq (default) |
| **Groq · `openai/gpt-oss-120b`** | 1076,8 ms | 1093,8 ms | 1533,9 ms | **31/31 (100%)** | Cloud Groq (flagship) |
| **Locale · `qwen3.6-35b-a3b`** | 3348,0 ms | 3609,9 ms | 4512,9 ms | **31/31 (100%)** | **€0 API · 100% GDPR on-premise** |

---

## Test Automatici & Crediti
- **Backend FastAPI (`6/6 OK`):**
  ```bash
  cd mvp/backend-fastapi && .venv/bin/python -m unittest discover -s tests -v
  ```
- **Frontend Flutter (`2/2 OK` + `0` errori analyzer):**
  ```bash
  cd mvp/frontend-flutter && flutter analyze --no-fatal-infos && flutter test
  ```
- **Crediti & Licenze:** vedi [CREDITS.md](CREDITS.md) per l'attribuzione puntuale (autore, licenza e link sorgente) di tutte le fotografie **Wikimedia Commons** e dei metadati Open Data Wikidata (`Q637248`, `Q51252`), oltre alle planimetrie ufficiali di **MANN Napoli** e **Gallerie degli Uffizi**.

---

## Demo in aula · Il percorso cambia durante la visita

> **«Sono qui per vedere l’Ercole Farnese. Se oggi non è in sala, come continuo la visita?»**

[Anteprima della mappa dopo il cambio di stato](screenshots/percorso-adattivo.png)

1. **Visitatore.** Apri `https://musai.kappino.me/app/?tab=map` (o l'app Android), cerca *Ercole Farnese* e aggiungilo al percorso.
2. **Curatore.** In un’altra finestra apri `https://musai.kappino.me/app/?tab=curator` (accedi con le credenziali del curatore configurate su `.env`), vai su **Opere** e segna *Ercole Farnese* **In restauro**.
3. **Visitatore.** Entro 15 secondi (con polling leggero `304 Not Modified` quando nulla cambia) o premendo **Aggiorna disponibilità**, la mappa segnala lo stato e propone un’opera esposta sullo stesso piano: un tap su **Sostituisci tappa** aggiorna il percorso.
4. **Ripeti.** Rimetti *Ercole Farnese* su **Esposta** al termine della demo.

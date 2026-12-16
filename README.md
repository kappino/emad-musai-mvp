# MusAI — Guida Museale AI Multi-Museo

[![Live Demo](https://img.shields.io/badge/Live-musai.kappino.me-9B2B23?style=flat-square)](https://musai.kappino.me)
[![Backend](https://img.shields.io/badge/FastAPI-Python%203.12-009688?style=flat-square)](mvp/backend-fastapi)
[![Client](https://img.shields.io/badge/Flutter-Android%20%2B%20Web%20PWA-02569B?style=flat-square)](mvp/frontend-flutter)
[![Tests](https://img.shields.io/badge/Tests-33%20Backend%20%7C%2057%20Flutter-2E7D32?style=flat-square)](#test-automatici)

Guida museale **Open Data First** e **Zero Hardware** (BYOD via QR Code, Web PWA e APK Android), sviluppata come MVP per il corso **Enterprise Mobile Application Development (EMAD)** — Università degli Studi di Salerno (a.a. 2026–2027).

**Autore indicato nei materiali disponibili:** Crescenzo Esposito · **Demo tecnica multi-museo:** cataloghi avviati da Wikidata SPARQL e contenuti curati, con circa **150 schede MANN** e circa **50 Uffizi** (quantità indicative, dipendenti dai dati disponibili e dagli aggiornamenti). Il tour MANN E.LIS.A. *Benvenuto al MANN · Giro Completo* comprende **43 tappe**. Non si tratta di pilot istituzionali svolti con i due musei.  
**Istanza live (Proxmox self-hosted):** [`https://musai.kappino.me`](https://musai.kappino.me) (`/` Landing · `/kiosk.html?museum=mann|uffizi` Totem QR · `/app/` Web PWA · `/api/*` REST API)
**Documenti EMAD:** [Lean Canvas HTML](docs/lean_canvas.html) · [Pitch Deck HTML](docs/pitch_deck.html) · PDF in `deliverables/`. La landing pubblica le versioni HTML e PDF in `/documents/`; il workflow rigenera e verifica i PDF a ogni aggiornamento su `main`.  
**Pacchetto finale:** [`CrescenzoEsposito_MVP.zip`](deliverables/CrescenzoEsposito_MVP.zip), rigenerato dal workflow di consegna.

---

## Indice
- [Funzionalità Principali](#funzionalità-principali)
- [Architettura & Struttura del Repository](#architettura--struttura-del-repository)
- [API Principali](#api-principali)
- [Avvio Rapido (Locale & Docker)](#avvio-rapido-locale--docker)
- [Sicurezza](#sicurezza)
- [Benchmark Reali (Proxmox vs Supabase · Multi-LLM)](#benchmark-reali-proxmox-vs-supabase--multi-llm)
- [Test Automatici](#test-automatici)
- [Demo in Aula (Percorso Adattivo)](#demo-in-aula-percorso-adattivo)
- [Crediti & Licenze](#crediti--licenze)

---

## Funzionalità Principali

### Visitatore (Esperienza in sala BYOD)
- **Percorsi a tempo e tematici:** giri circolari ottimizzati per piano (`30m / 1h / 2h / Tutto`) e itinerari tematici combinabili.
- **Player Audioguida & Q&A AI:** foto opera, sintesi vocale multilingua (`flutter_tts`), domande rapide e chat AI ancorata alla scheda ufficiale (`IT / EN / ES / FR`, registri `Standard / Bambini / Esperto`) con rendering Markdown.
- **Planimetrie ufficiali & Percorso Adattivo:** mappe interattive (MANN Livelli 0–2, Uffizi 1° e 2° Piano) con clustering per sala, auto-focus sul pin selezionato, controllo stato opere via `ETag / 304 Not Modified` ogni 15 s e sostituzione in 1 tap se un'opera è in restauro o in prestito.
- **Assistente globale in-app:** chat contestuale su tutto il catalogo con jump diretti su opera e planimetria.

### Curatore Museale (Back-office & Data Flywheel)
- **Import iniziale Open Data:** cataloghi demo iniziali per circa 170 schede complessive, caricati tramite i seed del progetto e derivati da Wikidata SPARQL (`Q637248`, `Q51252`) con immagini da Wikimedia Commons dove disponibili. Il curatore verifica e completa i contenuti; non è una sincronizzazione bidirezionale con i database privati dei musei.
- **Stato Live & Creatore Percorsi:** aggiorna in 1 tap *Esposta / In prestito / In restauro* e pubblica percorsi tematici combinabili.
- **AI Copilot Schede:** genera bozze e riassunti da appunti grezzi o metadati Open Data con anteprima Markdown e revisione umana.
- **Dashboard Dubbi:** aggrega le domande raccolte durante le visite e prepara una sintesi AI dei temi ricorrenti; il curatore valuta e approva eventuali integrazioni nelle schede.
- **Impostazioni sistema (Admin):** controllo stato/latenza backend e override runtime del modello LLM (`Groq / Gemini / Local`).

---

## Architettura & Struttura del Repository

```text
.
├── README.md
├── CREDITS.md                                  # Attribuzioni puntuali Wikimedia Commons (173 opere)
├── docs/
│   ├── DEVLOG.md                               # Ricerca, Customer Discovery, ADR e cronologia benchmark
│   ├── BACKEND_ARCHITECTURE.md                 # Moduli FastAPI, responsabilità e regole di contribuzione
│   ├── lean_canvas.html                        # Sorgente HTML/CSS del Lean Canvas
│   └── pitch_deck.html                         # Sorgente HTML/CSS del Pitch Deck (10 slide 16:9)
├── deliverables/
│   ├── CrescenzoEsposito_LeanCanvas.pdf
│   ├── CrescenzoEsposito_PitchDeck.pdf
│   └── CrescenzoEsposito_MVP.zip                 # Pacchetto finale verificato
├── mvp/
│   ├── landing/                                # Landing page (/) e Totem Reception QR (/kiosk)
│   ├── sql/
│   │   ├── schema_sqlite.sql                   # Schema SQLite (WAL)
│   │   ├── seed_mann.sql / seed_opendata_mann.sql       # 12 + 111 opere reali MANN
│   │   ├── seed_uffizi.sql / seed_opendata_uffizi.sql   # 10 + 40 opere reali Uffizi
│   │   ├── import_museum_opendata.py           # Importer universale SPARQL Wikidata + Wikimedia
│   │   ├── supabase_setup.sql                  # Schema PostgreSQL + RLS (allowlist curatori) per benchmark
│   │   └── seed_mann_postgres.sql              # Seed PostgreSQL per variante Supabase
│   ├── backend-fastapi/                        # REST API FastAPI + SQLite + Multi-LLM + Docker
│   │   ├── app/
│   │   │   ├── main.py, config.py, database.py, deps.py, llm.py, schemas.py, security.py
│   │   │   └── routers/                        # API per capability; curator.py compone i moduli curator_*
│   │   ├── tests/                              # Suite unittest (33 test automatici)
│   │   ├── Dockerfile & docker-compose.yml     # Container non-root + proxy allowlist
│   │   └── .env.example
│   ├── web-pwa/                               # Build Flutter Web servita su /app/
│   └── frontend-flutter/                       # Client Flutter (Android APK + Web PWA)
│       ├── lib/
│       │   ├── config/, models/, providers/, repositories/, services/, theme/
│       │   ├── screens/                        # home, catalog, map, player, detail, curator, editor, admin
│       │   └── widgets/                        # cards, map widgets/sheets, assistant, markdown, photo
│       ├── assets/images/                      # Foto CC opere + 5 planimetrie ufficiali
│       └── test/                               # Unit & widget test percorso adattivo
├── benchmarks/
│   ├── run_backend_proxmox_vs_supabase.py      # Benchmark HTTPS: Proxmox vs Supabase eu-central-1
│   ├── run_llm_adhoc_benchmark.py              # Smoke test ad-hoc: Groq Cloud vs Qwen3.6 locale
│   └── results_*.json                          # Dati reali misurati
└── screenshots/                                # 13 screenshot reali (visitatore, AI, mappa, curatore, kiosk)
```

---

## API Principali

| Metodo & Path | Auth | Descrizione |
|---|---|---|
| `GET /api/health` | Pubblica | Stato backend, provider e modello LLM attivo |
| `GET /api/qr.svg?museum=mann\|uffizi` | Pubblica | QR Code SVG self-hosted (usa `PUBLIC_BASE_URL`) |
| `GET /api/artworks?museum_id=&floor=&q=` | Pubblica | Catalogo opere con `ETag` / `304 Not Modified` |
| `GET /api/artworks/{id}` | Pubblica | Dettaglio singola opera |
| `POST /api/route` | Pubblica | Calcolo percorso Focus ordinato con controllo disponibilità |
| `POST /api/artworks/{id}/ask` | Pubblica (rate-limited) | Q&A AI multilingua/multi-tono ancorato alla scheda |
| `POST /api/artworks/{id}/narrate` | Pubblica (rate-limited) | Narrazione guidata AI con transizione alla tappa successiva |
| `POST /api/tts` | Pubblica (rate-limited) | Sintesi vocale neurale MP3 (`edge-tts`, uso demo/MVP) con cache LRU |
| `POST /api/stt` | Pubblica (rate-limited) | Trascrizione vocale ad alta precisione via Groq Whisper (`whisper-large-v3-turbo`) |
| `POST /api/assistant/chat` | Pubblica (rate-limited) | Assistente globale in-app con pre-filtro su tutto il catalogo |
| `GET / POST / DELETE /api/tours` | `GET` pubb. / write curatore | Gestione percorsi tematici stackabili |
| `POST /api/auth/login\|logout`, `GET /api/auth/me` | Bearer (login rate-limited) | Autenticazione curatore (Argon2 + SHA-256 session token) |
| `POST/PUT /api/curator/artworks`, `PATCH .../availability` | Curatore | CRUD catalogo e stato live (*Esposta / In prestito / In restauro*) |
| `POST /api/curator/artworks/ai-draft` | Curatore | Bozza AI scheda da appunti o metadati Open Data |
| `GET /api/curator/doubts`, `GET /api/curator/report`, `POST .../doubts-summary` | Curatore | Dashboard dubbi & lacune schede, report Direzione e sintesi AI |
| `POST /api/tours/custom-plan` | Pubblica (rate-limited) | Percorso su misura da richiesta vocale/testuale tra opere esposte |
| `GET /api/metrics/summary` | Curatore | Statistiche aggregate latenza/token LLM |

---

## Avvio Rapido (Locale & Docker)

### 1. Back-end FastAPI
```bash
cd mvp/backend-fastapi
cp .env.example .env
# Configura le chiavi del provider cloud eventualmente usato; cambia le password SOLO-DEMO e imposta PUBLIC_BASE_URL per il deploy
```

**Locale (sviluppo):**

Il provider LLM può essere configurato in `.env`. Per usare un endpoint Ollama raggiungibile dal backend:

```env
LLM_PROVIDER=local
LOCAL_LLM_BASE_URL=http://ollama-host:11435
LOCAL_LLM_MODEL=qwen3.5:4b-q4_K_M
LOCAL_LLM_TIMEOUT_SECONDS=120
LOCAL_LLM_NUM_PREDICT=256
```

`ollama-host` è il nome/IP raggiungibile dal container FastAPI: `127.0.0.1` dentro il container identifica il container stesso, non automaticamente l'host Proxmox.
```bash
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python -r requirements.txt
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8001 --reload
```

**Docker (es. Proxmox LXC + Cloudflare Tunnel):**
```bash
# Rigenera la Web PWA dopo ogni modifica a lib/ (il workflow di consegna aggiorna anche mvp/web-pwa):
(cd mvp/frontend-flutter && flutter build web --release --base-href /app/ --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=)
rm -rf mvp/web-pwa && cp -r mvp/frontend-flutter/build/web mvp/web-pwa

cd mvp/backend-fastapi
docker compose up -d --build
```
- Documentazione OpenAPI: `http://localhost:8001/docs`
- Al primo avvio il database SQLite carica automaticamente i seed iniziali dei cataloghi MANN e Uffizi (circa 170 record complessivi).

### 2. Client Flutter (Android APK & Web PWA)
```bash
cd mvp/frontend-flutter
flutter pub get

# Android APK puntato al server self-hosted (default):
flutter build apk --release --dart-define=API_BASE_URL=https://musai.kappino.me

# Web PWA same-origin servita su /app/:
flutter build web --release --base-href /app/ --dart-define=API_BASE_URL=
```

**Backend runtime del pilota:** FastAPI + SQLite (WAL). Il client Flutter istanzia direttamente `FastApiMuseumRepository` in `mvp/frontend-flutter/lib/main.dart`; non usa un client Supabase. Il deployment di test attuale usa `LLM_PROVIDER=local` con Qwen 3.5 4B via Ollama su endpoint di rete privato; Groq e Gemini restano provider cloud configurabili. Il benchmark storico Qwen 3.6 riportato sotto è una prova separata su hardware e modello differenti.

*Nota:* Supabase/PostgreSQL è una variante alternativa documentata e misurata nel benchmark, non il database dell'istanza attiva. Gli script SQL della variante restano disponibili in [`mvp/sql/supabase_setup.sql`](mvp/sql/supabase_setup.sql) e [`mvp/sql/seed_mann_postgres.sql`](mvp/sql/seed_mann_postgres.sql).

---

## Sicurezza

- **Segreti lato server:** chiavi LLM (`GROQ_API_KEY`, `GEMINI_API_KEY`) mai esposte al client; chiave Gemini inviata in header `x-goog-api-key` (non in query string) e risposte `502` sanitizzate.
- **Controllo modelli & anti-abuso:** allowlist modelli strettamente scoped per singolo provider; override `provider`/`model` riservato ai curatori autenticati; rate limit per IP configurabile via `AI_RATE_LIMIT_PER_MIN` (default `120 req/min` per supportare demo su Wi-Fi condiviso) e `10 req/min` su login.
- **Isolamento multi-tenant curatori:** ogni curatore (`curatore@mann.it`, `curatore@uffizi.it`) è vincolato al proprio `museum_id`; qualsiasi lettura dubbi o modifica verso un altro museo riceve `403 Forbidden`.
- **Nota privacy / voce (MVP):** il backend è self-hosted, ma la pipeline AI non è interamente locale. L'audio registrato viene inoltrato a Groq Whisper per STT; prompt e contesto catalografico vengono inviati al provider LLM configurato (Groq/Gemini oppure endpoint Ollama quando si sceglie `local`); il testo da pronunciare viene inviato al servizio Microsoft Edge online tramite `edge-tts` (non è una risorsa Azure Speech dedicata). Groq dichiara che le richieste di inferenza non sono conservate di default; può tuttavia registrare input/output per affidabilità o monitoraggio degli abusi, con conservazione fino a 30 giorni, salvo ZDR o accordi differenti. La modalità Ollama riguarda solo l'inferenza LLM: STT e TTS restano servizi esterni. Prima di un uso B2B/PA vanno verificati ruoli privacy, base giuridica, informativa, DPA, trasferimenti, retention e configurazione effettiva dei provider; il deployment self-hosted non costituisce da solo una garanzia di conformità GDPR. Riferimenti: [Groq Trust Center](https://trust.groq.com/faq) · [edge-tts](https://pypi.org/project/edge-tts).
- **Proxy & Host Header:** Uvicorn accetta header inoltrati solo da loopback e reti private RFC1918 (`127.0.0.1, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16`); `/api/qr.svg` utilizza `PUBLIC_BASE_URL` per prevenire Host Header Injection.
- **Database & Auth:** password hashate con Argon2, token sessione hashati SHA-256 con scadenza, `/api/metrics/summary` protetto da autenticazione curatore. In `supabase_setup.sql`, RLS con tabella allowlist `public.curator_emails` e policy `curator_emails_self_read`.

---

## Benchmark Reali (Proxmox vs Supabase · Multi-LLM)

### Backend HTTPS (misura da singolo punto di rete · 2026-12-13)
Script: [`benchmarks/run_backend_proxmox_vs_supabase.py`](benchmarks/run_backend_proxmox_vs_supabase.py) (`N=30` warm keep-alive, `N=10` cold TCP+TLS, `0` errori su 260 richieste). I conteggi dei cataloghi nella tabella si riferiscono allo snapshot usato nel benchmark (non alla consistenza live corrente); il confronto a parità di payload (`~1 KB`) è riportato nelle righe **1:1**:

| Scenario | Elementi | Payload | **p50** | **p95** | **p99** |
|---|---:|---:|---:|---:|---:|
| **FastAPI Proxmox — Catalogo MANN** | 123 | 90,7 KB | **102,1 ms** | **127,8 ms** | **135,7 ms** |
| **FastAPI Proxmox — Polling `ETag 304`** | 0 | **0 B** | **66,8 ms** | **87,6 ms** | **97,2 ms** |
| **Supabase `eu-central-1` — Catalogo MANN** | 12 | 11,2 KB | 120,5 ms | 167,5 ms | 180,8 ms |
| **FastAPI Proxmox — Singola opera (1:1)** | 1 | 1,04 KB | **71,6 ms** | **89,9 ms** | **92,6 ms** |
| **Supabase `eu-central-1` — Singola opera (1:1)** | 1 | 1,01 KB | 73,9 ms | 92,6 ms | 153,5 ms |
| **FastAPI Proxmox — Cold Start TLS (`N=10`)** | 1 | 1,04 KB | **153,2 ms** | **165,1 ms** | **165,6 ms** |
| **Supabase `eu-central-1` — Cold Start TLS (`N=10`)** | 1 | 1,01 KB | 177,3 ms | 247,1 ms | 247,3 ms |

### Smoke Test Multi-LLM Ad-Hoc (8 casi MANN + Uffizi · 31 check)
Script: [`benchmarks/run_llm_adhoc_benchmark.py`](benchmarks/run_llm_adhoc_benchmark.py) (attribuzione fattuale, prestito `on_loan`, registro `kids`, inglese `EN`, trappola parcheggio/Wi-Fi, bozza JSON curatore — `0` allucinazioni osservate sugli 8 casi):

| Provider / Modello | **p50** | **avg** | **p95** | **Accuratezza (rubrica / umana)** | Profilo |
|---|---:|---:|---:|---:|---|
| **Groq · `qwen/qwen3.8-27b`** | **589,4 ms** | 703,6 ms | **1160,1 ms** | 30/31 (31/31 umana) | Cloud rapido |
| **Groq · `openai/gpt-oss-20b`** | 869,6 ms | 1017,9 ms | 1543,6 ms | **31/31 (100%)** | Cloud default |
| **Groq · `openai/gpt-oss-120b`** | 1076,8 ms | 1093,8 ms | 1533,9 ms | **31/31 (100%)** | Cloud flagship |
| **Locale · `qwen3.6-35b-a3b`** | 3348,0 ms | 3609,9 ms | 4512,9 ms | **31/31 (100%)** | **€0 API · sola inferenza LLM locale (non è una certificazione GDPR)** |

---

## Test Automatici

```bash
# Backend FastAPI (33 test: seed guida MANN 43 tappe, trascrizioni E.LIS.A., SSRF proxy, isolamento 403, grounding AI, tour vocali, ETag 304, allowlist e gestione errori)
cd mvp/backend-fastapi && .venv/bin/python -m unittest discover -s tests -v

# Frontend Flutter (analyzer + 57 test unit/widget: catalogo, dashboard, guida ufficiale, percorsi, mappa e player)
cd mvp/frontend-flutter && flutter analyze --no-fatal-infos && flutter test
```

---

## Demo in Aula (Percorso Adattivo)

> **«Sono qui per vedere l'Ercole Farnese. Se oggi non è in sala, come continuo la visita?»**

1. **Visitatore:** apri `https://musai.kappino.me/app/?tab=map` (o l'app Android), cerca *Ercole Farnese* e aggiungilo al percorso.
2. **Curatore:** in un'altra finestra apri `https://musai.kappino.me/app/?tab=curator` (accedi con le credenziali configurate nel `.env` del server), vai su **Opere** e segna *Ercole Farnese* **In restauro**.
3. **Visitatore:** entro 15 secondi (polling leggero `304 Not Modified` quando nulla cambia) o premendo **Aggiorna disponibilità**, la mappa segnala lo stato e propone un'opera alternativa sullo stesso piano: un tap su **Sostituisci tappa** aggiorna il percorso.
4. **Ripristino:** rimetti *Ercole Farnese* su **Esposta** al termine della demo.

Vedi gli screenshot reali in [`screenshots/`](screenshots/): home multi-museo, player audioguida AI, percorso adattivo, dashboard curatore, dashboard dubbi e totem QR reception.

---

## Crediti & Licenze

- **Fotografie delle opere:** tutte le attribuzioni puntuali (autore, licenza CC BY-SA / Pubblico Dominio e link alla pagina sorgente Wikimedia Commons) sono elencate in [**`CREDITS.md`**](CREDITS.md).
- **Metadati Open Data:** [Wikidata](https://www.wikidata.org) (`CC0 1.0`).
- **Planimetrie ufficiali:** mappe pubbliche visitatori di **MANN Napoli** e **Gallerie degli Uffizi**, usate a scopo didattico/dimostrativo.

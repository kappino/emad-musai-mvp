# Research & Startup DevLog — Task 4: AI Museum Guide (MANN Pilot)

> **Stato verificato al 15/12/2026:** il deployment di test usa FastAPI + SQLite e provider `local` via Ollama (`qwen3.5:4b-q4_K_M`) su endpoint privato raggiungibile dal backend. La modalità locale riguarda l'inferenza LLM soltanto: STT usa Groq Whisper e TTS usa il servizio Microsoft Edge online tramite `edge-tts`. Groq e Gemini restano provider cloud configurabili. Ultima CI completa disponibile su `main` prima di questa revisione: **33 test backend e 57 test Flutter**, run [#49655657701](https://github.com/kappino/emad-musai-mvp/actions/runs/49655657701). I conteggi nelle voci storiche descrivono le esecuzioni del rispettivo momento e non la suite attuale. Groq dichiara che le richieste di inferenza non sono conservate di default; i log temporanei di affidabilità/abuso possono includere input/output ed essere conservati fino a 30 giorni, salvo ZDR o accordi differenti.

> Diario vivo di ricerca, product discovery, decisioni architetturali (ADR) e benchmark comparativi (**FastAPI self-hosted vs Supabase** e **Groq vs Gemini vs Local LLM**). Pensato sia come documentazione di progetto sia come base per un futuro articolo tecnico/blog.

---

## 1. Brainstorming & Vincoli di Partenza

### Vincoli fissi dal Lean Canvas del corso (EMAD)
- **Problema (immutabile):**
  1. *Catalogo delle opere oneroso da curare:* scrivere e aggiornare schede e riassunti richiede molto tempo ai curatori.
  2. *Contenuti statici per i visitatori:* schede, audioguide e cartellini sono uguali per tutti e non rispondono a domande specifiche.
  3. *Assistenza umana limitata:* sale affollate e barriere linguistiche impediscono al personale di rispondere a tutti; i curatori non scoprono quali dubbi emergano.
- **Vincoli tecnologici in Struttura dei Costi:**
  - Front-end **Flutter** + Back-end (es. **Supabase**).
  - Chiamate API a **Large Language Models** (es. **Groq**).

### Evoluzione dell'idea (dal brainstorming al modello B2B2C "Zero Hardware")
- **Tensione iniziale emersa:**
  - Da un lato l'idea di uno strumento universale B2C (es. *Meta Ray-Ban Glasses*) indipendente dal museo.
  - Dall'altro i vincoli del Canvas (che includono esplicitamente i **curatori**) e i limiti reali di mercato/tecnici: Meta Glasses non offrono un SDK camera aperto per Flutter, costano ~350€/paio e molti musei vietano foto/video; i beacon BLE aggiungono costi hardware/manutenzione e non distinguono singole opere vicine.
- **Sintesi vincente (Zero Hardware + Loop Curatore ↔ Visitatore):**
  - Nessun hardware fisico obbligatorio nel museo (niente beacon, niente QR obbligatori).
  - **Visitatore:** sceglie le *opere focus*, vede lo stato live (*Esposta / In prestito*), ottiene un **percorso ordinato per piano e sala con mappa schematica**, e chatta con una **Guida AI multilingua/adattiva** (*Standard / Bambini / Esperto*) ancorata alla scheda ufficiale.
  - **Curatore:** usa un **AI Copilot** per generare/aggiornare schede e riassunti in 1 clic, aggiorna sala/stato live e consulta la **Dashboard dei Dubbi** (con sintesi AI delle domande emerse in sala).

---

## 2. Customer Discovery (Evidenze Reali — `L10`)

### Esperienza diretta #1 (Van Gogh Museum, Amsterdam)
- **Pain rilevato:** andare in un museo per vedere un'opera specifica e scoprire solo sul posto che è temporaneamente in prestito altrove, oppure perdersi in sale labirintiche senza sapere dove trovarla.

### Intervista qualitativa #2 (Visitatrice museale indipendente — 2026-12-09)
- **Contesto:** prima visita in autonomia agli Uffizi nella prima domenica gratuita del mese (sale molto affollate).
- **Citazioni chiave raccolte:**
  - *"Mappa con percorso consigliato... oppure voglio andare a vedere una specifica opera."*
  - *"Cercavo nello specifico un'opera di Michelangelo... era la prima domenica del mese, c'era un bel po' di gente... avrei proprio voluto una cosa che mi dicesse: qui c'è quest'opera."*
  - *"Penso che descrizioni approfondite non si possono poi tanto fare gratis, perché ovviamente poi c'è la guida che si paga."*
- **Impatto diretto sul prodotto e sul Business Model:**
  1. Valida la feature **Opere Focus → Mappa & Percorso per sala** + **Stato live Esposta/In prestito**.
  2. Valida il Problema #3 (*sale affollate*).
  3. Valida la disponibilità a pagare nel modello B2B2C (SaaS al museo e/o micro-pass da 2,99€ vs 6–8€ delle audioguide tradizionali).

---

## 3. Ricerca di Mercato & Analisi Competitiva

### Dati di mercato verificabili (Italia)
- **ISTAT (Censimento Musei 2025):** **4.677 istituti** aperti al pubblico; **140,8 milioni di visitatori/anno**.
- **Segmento Early Adopter:** ~**45–47%** degli istituti (**> 2.100 musei**) sono **musei civici/locali** gestiti da Comuni o piccoli enti, con budget e staff ridotti.
- **Ministero della Cultura (MiC 2024):** **60,8 milioni di ingressi** e **382 milioni €** di incassi nei soli luoghi statali (+23% sul 2023).

### Concorrenti mappati
| Competitor | Tipo | Punto di forza | Gap / Limite |
|---|---|---|---|
| Cartellini / Audioguide fisiche | Status quo | Familiari | Statici, costosi (6–8€), poche lingue, zero dati sui dubbi |
| **Bloomberg Connects** | Directory gratuita | Gratis, >1.200 musei | Contenuti statici, zero autonomia/analytics per il museo |
| **izi.TRAVEL** | Crowdsourced audio | Enorme copertura | Qualità disomogenea, statica |
| **Smartify** | Visual Recognition | "Shazam dell'arte" | Schede pre-scritte statiche, nessun copilot curatori |
| **Cuseum** | Enterprise B2B | App custom + AR | Costi enterprise inaccessibili ai 2.100+ musei civici |
| **Ask Mona** / **Amuseapp** | AI Conversazionale | Chat/audioguide AI multilingua | Focus lato visitatore o grandi poli; raro il loop bidirezionale curatore ↔ dubbi in SaaS leggero |

---

## 4. Ricerca Open Data (Campania / Napoli)
- **Fonti istituzionali:** Catalogo Generale dei Beni Culturali (**MiC / ICCD**, `catalogo.beniculturali.it`, Linked Open Data su `dati.beniculturali.it` / ArCo) + **Wikimedia Commons** (immagini CC0/CC-BY).
- **Museo Pilota scelto:** **MANN — Museo Archeologico Nazionale di Napoli** (12 opere reali iconiche distribuite tra Piano Terra e Primo Piano, con sale reali, metadati verificati e 1 opera impostata in stato `on_loan` per dimostrare la gestione prestiti).

---

## 5. Architettura Sperimentale & Piano di Benchmark (Blog Material)

### ADR-001 — Dual-Backend via Repository Pattern (`FastAPI` vs `Supabase`)
- **Obiettivo:** confrontare concretamente sullo stesso client Flutter un backend **self-hosted (FastAPI + SQLite su Proxmox)** contro un **BaaS (Supabase Postgres + RLS)**.
- **Criteri di valutazione da misurare:**
  1. Tempo di setup e righe di codice server.
  2. Latenza API (`p50`, `p95`, `p99` ms) su lettura catalogo e salvataggio domande.
  3. Postura di sicurezza (chiave LLM nascosta lato server in FastAPI vs esposta nel client o Edge Function in Supabase; RLS vs middleware).
  4. Costi e vendor lock-in.

### ADR-002 — Multi-LLM Dinamico (`Groq` vs `Gemini` vs `Local llama-server`)
- **Obiettivo:** astrarre il provider LLM via `LLM_PROVIDER=groq|gemini|local` per testare e confrontare sullo stesso set di 6 prompt museali:
  - **Groq** (`llama-3.3-70b-versatile` e `openai/gpt-oss-20b`)
  - **Google Gemini** (`gemini-2.5-flash`)
  - **Locale** (`Qwen3.6-35B-A3B` via `llama-server` su hardware locale)
- **Metriche da raccogliere:** latenza totale (ms), tokens/sec, fedeltà al grounding (anti-allucinazione), qualità linguistica in italiano/inglese/bambini, costo stimato per 1.000 visite.

---

## 6. Diario Cronologico
- **2026-12-09:** Analisi traccia Task 4, studio `L11 - Preparazione di un Pitch.pdf`, analisi concorrenti e dati ISTAT/MiC, intervista Customer Discovery (`aleianny`), scelta museo pilota (**MANN Napoli**), definizione architettura Dual-Backend + Multi-LLM e stesura dell'`implementation_plan.md`.
- **2026-12-09 (Benchmark #1 — FastAPI + Groq live):**
  - Scoperto via `GET /openai/v1/models` che Groq ha deprecato `llama-3.3-70b-versatile` e `llama-3.1-8b-instant`; aggiornato default a `openai/gpt-oss-20b`.
  - **FastAPI Self-Hosted** (`GET /api/artworks`, 20 run, `results_groq.json`): `p50 = 0.9 ms`, `p95 = 2.8 ms`, `p99 = 12.7 ms`, `errors = 0`.
  - **Multi-LLM su Groq** (6 prompt MANN fissi, `P1`–`P6`):
    - `openai/gpt-oss-20b`: `p50 = 615.8 ms`, `p95 = 834.4 ms` — velocissimo, ok stato prestito (`P5`), ma lieve allucinazione fuori dominio (`STIBM` invece di ANM su `P6`).
    - `openai/gpt-oss-120b`: `p50 = 857.6 ms`, `p95 = 958.8 ms` — 0 allucinazioni su tutti e 6 i prompt, rigoroso sul grounding.
    - `qwen/qwen3.8-27b`: `p50 = 875.7 ms`, `p95 = 1939.4 ms` — miglior italiano narrativo (specie tono `kids` e tono guida museale su `P6`).
- **2026-12-09 (Benchmark #2 — Local LLM `Qwen3.6-35B-A3B` via `llama-server` su RTX 5070 Ti Laptop 12 GB + RAM):**
  - Avviato con `--fit on -c 4096 --reasoning off` (file `results_local_qwen.json`, 6 prompt MANN fissi):
    - `local/qwen3.6-35b-a3b`: `p50 = 3715.3 ms`, `p95 = 4942.4 ms`, `mean = 3719.6 ms`, `errors = 0`.
    - **Qualità:** 0 allucinazioni su tutti e 6 i prompt; miglior rifiuto fuori-dominio (`P6` in `1948 ms`) e tono `kids` naturale (*"Ciao piccolo esploratore! 🐕"*).
    - **Trade-off Cloud vs Locale:** Groq è ~4,2×–6× più veloce (`616–876 ms` vs `3715 ms`), ma il modello locale ha costo marginale `€ 0`, elabora localmente il solo prompt LLM nel setup di benchmark; questo non copre STT/TTS né dimostra conformità GDPR dell'applicazione.
  - Creato anche `mvp/sql/seed_mann_postgres.sql` (con `on conflict (code) do nothing`) pronto per Supabase SQL Editor.
- **2026-12-09 (Benchmark #3 — Dual-Backend: FastAPI Self-Hosted vs Supabase BaaS):**
  - Scoperta operativa reale su Supabase: con le nuove chiavi `sb_publishable_` PostgREST non vuole `Authorization: Bearer <key>` (solo header `apikey`), e le policy RLS da sole non bastano senza `GRANT` espliciti su tabelle e sequenze ai ruoli `anon`/`authenticated` (aggiunti a `mvp/sql/supabase_setup.sql`).
  - Verifica E2E su Supabase Cloud (`eu-central-1`): **12/12 opere MANN** caricate, **Auth Curatore** (`curatore@mann.it`) verificata `OK`.
  - **Latenza `GET artworks` (20 run, `results_backends.json`):**
    - **FastAPI Self-Hosted (localhost/LAN):** `p50 = 0.9 ms`, `p95 = 1.6 ms`, `p99 = 3.1 ms`, `mean = 1.1 ms`, `errors = 0`.
    - **Supabase BaaS (Cloud EU):** `p50 = 109.4 ms`, `p95 = 200.3 ms`, `p99 = 465.8 ms`, `mean = 134.7 ms`, `errors = 0`.
  - **Pro/Contro emersi sul campo (per articolo blog & Pitch):**
    - *FastAPI Self-Hosted:* ~120× più veloce in rete locale/edge museale, chiavi LLM tenute 100% lato server (zero leak nell'APK), supporto nativo a modelli locali (`llama-server`), nessun vendor lock-in; richiede però gestione server/Docker/TLS.
    - *Supabase BaaS:* setup in ~5 minuti (Postgres + Auth + REST + RLS gestiti), zero DevOps, ottimo per prototipazione rapida; introduce però latenza WAN (~109 ms p50), dipendenza da Edge Functions per proteggere le chiavi LLM in produzione e regole `GRANT`+RLS da curare con attenzione.
- **2026-12-09 (UI v3 + Planimetria Pratica MANN + PWA iOS/Web):**
  - Scaricate, orientate e ottimizzate le **12 foto reali CC del MANN** in `assets/images/artworks/` (caricamento istantaneo anche offline).
  - Introdotta architettura `HomeShell` con NavigationBar a 3 tab (`Esplora`, `Mappa MANN` con badge Focus, `Curatore`) e stato condiviso `VisitPlanProvider`.
  - **Planimetria MANN pratica (Palazzo degli Studi):** ricerca rapida *"Dove si trova...?"* sulla mappa, selettore *"Sono qui"* (Ingresso, Atrio Farnese, Scalone, Salone della Meridiana), controlli zoom `+`/`-`/`Reset` + pinch-to-zoom, bottom sheet con azioni `+ Focus` / `Vista ✓` / `Guida AI`, barra progresso visita e indicazioni passo-passo per ala/sala.
  - Compilata **PWA Flutter Web** servita same-origin da FastAPI (`http://192.168.1.152:8001`) per test su iPhone Safari (zero chiavi LLM esposte nel browser).
- **2026-12-09 (Planimetria Ufficiale PDF MANN + 123 Opere Wikidata + Tour Circolari & Stackabili + Verifica E2E Finale):**
  - Estratte le 3 planimetrie ufficiali dal PDF del MANN (`Livello 0`, `Livello 1 Mosaici`, `Livello 2 Meridiana/Affreschi/Papiri`) e calibrate tutte le 12 opere flagship sui numeri di sala ufficiali.
  - Scritto `mvp/sql/import_museum_opendata.py` (SPARQL Wikidata + Wikimedia Commons): importate **111 opere reali aggiuntive** del MANN (**123 totali live**) e dimostrato l'onboarding in 3 secondi anche su **Uffizi (`Q51252`)**.
  - Aggiunti **Modalità Audioguida fluida (`TourPlayerScreen`)**, **domande curiose per opera**, **pianificatore circolare a tempo (`30m`/`1h`/`2h`/`Tutto`)** e **percorsi tematici stackabili** creabili dai curatori (`GET/POST/DELETE /api/tours`).
  - **Verifica E2E completa (0 errori):**
    - FastAPI (`:8001`): `123 artworks`, `3 curated tours` + CRUD create/delete, `ask_guide` (`878 ms`), `curator_draft` (`1815 ms`), `doubts_summary` (`2435 ms`), Cloudflare HTTPS PWA (`200 OK`).
    - Supabase BaaS (`eu-central-1`): `12 artworks` (`p50 = 109.4 ms`, `p95 = 200.3 ms`, cold check `971 ms`), `Auth curatore = OK`.
    - Modelli AI confrontati (6 prompt MANN fissi):
      - `groq/openai/gpt-oss-20b`: `p50 = 615.8 ms` (più veloce, lieve sbavatura fuori dominio `STIBM` su P6).
      - `groq/openai/gpt-oss-120b`: `p50 = 857.6 ms` (0 allucinazioni, massimo rigore).
      - `groq/qwen/qwen3.8-27b`: `p50 = 875.7 ms` (miglior italiano narrativo/kids).
      - `local/qwen3.6-35b-a3b` (RTX 5070 Ti): `p50 = 3715.3 ms` (0 allucinazioni osservate, costo API €0 per la sola inferenza LLM; non equivale a una pipeline AI/voce offline o a una certificazione GDPR).
- **2026-12-12 (Estensione Multi-Museo Uffizi Firenze + Identità Visiva MANN/Uffizi + Bolla Assistente Globale):**
  - Estratte le planimetrie ufficiali **Galleria degli Uffizi (Ottobre 2026)** (`uffizi_level_2.png` e `uffizi_level_1.png`, 1713×1132) dal PDF ufficiale e calibrate tutte le 10 opere flagship sulle sale reali (`A4`, `A11–A12`, `A35`, `A38`, `D23`, `E4`, `E5`).
  - Applicato sistema visivo editoriale dinamico ([museum_theme.dart](../mvp/frontend-flutter/lib/theme/museum_theme.dart)) studiato sui siti ufficiali: **Rosso Pompeiano `#9B2B23`** per MANN (`museoarcheologiconapoli.it`) ↔ **Oro Mediceo `#8F6D2E`** per Uffizi (`uffizi.it`, Compasso d'Oro Carmi e Ubertis), con titoli serif (`Georgia`) e flusso Home guidato.
  - Aggiunto endpoint globale `POST /api/assistant/chat` ([assistant.py](../mvp/backend-fastapi/app/routers/assistant.py)) + bolla flottante in [home_shell.dart](../mvp/frontend-flutter/lib/screens/home_shell.dart) e chat sheet [museum_assistant_sheet.dart](../mvp/frontend-flutter/lib/widgets/museum_assistant_sheet.dart) con jump diretti su scheda opera e planimetria (verificato live: Uffizi `823 ms`, MANN `952 ms`) + predisposizione icona microfono per il prossimo step TTS/STT.
- **2026-12-12 (Competitive Teardown `musa.guide` & Allineamento Business/Pitch):**
  - Analizzata `https://www.musa.guide/it` (piattaforma B2B AI-native per musei: BYOD browser senza download, dual-flow percorsi + chat, closed knowledge base *Musa Studio*, pricing da **€1.200/anno** o revenue share, analytics visitatori).
  - **Cosa adottiamo/rafforziamo:** distribuzione zero-download via Flutter Web PWA (oltre ad APK), closed knowledge base controllata dal curatore, opzione commerciale ibrida **SaaS annuo (da €950/anno) + Revenue Share**.
  - **Dove MusAI perfeziona e supera `musa.guide`:**
    1. *Onboarding universale Open Data (Wikidata SPARQL / MiC ICCD):* catalogo base pronto in 3 secondi per qualsiasi museo (dimostrato live su MANN 123 opere e Uffizi 50 opere) senza attendere contratti B2B.
    2. *Planimetria ufficiale interattiva + Percorsi circolari a tempo (`30m`/`1h`/`2h`/`Tutto`) + Percorsi stackabili* combinabili dal visitatore.
    3. *Stato opere live (`Esposta`/`In prestito`/`In restauro`)* integrato sia sulla mappa sia nelle risposte dell'assistente AI.
    4. *Architettura Dual-Backend (`FastAPI` vs `Supabase`) + Multi-LLM con opzione di inferenza LLM locale (`Qwen3.6-35B-A3B`, €0 API per la sola inferenza; STT/TTS e compliance da valutare separatamente).*
- **2026-12-12 (UI editoriale, Landing QR, Percorso Adattivo `ETag 304`, Deploy Proxmox `musai.kappino.me` e Pannello Sistema):**
  - Ridisegnata l'interfaccia in stile editoriale museale (poster fotografici in Home, player audioguida artwork-first con toggle *Leggi testo / Mostra opera*, rimossi elementi AI-slop).
  - Creata landing page su `/` (`mvp/landing/index.html`) con focus su **Open Data First** e **doppio utente** + generazione SVG self-hosted dei QR Code (`/api/qr.svg?museum=mann|uffizi`) verso la PWA montata su `/app/`.
  - Implementato il **Percorso Adattivo Live** (`PATCH /api/curator/artworks/{id}/availability`, polling ogni 15 s con `ETag / 304 Not Modified`, sostituzione tappa in 1 tap sullo stesso piano) con test automatici (`4/4` Python + `2/2` Flutter).
  - Deployato in produzione self-hosted su **Proxmox LXC (`CT 114`) + Docker + Cloudflare Tunnel** su **`https://musai.kappino.me`** con tutte le **173 opere reali** (123 MANN + 50 Uffizi).
  - Aggiunta la schermata `Impostazioni sistema` (`admin_settings_screen.dart`) con pallini di stato live, cambio endpoint backend e switcher runtime dei modelli LLM.
- **2026-12-13 (Audit Codice/Documentazione + Benchmark Completo Proxmox vs Supabase e Groq Online vs Locale Ad-Hoc):**
  - **Audit & Fix applicati:**
    - `CuratorDashboardScreen`: titolo dinamico `MANN / Uffizi`, reload automatico al cambio museo e filtro dubbi per museo attivo.
    - `GET /api/curator/doubts`: aggiunto filtro opzionale `?museum_id=`.
    - `POST /api/assistant/chat` + `FastApiMuseumRepository`: esteso l'override runtime `provider`/`model` a tutti gli endpoint AI (`askGuide`, `generateCuratorDraft`, `synthesizeDoubts`, `chatAssistant`).
    - `mvp/sql/supabase_setup.sql`: aggiunta colonna `museum_id` per parità con `schema_sqlite.sql`.
    - Aggiornati `README.md`, `mvp/landing/index.html`, `docs/pitch_deck.html` e `benchmarks/run_benchmark.py`.
  - **Benchmark Backend Reale (`benchmarks/run_backend_proxmox_vs_supabase.py` → `results_proxmox_vs_supabase.json`, 260 richieste HTTPS, 0 errori):**
    - *Catalogo MANN:* **Proxmox (`musai.kappino.me`, 123 opere, 90,7 KB)** `p50 = 102,1 ms`, `p95 = 127,8 ms` vs **Supabase `eu-central-1` (12 opere, 11,2 KB)** `p50 = 120,5 ms`, `p95 = 167,5 ms`.
    - *Polling mappa (`ETag 304`):* **Proxmox** `p50 = 66,8 ms`, `p95 = 87,6 ms`, **`0 byte` di payload** (risparmio 90,7 KB/ciclo).
    - *Singola opera 1:1 (`MANN-6001`, ~1 KB):* **Proxmox** `p50 = 71,6 ms`, `p99 = 92,6 ms` vs **Supabase** `p50 = 73,9 ms`, `p99 = 153,5 ms`.
    - *Cold Start TCP+TLS (`N=10`):* **Proxmox (Cloudflare Edge)** `p50 = 153,2 ms`, `p99 = 165,6 ms` vs **Supabase** `p50 = 177,3 ms`, `p99 = 247,3 ms`.
    - *Ricerca filtrata (`Farnese`):* **Supabase** (4 record, 3,8 KB) `p50 = 74,8 ms` vs **Proxmox** (25 record, 19,7 KB) `p50 = 92,8 ms`.
  - **Benchmark LLM Ad-Hoc su 8 casi museali MANN + Uffizi (`benchmarks/run_llm_adhoc_benchmark.py` → `results_llm_adhoc.json`, 32 chiamate, 0 errori):**
    - Casi testati: attribuzione fattuale (Ercole Farnese), onestà prestito `on_loan` (Caracalla al Louvre 2027), contesto storico (Mosaico Alessandro), registro `kids` (Cave Canem), iconografia Uffizi (Venere di Botticelli su tela), inglese `EN` (Tondo Doni), trappola anti-allucinazione (costo parcheggio / password Wi-Fi), bozza JSON strutturata curatore (Atlante Farnese).
    - **`groq/qwen/qwen3.8-27b`**: `p50 = 589,4 ms`, `p95 = 1160,1 ms` — `30/31` automatico (`31/31` verifica umana: rifiuto onesto con *"Non dispongo"*), **0 allucinazioni**, il più veloce su Groq.
    - **`groq/openai/gpt-oss-20b`**: `p50 = 869,6 ms`, `p95 = 1543,6 ms` — **`31/31` (100%)**, 0 allucinazioni.
    - **`groq/openai/gpt-oss-120b`**: `p50 = 1076,8 ms`, `p95 = 1533,9 ms` — **`31/31` (100%)**, 0 allucinazioni.
    - **`local/qwen3.6-35b-a3b` (RTX 5070 Ti)**: `p50 = 3348,0 ms`, `p95 = 4512,9 ms` — **`31/31` (100%)**, 0 allucinazioni, costo API **€0** per la sola inferenza LLM locale, senza certificare la conformità GDPR dell'intera applicazione (~3,8×–5,7× più lento di Groq ma identica accuratezza fattuale).

- **2026-12-15 (Refactoring safety baseline — Step 0):**
  - Baseline misurata sulla pipeline GitHub Actions di `main`, commit `0abf5300888b445926903ea91b2f5b8d7f7ceaec` (run `49615277436`, conclusa con successo).
  - Flutter: `flutter analyze --no-fatal-infos` superato; `flutter test`: **33 test superati**.
  - Backend: `python -m unittest discover -s tests -v`: **28 test superati** in **10.662 s**.
  - Rafforzati i test Flutter dell'invariante guida ufficiale: blocco della sostituzione senza mutare `focusOrder`, guardia `officialGuide` limitata al MANN, risoluzione della sorgente con piani/sale mescolati e sotto-percorso contiguo che mantiene sequenza e metadati delle tappe.
  - I test e il DEVLOG costituiscono lo Step 0; la pipeline della PR verifica di nuovo analyzer, suite Flutter e suite backend.

- **2026-12-15 (Catalog filtering and controls extraction — Step 2):**
  - Centralizzati in `CatalogFilter` i predicati già usati dal catalogo: museo attivo, piano e ricerca testuale su titolo, artista, sala e codice; ordine della sorgente preservato.
  - Estratti `CatalogSearchField` e `CatalogFloorFilterStrip` come widget stateless; stato query/piano e callback restano in `CatalogScreen`.
  - Aggiunti test unitari per isolamento museo, filtro piano, ricerca normalizzata e criteri combinati, più widget test per input/clear e selezione piano.
  - Audit del codice esistente: il catalogo non aveva un filtro per stato (lo stato è mostrato dal badge). Non è stato aggiunto un nuovo filtro per preservare il comportamento osservabile.
  - Restano nel parent `_load`, `_openDetail`, `_startCircularTour`, `_startStackedTours` e `_openCustomVoiceTour`; nessuna modifica a planner o flag `officialGuide`.
  - Corretto il test della ricerca per codice: la fixture assegna ora un codice inventario distinto a ogni opera, evitando corrispondenze multiple non intenzionali. Nessuna modifica alla logica di filtraggio.

- **2026-12-15 (Allineamento sequenza mappa/player — Step 7):**
  - Separato lo stato preserveSourceOrder da isOfficialGuide: i percorsi tematici, circolari e vocali conservano la propria sequenza senza essere classificati come guida ufficiale.
  - La guida viene marcata ufficiale soltanto quando il percorso master MANN avviato mantiene tutte le 43 tappe; le varianti compatte diventano percorsi derivati non ufficiali.
  - Rimossa la limitazione a 20 tappe nel focus dei percorsi circolari.
  - La mappa usa focusOrder per ogni percorso strutturato; il player riceve la stessa lista di tappe, comprese quelle temporaneamente indisponibili.
  - Le sostituzioni restano consentite per i percorsi non ufficiali e mantengono la posizione della tappa sostituita. La modifica manuale del focus, il cambio museo e lo svuotamento del percorso azzerano la preservazione dell'ordine.
  - Aggiunta suite di regressione dedicata ai flussi e alla sincronizzazione mappa/player.
  - Stabilizzato il widget test mappa/player precaricando il catalogo nel provider prima del rendering; il test non dipende più dal timing del refresh asincrono iniziale della schermata.
  - La lista RouteStopRow è costruita in modo differito dallo Sliver: il widget test ora scorre fino a ciascuna riga prima di leggerla, verificando l'ordine e la tappa indisponibile nel viewport.
  - Reso univoco il finder dello scroll principale nel widget test, escludendo le liste orizzontali interne alla planimetria.
  - Il test scorre fino all'antenato RouteStopRow, non al testo del titolo: alcune opere possono comparire anche nella striscia del piano, quindi il finder testuale non era univoco.

- **2026-12-15 (Hardening sostituzione tappe ufficiali — Step 8):**
  - Corretto il rendering dell'avviso mappa: per la guida ufficiale il suggerimento alternativo resta facoltativo, ma la callback di sostituzione non viene passata e il pulsante non compare.
  - Aggiunto un widget test che verifica la permanenza della tappa in restauro, la visibilità del suggerimento e l'assenza dell'azione di sostituzione nella guida ufficiale.
  - Il test della guida ufficiale verifica la nota specifica che chiarisce la natura facoltativa del suggerimento, invece del testo duplicato del layout.
  - Corrette le asserzioni dei due widget test: il percorso adattivo non ufficiale verifica la presenza del suggerimento/azione; la guida ufficiale verifica la nota facoltativa e l'assenza del pulsante di sostituzione.
  - Separati esplicitamente i controlli del caso adattivo non ufficiale (suggerimento/azione presente) e della guida ufficiale (nota facoltativa, pulsante assente).

- **2026-12-15 (Ripristino affidabilità TTS):**
  - Ridotta a **2,5 s** l'attesa massima bloccante della sintesi neurale prima di avviare il fallback locale; la richiesta remota non viene cancellata e può completare la cache MP3 per le riproduzioni successive.
  - Il fallback flutter_tts imposta la locale richiesta e seleziona esplicitamente una voce con locale esatto; accetta una variante regionale della stessa lingua, ma non seleziona mai una voce appartenente a un'altra lingua.
  - Aggiunti test Flutter per mapping delle locale e selezione delle voci, oltre a un test backend che verifica la corrispondenza tra lingua richiesta e voce neurale Microsoft configurata.
  - La sintesi neurale resta prioritaria quando la cache è pronta o la risposta arriva entro il budget; in caso contrario la riproduzione parte dal motore locale senza attendere il timeout di rete completo.


- **2026-12-15 (Provider Ollama nativo e stato deployment):**
  - Il provider `local` usa l'API nativa `POST /api/chat` di Ollama, con `think: false`, `stream: false`, supporto JSON e limiti di generazione configurabili.
  - Modello del deployment di test: `qwen3.5:4b-q4_K_M`; il benchmark `Qwen3.6-35B-A3B` descritto nelle sezioni precedenti è un esperimento distinto e non identifica il modello attualmente configurato.
  - Il backend FastAPI raggiunge Ollama tramite endpoint privato; non va usato `127.0.0.1` se Ollama è in un container/host differente.
  - STT e TTS restano cloud anche quando il provider LLM è `local`; non si dichiara una modalità AI/voce interamente offline.

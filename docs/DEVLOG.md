# Research & Startup DevLog — Task 4: AI Museum Guide (MANN Pilot)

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

# Backend architecture and contribution guide

MusAI's backend is a FastAPI application with SQLite persistence and pluggable
LLM providers. The HTTP layer is organized by business capability so that a
new contributor can find an endpoint without reading one large router module.

## Request flow

    HTTP request
        |
        v
    FastAPI router (validation, authentication, HTTP status)
        |
        +----> SQLite access through app.database.get_db()
        |
        +----> Domain algorithms (for example app.routing)
        |
        +----> External integrations (LLM providers, Wikidata, Wikipedia)
        |
        v
    Pydantic response model

The current MVP still performs some SQL orchestration inside route handlers.
The modularization in this PR establishes clear HTTP/domain-capability
boundaries first; moving all persistence logic into repositories and all
business workflows into dedicated services is a separate, test-driven step.
That avoids changing transaction boundaries and API behavior during a
structural refactor.

## Curator capabilities

| Module | Responsibility |
|---|---|
| routers/curator.py | Composition root; exports the stable router used by main.py. |
| routers/curator_artworks.py | Artwork CRUD, availability updates, Wikipedia grounding, AI draft generation. |
| routers/curator_insights.py | Visitor questions, knowledge-gap summaries, curator reports, LLM metrics. |
| routers/curator_opendata.py | Wikidata discovery, QID validation, duplicate checks, controlled import. |
| routers/curator_map.py | Map graph reads and curator-managed node/edge operations. |

Each module has one primary reason to change. The composition root only wires
routers together and keeps the existing application import path stable.

## Design rules

1. **Single Responsibility:** add an endpoint to the module that owns its
   business capability. Do not grow a catch-all router.
2. **Dependency direction:** route modules may depend on shared infrastructure
   (database, deps, schemas, security) and domain algorithms; avoid importing
   another router to reuse its implementation.
3. **Transactions:** use the get_db() context manager for database work. It
   commits on success, rolls back on exceptions, and always closes the
   connection. Keep a multi-step write inside one context.
4. **Tenant isolation:** authenticate curator-only operations and validate
   curator.assert_museum(...) against every museum or record identifier
   supplied by a client before exposing or mutating tenant data.
5. **External services:** keep network calls asynchronous in async handlers,
   set explicit timeouts, validate external identifiers, and translate
   provider failures into stable HTTP errors. Never expose provider credentials.
6. **Validation and contracts:** use Pydantic request/response models; do not
   return raw database rows from public APIs.
7. **Reuse:** put a rule in one helper when multiple call sites must enforce
   the same invariant. For example, Wikidata QID normalization is shared by
   preview and import, so the two workflows cannot silently accept different
   identifier formats.
8. **Tests before optimization:** preserve endpoint contracts with the backend
   unittest suite. Add regression tests for observable behavior before
   changing SQL, caching, network concurrency, or route-planning algorithms.

## Checks

From mvp/backend-fastapi:

    python -m unittest discover -s tests -v

From mvp/frontend-flutter:

    flutter analyze --no-fatal-infos
    flutter test

The frontend is intentionally unchanged by this backend-focused refactor.
Its largest screens and repositories should be decomposed in separate,
behavior-preserving changes with widget tests around navigation and state.

## Audit — 15 dicembre 2026

Ambito: lettura dei router FastAPI, dei moduli condivisi, dello schema SQLite e della suite `unittest`. Questo audit non modifica il comportamento applicativo. Le proposte sono classificate come **bug** (richiedono test di regressione e correzione) o **miglioria** (non necessaria per la consegna immediata).

### 1. Moduli e responsabilità

| Modulo | Riscontro | Valutazione |
|---|---|---|
| `routers/artworks.py` (597 righe) | Gestisce lettura catalogo, proxy immagini, costruzione del percorso spaziale, Q&A sull'opera e narrazione della tappa. SQL, regole di contesto e chiamate LLM convivono nei relativi handler. | **Miglioria:** separare in futuro lettura/catalogo, routing e guida AI/narrazione. Non introdurre ora repository o service layer generalisti: gli endpoint sono stabili e lo spostamento richiede test dei contratti. |
| `routers/assistant.py` (154 righe) | Un singolo endpoint per chat globale, selezione opere pertinenti e generazione di collegamenti rapidi. | Struttura compatta; nessuna estrazione necessaria. Rimane il rilievo di grounding descritto nella sezione 4. |
| `database.py` (399 righe) | Connessione SQLite, inizializzazione schema/migrazioni, seed cataloghi, seed percorsi curati e import della guida ufficiale. | **Miglioria:** valutare un modulo seed separato solo quando si interviene sulle migrazioni; oggi la suddivisione aggiungerebbe superficie di modifica senza beneficio immediato. |
| `routing.py` (375 righe) | Grafo statico/DB, risoluzione dei nodi, shortest path, costo e ottimizzazione dell'ordine, descrizione delle transizioni. | Responsabilità coerenti con il dominio routing; nessuna estrazione urgente. |
| `llm.py` (252 righe) | Adattatori OpenAI-compatible/Gemini, metriche, generazione e parsing JSON. | Responsabilità infrastrutturali correlate; mantenere insieme finché non emerge una complessità reale di provider o policy. |

I router Curatore sono già separati per capacità: `curator_artworks.py`, `curator_insights.py`, `curator_map.py` e `curator_opendata.py`; `curator.py` è il punto di composizione. Non emerge la necessità di introdurre un ulteriore livello applicativo per la sola presenza di query SQL negli handler.

### 2. Query e possibili N+1

- **Dubbi Curatore:** `GET /api/curator/doubts` effettua una query aggregata opere/domande e, quando necessario, una seconda query con `ROW_NUMBER() OVER (PARTITION BY artwork_id ...)` per le ultime dieci domande. Non è un ciclo di query per opera: nessun N+1 rilevato.
- **Report Curatore:** usa un numero fisso di query aggregate e subquery `EXISTS`; nessuna query per ogni opera.
- **Grafo mappa:** lettura nodi e archi in due query; nessun N+1.
- **Import Open Data:** `POST /api/curator/opendata/import` esegue una query di esistenza per ogni elemento del batch prima dell'INSERT. È un N+1 evitabile, ma non un errore funzionale dimostrato. **Miglioria:** precaricare una volta codici e titoli esistenti, preservando il controllo di unicità nel database per gestire le race condition.
- **Seed percorsi:** `_seed_curated_tours` carica una sola mappa codice→ID prima del ciclo; non presenta N+1.

### 3. Isolamento dei musei, errori e transazioni

- Le operazioni di scrittura Curatore verificano il museo del payload o del record con `curator.assert_museum(...)`: opere (creazione/modifica/disponibilità), percorsi, dubbi/sintesi, nodi e archi della mappa e import Open Data.
- `GET /api/curator/doubts?museum_id=` verifica anche il museo richiesto rispetto al curatore autenticato. Le letture pubbliche di catalogo e percorsi sono invece parametrizzate dal museo perché destinate ai visitatori.
- La suite contiene `test_curator_isolation_blocks_cross_museum_access`, che verifica risposte **403** per tentativi di accesso/modifica incrociata MANN/Uffizi.
- I flussi LLM principali (`ask`, `narrate`, chat globale, bozza Curatore, sintesi dubbi e composizione percorso) traducono gli errori del provider in risposte HTTP stabili, normalmente **502**, e non restituiscono credenziali. Il test `test_llm_errors_never_leak_keys_and_overrides_require_curator` copre anche la mancata esposizione delle chiavi.
- `get_db()` esegue commit in caso di successo, rollback in caso di eccezione e chiude sempre la connessione. Le scritture multi-passaggio osservate usano il context manager.

### 4. Invariante della guida ufficiale e grounding AI

**Integrità della sorgente ufficiale — verificata.**

- La sola scrittura applicativa su `official_tour_stops` è il seed versionato `_seed_official_guide` in `database.py`: valida il manifest, verifica sequenza 1–43, associazione delle opere e presenza delle trascrizioni, quindi sostituisce le righe della versione importata.
- I router runtime leggono la tabella; non è presente un endpoint Curatore/AI che possa modificare l'ordine o il contenuto della guida.
- `GET /api/tours` espone l'ordine da `official_tour_stops.sequence` per il percorso completo MANN.
- `POST /api/tours/custom-plan` limita le candidate agli ID ufficiali per il MANN, filtra gli ID prodotti dal modello e riordina il risultato tramite la posizione nella playlist. Non consente al modello di aggiungere opere estranee o cambiare l'ordine canonico.
- `POST /api/artworks/{id}/narrate` usa la trascrizione E.LIS.A. come fonte primaria MANN e istruisce il modello a non aggiungere fatti non supportati. Il test `test_narrate_tour_stop_includes_next_stop_and_floor_change` verifica la presenza della fonte e di un passaggio della trascrizione.
- Il test `test_official_mann_guide_imports_43_ordered_stops_and_transcripts` verifica 43 righe, sequenza 1–43, trascrizioni non vuote e metadati di durata.

**Problema di grounding da testare — classificazione: bug da confermare con regressione.**

- `POST /api/artworks/{id}/ask` include la scheda ufficiale e, se presente, il contesto del percorso; non carica però la trascrizione E.LIS.A. associata all'opera.
- `POST /api/assistant/chat` carica metadati sintetici (titolo, autore, periodo, piano, sala e stato) e percorsi curati; non carica descrizione/sintesi catalografica né trascrizioni ufficiali. Il prompt invita a usare solo i dati forniti, ma questi non bastano per domande storico-artistiche dettagliate.
- Non è presente nella suite un test del prompt dell'assistente globale che verifichi il grounding su scheda e fonte E.LIS.A.

**Azione prevista nello Step 8:** aggiungere test che ispezionino i prompt di `ask` e `assistant/chat`; se confermano l'assenza delle fonti richieste, correggere il grounding senza consentire al modello di alterare la sequenza ufficiale. Nessuna modifica runtime viene applicata durante questo audit.

### 5. Conclusioni e interventi rinviati

| Classificazione | Intervento |
|---|---|
| **Bug da dimostrare con test** | Grounding incompleto di `ask` e soprattutto della chat globale rispetto alla trascrizione E.LIS.A. e alle schede ufficiali. Verifica e regressioni nello Step 8. |
| **Miglioria** | Suddividere `routers/artworks.py` in moduli per catalogo, routing e guida/narrazione, mantenendo gli URL e i modelli di risposta. |
| **Miglioria** | Ridurre le query ripetute nell'import Open Data mediante precaricamento delle chiavi già presenti. |
| **Miglioria** | Separare in futuro seed/migrazioni dal modulo `database.py`, solo in un intervento dedicato e coperto da test. |

**Esito:** nessuna modifica al codice backend durante l'audit; nessuna nuova dipendenza. Baseline di riferimento della CI: **28 test backend** superati.

# Organizzazione dei widget

Questa directory raccoglie i componenti dell'interfaccia, suddivisi per area funzionale dell'esperienza del visitatore e del curatore.

## Aree funzionali

- `assistant/`: pannello dell'assistente conversazionale globale.
- `catalog/`: schede del catalogo, ricerca, filtri per piano, sezioni iniziali e pannelli contestuali.
- `common/`: componenti riutilizzabili tra più funzionalità, come immagini delle opere, indicatori di disponibilità e visualizzazione Markdown.
- `curator/`: pannelli del cruscotto, importazione Open Data e report di gestione.
- `route_map/`: indicatori sulla mappa, percorsi, pannelli di ricerca e schede delle sale.
- `tour_player/`: contenuti narrati, controlli del riproduttore, selezione delle tappe e riepilogo del tour.

## Stato e responsabilità

Quando si aggiunge un widget, la prima decisione riguarda il livello che deve possedere lo stato:

1. **Schermate**: coordinano un flusso di navigazione. Selezionano il museo attivo, caricano i dati, gestiscono la navigazione e collegano provider e repository.
2. **Widget funzionali**: presentano una parte specifica del flusso. Preferiscono ricevere dati immutabili e callback, lasciando al componente padre la responsabilità dello stato condiviso.
3. **Widget comuni**: contengono elementi di presentazione realmente riutilizzati. Non devono dipendere dalle schermate di una singola funzionalità.
4. **Provider e repository**: gestiscono lo stato applicativo e l'accesso ai dati. I componenti UI non devono duplicare dettagli HTTP o regole di persistenza.

Un widget può mantenere uno stato di presentazione temporaneo, ad esempio per sapere se un pannello locale è espanso. Non deve invece diventare una seconda fonte di verità per lo stato di dominio, come il tour attivo, gli identificativi delle opere selezionate o il museo corrente.

## Direzione delle dipendenze

Le cartelle funzionali possono riutilizzare i componenti di `common/`. È preferibile limitare le dipendenze tra cartelle funzionali; un componente va spostato in `common/` soltanto quando è davvero condiviso, non semplicemente perché due file lo importano.

Quando si aggiunge un file, occorre aggiornare gli import sia in `lib/` sia in `test/`. I test devono utilizzare lo stesso percorso funzionale dell'applicazione, così gli spostamenti di cartella restano verificabili dal compilatore.

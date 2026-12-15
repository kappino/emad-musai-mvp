# Audit dei flussi dei percorsi

Data: 15 dicembre 2026  
Ambito: client Flutter, API percorsi e planner. L'audit distingue l'identità della guida ufficiale dalla preservazione dell'ordine di un qualsiasi percorso strutturato.

## Flussi

| Flusso | Sorgente e ordinamento | Stato del piano | Mappa e player |
|---|---|---|---|
| Guida ufficiale MANN | Manifest e official_tour_stops.sequence; 43 tappe e trascrizioni importate dal seed. | isOfficialGuide = true solo per il percorso master completo di 43 tappe; preserveSourceOrder = true. | La mappa risolve focusOrder; il player riceve la stessa sequenza, incluse le tappe indisponibili. |
| Percorsi tematici Curatore | Per MANN, selezione delle tappe come sotto-sequenza della playlist ufficiale; per Uffizi, ordine editoriale dei tour selezionati. | Non ufficiale; preserveSourceOrder = true. Le tappe restano sostituibili. | Mappa e player usano la medesima sequenza. |
| Percorso circolare a tempo | TourPlanner.buildCircularTour: selezione per budget e ordinamento nearest-neighbour per piano. | Non ufficiale; l'intera lista risultante viene salvata in focusOrder. | Nessun taglio artificiale a 20 elementi; mappa e player mantengono l'ordine del planner. |
| Percorso vocale su misura | /api/tours/custom-plan: per MANN limita la scelta agli ID ufficiali e riordina secondo E.LIS.A.; per Uffizi usa l'ottimizzazione spaziale. | Non ufficiale, ma con ordine da preservare; le opere della guida non trasformano il percorso personalizzato nella guida ufficiale. | La mappa rispetta l'ordine restituito dal backend, come il player. |
| Percorso adattivo | Sostituzione locale di una tappa indisponibile nel medesimo indice di focusOrder. | Consentita solo se isOfficialGuide = false; la sostituzione conserva preserveSourceOrder. | Il cambio di opera non sposta le tappe successive. |

## Ciclo di vita dello stato

- setFocusIds riceve una sequenza già ordinata e preserva l'ordine per impostazione predefinita. Il flag ufficiale resta indipendente e viene richiesto esplicitamente dal flusso del master MANN completo.
- toggleFocus, applyMasterpiecesPreset, clearFocus e setMuseum azzerano lo stato di ordine strutturato: da quel momento la selezione manuale torna all'ordinamento spaziale esistente.
- replaceUnavailableStop rifiuta la sostituzione nella guida ufficiale; nei piani non ufficiali sostituisce l'ID nello stesso indice e conserva l'ordine.
- focusOnMap modifica soltanto evidenziazione e scheda attiva; non altera la sequenza.
- TourPlayerScreen non ricalcola l'ordine: visualizza widget.stops nell'ordine ricevuto. La mappa, quando avvia il player, passa ora la medesima lista stops, anche in presenza di opere indisponibili (che il player segnala e per cui non genera narrazione se non esposte).

## Note sui casi limite

- Il foglio di riepilogo consente una variante compatta per bambini (prime 6 tappe). Questa è una derivazione non ufficiale, non una riscrittura del master da 43 tappe: conserva l'ordine di origine e riabilita le sostituzioni.
- Le selezioni manuali restano ordinate per piano/sala, come prima; la preservazione si applica ai percorsi creati esplicitamente da planner o da contenuti curati.
- Un cambio museo azzera focus e flag; non è possibile mantenere accidentalmente una guida MANN mentre è attivo Uffizi.

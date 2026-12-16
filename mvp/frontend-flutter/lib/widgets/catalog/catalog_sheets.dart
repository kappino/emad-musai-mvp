/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';

/// Permette al visitatore di selezionare uno o più percorsi curati.
/// [onToggle] restituisce le modifiche alla schermata che possiede l'insieme degli ID selezionati.
Future<void> showToursSelectionSheet({
  required BuildContext context,
  required List<CuratedTour> tours,
  required Set<int> selectedIds,
  required ValueChanged<int> onToggle,
  required VoidCallback onStartSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    // La finestra aggiorna localmente l'aspetto delle caselle; gli ID selezionati continuano a essere gestiti dal genitore.
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModal) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MuseumTheme.sheetHandle(),
            const SizedBox(height: 14),
            Text(
              'Percorsi tematici (combinabili)',
              style: MuseumTheme.serifTitle(size: 18),
            ),
            const SizedBox(height: 4),
            const Text(
              'Seleziona uno o più percorsi: li uniremo automaticamente in un unico giro ordinato.',
              style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
            ),
            const SizedBox(height: 14),
            for (final tour in tours)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CheckboxListTile(
                  value: selectedIds.contains(tour.id),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: MuseumTheme.border),
                  ),
                  title: Text(
                    tour.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    tour.title == 'Benvenuto al MANN · Giro Completo'
                        ? '${tour.category} · ${tour.artworkIds.length} tappe · ≥126 min di video (spostamenti esclusi)'
                        : '${tour.category} · ${tour.artworkIds.length} opere · ~${tour.estimatedMinutes} min',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onChanged: (_) {
                    onToggle(tour.id);
                    setModal(() {});
                  },
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        onStartSelected();
                      },
                child: Text(
                  selectedIds.isEmpty
                      ? 'Seleziona almeno un percorso'
                      : selectedIds.length == 1
                      ? 'Avvia percorso selezionato'
                      : 'Unisci e avvia ${selectedIds.length} percorsi',
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Mostra una scheda informativa sulla storia del museo, senza dipendere dallo stato del catalogo.
Future<void> showMuseumHistorySheet({
  required BuildContext context,
  required bool isUffizi,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MuseumTheme.sheetHandle(),
          const SizedBox(height: 16),
          Text(
            isUffizi
                ? 'Galleria degli Uffizi · Storia'
                : 'MANN Napoli · Storia del Palazzo',
            style: MuseumTheme.serifTitle(size: 19),
          ),
          const SizedBox(height: 10),
          Text(
            isUffizi
                ? 'Progettata da Giorgio Vasari nel 1560 per volere di Cosimo I de\' Medici come sede degli uffici amministrativi ("Uffizi") del Granducato di Toscana, la Galleria si sviluppa sul celebre impianto a "U" affacciato sull\'Arno.\n\nNel 1581 Francesco I destinò il secondo piano alle collezioni medicee e fece realizzare da Bernardo Buontalenti la Tribuna. Oggi custodisce la più importante raccolta al mondo di pittura rinascimentale italiana: da Giotto e Botticelli a Leonardo, Michelangelo, Raffaello, Tiziano e Caravaggio.'
                : 'Ospitato nello storico Palazzo degli Studi di Piazza Museo 19 (edificato a fine Cinquecento come caserma di cavalleria e poi sede dell\'Università di Napoli), il MANN nacque nel 1777 per volontà di Ferdinando IV di Borbone.\n\nRiunisce due nuclei irripetibili: la monumentale Collezione Farnese proveniente da Roma (Ercole, Toro e Atlante Farnese) e i tesori rinvenuti negli scavi vesuviani di Pompei, Ercolano e Stabia, oltre alla storica Collezione Egizia e al Salone della Meridiana.',
            style: const TextStyle(
              fontSize: 14,
              height: 1.55,
              color: Color(0xFF292524),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MuseumTheme.canvasFor(isUffizi),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: MuseumTheme.border),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: MuseumTheme.accentFor(isUffizi),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isUffizi
                        ? 'Piazzale degli Uffizi 6, Firenze · 2° e 1° Piano'
                        : 'Piazza Museo 19, Napoli · Livelli -1, 0, 1 e 2',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

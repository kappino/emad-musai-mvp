/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';

/// Mostra l'intera sequenza delle tappe e restituisce l'indice della pagina selezionata.
///
/// La finestra non possiede PageController né lo stato della visita: la selezione
/// viene delegata al riproduttore tramite [onStopSelected]. In questo modo si evita di creare due
/// fonti indipendenti per determinare la tappa attiva.
void showTourStopsSheet({
  required BuildContext context,
  required String tourTitle,
  required List<Artwork> stops,
  required int activeIndex,
  required ValueChanged<int> onStopSelected,
}) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.85,
      builder: (_, scrollController) => Column(
        children: [
          const SizedBox(height: 10),
          MuseumTheme.sheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '$tourTitle (${stops.length} tappe)',
                style: MuseumTheme.serifTitle(size: 16.5),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: scrollController,
              itemCount: stops.length,
              itemBuilder: (_, index) {
                final artwork = stops[index];
                final isActive = index == activeIndex;

                return ListTile(
                  selected: isActive,
                  leading: ArtworkPhoto(
                    artwork: artwork,
                    width: 42,
                    height: 42,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  title: Text(
                    '${index + 1}. ${artwork.title}',
                    style: TextStyle(
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    artwork.isExhibited
                        ? '${artwork.floorLabel} · '
                            '${artwork.room.split('·').first.trim()}'
                        : '${artwork.statusLabel}'
                            '${artwork.statusNote.isEmpty ? '' : ' · ${artwork.statusNote}'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: artwork.isExhibited
                          ? MuseumTheme.mutedInk
                          : const Color(0xFF92400E),
                    ),
                  ),
                  trailing: isActive
                      ? const Icon(Icons.graphic_eq, size: 18)
                      : null,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    onStopSelected(index);
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Selettore della lingua e del tono della narrazione.
///
/// La selezione provvisoria dei pulsanti è locale alla finestra; i valori confermati vengono
/// comunicati al riproduttore, che gestisce cache e rigenerazione della narrazione.
void showTourStyleSheet({
  required BuildContext context,
  required String language,
  required String tone,
  required ValueChanged<String> onLanguageChanged,
  required ValueChanged<String> onToneChanged,
}) {
  var selectedLanguage = language;
  var selectedTone = tone;

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: MuseumTheme.sheetShape,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setModalState) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lingua e stile',
              style: MuseumTheme.serifTitle(size: 17),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (code, label) in [
                  ('it', 'Italiano'),
                  ('en', 'English'),
                  ('es', 'Español'),
                  ('fr', 'Français'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: selectedLanguage == code,
                    onSelected: (_) {
                      setModalState(() => selectedLanguage = code);
                      onLanguageChanged(code);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (code, label) in [
                  ('standard', 'Divulgativo'),
                  ('kids', 'Bambini'),
                  ('expert', 'Esperto'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: selectedTone == code,
                    onSelected: (_) {
                      setModalState(() => selectedTone = code);
                      onToneChanged(code);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

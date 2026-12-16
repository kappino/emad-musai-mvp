/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../models/map_landmarks.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';

/// Campo di ricerca e relativi risultati. La navigazione resta responsabilità di RouteMapScreen.
/// Il pannello comunica le variazioni della query e le opere selezionate; non carica il grafo della mappa.
class RouteMapSearchPanel extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final List<Artwork> results;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClear;
  final ValueChanged<Artwork> onArtworkSelected;

  const RouteMapSearchPanel({
    super.key,
    required this.controller,
    required this.query,
    required this.results,
    required this.onQueryChanged,
    required this.onClear,
    required this.onArtworkSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: controller,
          onChanged: onQueryChanged,
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(
            hintText: 'Trova opera o sala (es. Caracalla, Sala 11, 78)',
            hintStyle: const TextStyle(color: Color(0xFF8C8C87)),
            prefixIcon: const Icon(
              Icons.search,
              size: 20,
              color: Color(0xFF6E6E6A),
            ),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            suffixIcon: query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClear,
                  )
                : null,
          ),
        ),
        if (results.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            decoration: MuseumTheme.card(radius: 10),
            child: Column(
              children: [
                for (final artwork in results)
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      dense: true,
                      leading: ArtworkPhoto(
                        artwork: artwork,
                        width: 34,
                        height: 34,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      title: Text(
                        artwork.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        '${artwork.floorLabel} · ${artwork.room}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onTap: () => onArtworkSelected(artwork),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Selettore dei piani del museo e controllo del punto di partenza «Mi trovo qui».
///
/// I valori sono gestiti dal componente genitore. Le callback impediscono a questo componente di
/// mantenere un secondo stato che potrebbe diventare incoerente con la mappa.
class RouteMapControls extends StatelessWidget {
  final bool isUffizi;
  final int activeFloor;
  final List<StartLandmark> landmarks;
  final StartLandmark currentStart;
  final ValueChanged<int> onFloorChanged;
  final ValueChanged<StartLandmark> onStartChanged;

  const RouteMapControls({
    super.key,
    required this.isUffizi,
    required this.activeFloor,
    required this.landmarks,
    required this.currentStart,
    required this.onFloorChanged,
    required this.onStartChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: isUffizi
              ? const [
                  ButtonSegment(
                    value: 2,
                    label: Text(
                      '2° Piano · Rinascimento',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text(
                      '1° Piano · Caravaggio',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ]
              : const [
                  ButtonSegment(
                    value: -1,
                    label: Text('Liv. -1 · Egitto', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 0,
                    label: Text('Livello 0', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Liv. 1 · Mosaici', style: TextStyle(fontSize: 12)),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('Livello 2', style: TextStyle(fontSize: 12)),
                  ),
                ],
          selected: {isUffizi && activeFloor == 0 ? 2 : activeFloor},
          onSelectionChanged: (selection) => onFloorChanged(selection.first),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          decoration: MuseumTheme.card(radius: 10),
          child: Row(
            children: [
              const Icon(Icons.my_location, size: 16, color: Color(0xFF1F5C4E)),
              const SizedBox(width: 8),
              const Text(
                'Partenza:',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF6E6E6A)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isDense: true,
                    isExpanded: true,
                    value: currentStart.id,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF141414),
                    ),
                    items: [
                      for (final landmark in landmarks)
                        DropdownMenuItem(
                          value: landmark.id,
                          child: Text(landmark.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      final landmark = landmarks.firstWhere(
                        (landmark) => landmark.id == value,
                      );
                      onStartChanged(landmark);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Navigatore orizzontale delle opere presenti nel piano attualmente visualizzato.
class FloorArtworkStrip extends StatelessWidget {
  final List<Artwork> artworks;
  final int? selectedArtworkId;
  final ValueChanged<Artwork> onArtworkSelected;

  const FloorArtworkStrip({
    super.key,
    required this.artworks,
    required this.selectedArtworkId,
    required this.onArtworkSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (artworks.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Opere su questo piano (${artworks.length})',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF141414),
              ),
            ),
            const Text(
              'Tocca per localizzare',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF6E6E6A)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: artworks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final artwork = artworks[index];
              final isSelected = selectedArtworkId == artwork.id;

              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onArtworkSelected(artwork),
                child: Container(
                  width: 205,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF8C2D19)
                          : const Color(0xFFE4E4E0),
                      width: isSelected ? 1.8 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      ArtworkPhoto(
                        artwork: artwork,
                        width: 54,
                        height: 66,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              artwork.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.2,
                                height: 1.18,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF141414),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              artwork.room.split('·').first.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.8,
                                color: Color(0xFF6E6E6A),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

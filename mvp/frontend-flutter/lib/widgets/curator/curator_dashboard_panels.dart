/// Modulo: undefined
///
/// I componenti presentano dati già elaborati e inoltrano le interazioni tramite callback;
/// caricamento, autorizzazioni e regole applicative restano nella schermata proprietaria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';
import '../common/status_badge.dart';

/// Barra dei KPI dedicata alla presentazione. La dashboard possiede i valori e ne determina la fonte.
/// Mantenere i calcoli fuori dal widget evita di duplicare le regole di business
/// tra il riepilogo generale e le schede di dettaglio del curatore.
class CuratorDashboardKpiStrip extends StatelessWidget {
  final int exhibitedCount;
  final int totalArtworks;
  final int totalQuestions;

  const CuratorDashboardKpiStrip({
    super.key,
    required this.exhibitedCount,
    required this.totalArtworks,
    required this.totalQuestions,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _KpiCard(value: '${exhibitedCount}/${totalArtworks}', label: 'Esposte'),
        const SizedBox(width: 8),
        _KpiCard(
          value: '${totalArtworks - exhibitedCount}',
          label: 'Prestito / Rest.',
        ),
        const SizedBox(width: 8),
        _KpiCard(value: '${totalQuestions}', label: 'Domande'),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String value;
  final String label;

  const _KpiCard({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE7DFD3)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: Color(0xFF161614),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF78716C),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Controlli di ricerca e filtro. Stato della query e applicazione dei filtri restano nel genitore.
class CuratorCatalogFilters extends StatelessWidget {
  final TextEditingController searchController;
  final String query;
  final String selectedFilter;
  final int totalCount;
  final int enrichmentCount;
  final int unavailableCount;
  final int unmappedCount;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onFilterChanged;

  const CuratorCatalogFilters({
    super.key,
    required this.searchController,
    required this.query,
    required this.selectedFilter,
    required this.totalCount,
    required this.enrichmentCount,
    required this.unavailableCount,
    required this.unmappedCount,
    required this.onQueryChanged,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final filters = [
      ('all', 'Tutte (${totalCount})'),
      ('enrich', 'Da arricchire (${enrichmentCount})'),
      ('unavailable', 'Non in sala (${unavailableCount})'),
      ('unmapped', 'Da posizionare (${unmappedCount})'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Cerca opera, sala o codice...',
              prefixIcon: const Icon(Icons.search, size: 19),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 17),
                      onPressed: () {
                        searchController.clear();
                        onQueryChanged('');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final (key, label) in filters) ...[
                  ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    selected: selectedFilter == key,
                    onSelected: (_) => onFilterChanged(key),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Riga di un'opera con callback di visualizzazione e azioni rapide fornite dalla dashboard.
class CuratorArtworkCatalogCard extends StatelessWidget {
  final Artwork artwork;
  final bool needsEnrichment;
  final bool isUpdating;
  final VoidCallback onTap;
  final ValueChanged<String> onStatusSelected;

  const CuratorArtworkCatalogCard({
    super.key,
    required this.artwork,
    required this.needsEnrichment,
    required this.isUpdating,
    required this.onTap,
    required this.onStatusSelected,
  });

  String _roomLabel(Artwork artwork) {
    final room = artwork.room.replaceAll(' (Open Data)', '');
    if (artwork.hasVerifiedRoom) return '${artwork.floorLabel} · $room';

    final label = artwork.room.isEmpty ||
            artwork.room.startsWith('Da posizionare')
        ? 'Sala da assegnare'
        : 'Da verificare: $room';
    return '${artwork.floorLabel} · $label';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ArtworkPhoto(
                artwork: artwork,
                width: 56,
                height: 68,
                borderRadius: BorderRadius.circular(12),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      artwork.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: Color(0xFF1C1917),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _roomLabel(artwork),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF78716C),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusBadge(artwork: artwork, compact: true),
                        if (needsEnrichment)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F2EE),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: MuseumTheme.border),
                            ),
                            child: const Text(
                              'Da arricchire',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: MuseumTheme.mutedInk,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                enabled: !isUpdating,
                tooltip: 'Cambia stato rapido',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: onStatusSelected,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'exhibited',
                    child: Text('Segna come Esposta'),
                  ),
                  PopupMenuItem(
                    value: 'on_loan',
                    child: Text('Segna In prestito'),
                  ),
                  PopupMenuItem(
                    value: 'restoration',
                    child: Text('Segna In restauro'),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'edit',
                    child: Text('Modifica scheda'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

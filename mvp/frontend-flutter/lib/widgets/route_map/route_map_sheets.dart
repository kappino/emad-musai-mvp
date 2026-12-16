/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../providers/visit_plan_provider.dart';
import '../../screens/artwork_detail_screen.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';
import '../common/status_badge.dart';

/// Mostra la lista di opere raggruppate nello stesso pin/sala sulla planimetria.
/// La sheet riceve il piano già costruito e inoltra le azioni; non calcola
/// percorsi né modifica direttamente l'ordine delle tappe.
void showRoomClusterSheet({
  required BuildContext context,
  required List<Artwork> items,
  required VisitPlanProvider plan,
}) {
  final roomTitle = items.first.room.replaceAll(' (Open Data)', '');
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.52,
      maxChildSize: 0.85,
      minChildSize: 0.35,
      builder: (_, scrollCtrl) => Column(
        children: [
          const SizedBox(height: 10),
          MuseumTheme.sheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        roomTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF141414),
                        ),
                      ),
                      Text(
                        '${items.first.floorLabel} · ${items.length} opere in questa sala',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6E6E6A),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(14),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final art = items[i];
                final inFocus = plan.isInFocus(art.id);
                return Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F7F5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE4E4E0)),
                  ),
                  child: Row(
                    children: [
                      ArtworkPhoto(
                        artwork: art,
                        width: 52,
                        height: 62,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    ArtworkDetailScreen(artwork: art),
                              ),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                art.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${art.artist} · ${art.period}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF6E6E6A),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: inFocus
                            ? 'Rimuovi dal percorso'
                            : 'Aggiungi al percorso',
                        icon: Icon(
                          inFocus
                              ? Icons.check_circle
                              : Icons.add_circle_outline,
                          color: inFocus
                              ? const Color(0xFF8C2D19)
                              : const Color(0xFF52524E),
                        ),
                        onPressed: () {
                          plan.toggleFocus(art.id);
                          Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Mostra il riepilogo rapido di una singola opera selezionata sulla planimetria.
void showArtworkMapSheet({
  required BuildContext context,
  required Artwork artwork,
  required VisitPlanProvider plan,
  int? step,
}) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: MuseumTheme.sheetShape,
    builder: (ctx) {
      final inFocus = plan.isInFocus(artwork.id);
      final visited = plan.isVisited(artwork.id);
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MuseumTheme.sheetHandle(),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ArtworkPhoto(
                  artwork: artwork,
                  width: 76,
                  height: 92,
                  borderRadius: BorderRadius.circular(10),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (step != null && step > 0)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF8C2D19),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                'Tappa $step',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          StatusBadge(status: artwork.status, compact: true),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        artwork.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF141414),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${artwork.floorLabel} · ${artwork.room}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF6E6E6A),
                        ),
                      ),
                      if (!artwork.isExhibited &&
                          artwork.statusNote.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          artwork.statusNote,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      plan.toggleFocus(artwork.id);
                      Navigator.pop(ctx);
                    },
                    child: Text(inFocus ? 'Rimuovi' : '+ Percorso'),
                  ),
                ),
                if (artwork.isExhibited) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        plan.toggleVisited(artwork.id);
                        Navigator.pop(ctx);
                      },
                      child: Text(visited ? 'Vista ✓' : 'Segna vista'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ArtworkDetailScreen(artwork: artwork),
                    ),
                  );
                },
                child: const Text('Apri scheda opera'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

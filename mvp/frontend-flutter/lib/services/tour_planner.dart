/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


import 'dart:math' as math;

import '../models/artwork.dart';

class CircularTourResult {
  final String title;
  final List<Artwork> stops;
  final List<Artwork> unavailableWarnings;
  final int estimatedMinutes;

  const CircularTourResult({
    required this.title,
    required this.stops,
    required this.unavailableWarnings,
    required this.estimatedMinutes,
  });
}

/// Pianificatore di tour circolare per il MANN basato sul tempo disponibile.
/// - Filtra le opere effettivamente esposte (segnalando eventuali capolavori in prestito/restauro)
/// - Seleziona le opere bilanciando i 3 livelli in base al tempo (30m / 1h / 2h / Tutto)
/// - Ordina ogni piano con euristica nearest-neighbor a percorso circolare
///   (Ingresso -> Sale Liv. 0 -> Scalone -> Liv. 1 Mosaici -> Liv. 2 -> rientro)
class TourPlanner {
  static double _dist(double x1, double y1, double x2, double y2) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Suggerisce una tappa mappata sullo stesso piano, preferendo la stessa sala.
  static Artwork? suggestReplacement(
    Artwork unavailable,
    Iterable<Artwork> catalog, {
    required Set<int> excludedIds,
  }) {
    if (unavailable.isExhibited || !unavailable.hasMappedLocation) return null;
    final candidates =
        catalog
            .where(
              (art) =>
                  art.canSuggestAsReplacement &&
                  art.museumId == unavailable.museumId &&
                  art.floor == unavailable.floor &&
                  !excludedIds.contains(art.id),
            )
            .toList()
          ..sort((a, b) {
            final sameRoomA = a.room == unavailable.room;
            final sameRoomB = b.room == unavailable.room;
            if (sameRoomA != sameRoomB) return sameRoomA ? -1 : 1;
            final distanceA = _dist(
              a.mapX,
              a.mapY,
              unavailable.mapX,
              unavailable.mapY,
            );
            final distanceB = _dist(
              b.mapX,
              b.mapY,
              unavailable.mapX,
              unavailable.mapY,
            );
            final byDistance = distanceA.compareTo(distanceB);
            return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
          });
    return candidates.firstOrNull;
  }

  /// Ordina le opere di un piano con percorso circolare (nearest-neighbor dal punto di accesso).
  static List<Artwork> _orderFloorLoop(
    List<Artwork> items,
    double startX,
    double startY,
  ) {
    if (items.length <= 1) return List<Artwork>.from(items);
    final remaining = List<Artwork>.from(items);
    final ordered = <Artwork>[];
    var cx = startX;
    var cy = startY;

    while (remaining.isNotEmpty) {
      remaining.sort(
        (a, b) => _dist(
          cx,
          cy,
          a.mapX,
          a.mapY,
        ).compareTo(_dist(cx, cy, b.mapX, b.mapY)),
      );
      final next = remaining.removeAt(0);
      ordered.add(next);
      cx = next.mapX;
      cy = next.mapY;
    }
    return ordered;
  }

  static CircularTourResult buildCircularTour({
    required List<Artwork> allArtworks,
    required int? minutesBudget, // 30, 60, 120, oppure null = visita completa
    Set<int> mustIncludeIds = const {},
  }) {
    final exhibited = allArtworks
        .where((a) => a.isExhibited && a.hasMappedLocation)
        .toList();
    final unavailable = allArtworks
        .where(
          (a) =>
              !a.isExhibited &&
              (!a.room.contains('(Open Data)') ||
                  mustIncludeIds.contains(a.id)),
        )
        .toList();

    // Budget target (~6 minuti a tappa, minimo 5 tappe)
    final targetCount = switch (minutesBudget) {
      null => exhibited.length,
      <= 30 => 5,
      <= 60 => 10,
      <= 120 => 20,
      _ => math.min(exhibited.length, (minutesBudget / 6).round()),
    };

    // Tra le opere mappate, precedenza alle tappe già scelte dal visitatore.
    final prioritized = List<Artwork>.from(exhibited)
      ..sort((a, b) {
        int rank(Artwork x) {
          if (mustIncludeIds.contains(x.id)) return 0;
          return 1;
        }

        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        return a.id.compareTo(b.id);
      });

    final chosen = prioritized.take(targetCount).toList();

    // Ordine circolare per ciascun livello partendo dal punto di ingresso/scalone reale
    final lvl0 = _orderFloorLoop(
      chosen.where((a) => a.floor == 0).toList(),
      0.145, // Ingresso Piazza Museo
      0.910,
    );
    final lvl1 = _orderFloorLoop(
      chosen.where((a) => a.floor == 1).toList(),
      0.480, // Scalone Livello 1
      0.620,
    );
    final lvl2 = _orderFloorLoop(
      chosen.where((a) => a.floor == 2).toList(),
      0.500, // Salone della Meridiana / Scalone Livello 2
      0.220,
    );

    final orderedAll = [...lvl0, ...lvl1, ...lvl2];
    final estMinutes = minutesBudget ?? math.max(90, orderedAll.length * 3);
    final title = switch (minutesBudget) {
      null => 'Giro completo (${orderedAll.length} opere)',
      30 => 'Giro circolare · 30 min',
      60 => 'Giro circolare · 1 ora',
      120 => 'Giro circolare · 2 ore',
      _ => 'Giro circolare · $minutesBudget min',
    };

    return CircularTourResult(
      title: title,
      stops: orderedAll,
      unavailableWarnings: unavailable,
      estimatedMinutes: estMinutes,
    );
  }

  /// Risolve una sequenza di ID senza riordinarla.
  /// L'ordine della sorgente (ad esempio l'audioguida ufficiale) è autorevole.
  static List<Artwork> resolveInSourceOrder({
    required List<int> orderedIds,
    required Iterable<Artwork> catalog,
  }) {
    final byId = <int, Artwork>{for (final artwork in catalog) artwork.id: artwork};
    final seen = <int>{};
    return [
      for (final id in orderedIds)
        if (seen.add(id) && byId.containsKey(id)) byId[id]!,
    ];
  }

  /// Costruisce un sotto-percorso contiguo della guida ufficiale.
  /// I preferiti possono essere inclusi, ma il risultato resta sempre
  /// ordinato secondo orderedArtworkIds.
  static CircularTourResult buildOrderedTour({
    required List<Artwork> allArtworks,
    required List<int> orderedArtworkIds,
    required int? minutesBudget,
    Set<int> mustIncludeIds = const {},
  }) {
    final byId = <int, Artwork>{for (final artwork in allArtworks) artwork.id: artwork};
    final targetCount = switch (minutesBudget) {
      null => orderedArtworkIds.length,
      <= 30 => 5,
      <= 60 => 10,
      <= 120 => 20,
      _ => math.min(orderedArtworkIds.length, (minutesBudget / 6).round()),
    };

    // I tour brevi sono finestre contigue della playlist: non uniamo preferiti
    // lontani tra loro, perché questo creerebbe salti narrativi non dichiarati.
    final boundedCount = targetCount.clamp(0, orderedArtworkIds.length).toInt();
    var windowStart = 0;
    if (boundedCount > 0 && mustIncludeIds.isNotEmpty &&
        minutesBudget != null) {
      var bestMatches = -1;
      var bestCenterDistance = double.infinity;
      for (var start = 0;
          start <= orderedArtworkIds.length - boundedCount;
          start++) {
        final window = orderedArtworkIds.skip(start).take(boundedCount).toList();
        final matches = window.where(mustIncludeIds.contains).length;
        final center = start + (boundedCount - 1) / 2;
        final centerDistance = window
            .where(mustIncludeIds.contains)
            .map((id) => (orderedArtworkIds.indexOf(id) - center).abs())
            .fold<double>(0, (sum, distance) => sum + distance);
        if (matches > bestMatches ||
            (matches == bestMatches && centerDistance < bestCenterDistance)) {
          bestMatches = matches;
          bestCenterDistance = centerDistance;
          windowStart = start;
        }
      }
    }
    final selectedInSourceOrder = orderedArtworkIds
        .skip(windowStart)
        .take(boundedCount)
        .toList(growable: false);
    // Le tappe indisponibili restano nella sequenza canonica: non vengono
    // eliminate dal percorso, ma marcate e spiegate nella UI.
    final stops = resolveInSourceOrder(
      orderedIds: selectedInSourceOrder,
      catalog: allArtworks,
    );
    final unavailable = <Artwork>[];
    for (final id in selectedInSourceOrder) {
      final artwork = byId[id];
      if (artwork != null &&
          (!artwork.isExhibited || !artwork.hasMappedLocation)) {
        unavailable.add(artwork);
      }
    }

    final estimated = minutesBudget ??
        math.max(180, (stops.length - unavailable.length) * 4);
    final title = minutesBudget == null
        ? 'Audioguida ufficiale MANN · completa'
        : 'Audioguida ufficiale MANN · $minutesBudget min';

    return CircularTourResult(
      title: title,
      stops: stops,
      unavailableWarnings: unavailable,
      estimatedMinutes: estimated,
    );
  }

}

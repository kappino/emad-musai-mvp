/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import '../models/artwork.dart';

/// Centralizes the curator catalog predicates so counts and visible results
/// always use the same rules.
abstract final class CuratorCatalog {
  static const all = 'all';
  static const enrich = 'enrich';
  static const unavailable = 'unavailable';
  static const unmapped = 'unmapped';

  static bool needsEnrichment(Artwork artwork) =>
      artwork.room.contains('(Open Data)') ||
      artwork.description.trim().length < 140;

  static List<Artwork> filter({
    required List<Artwork> artworks,
    required String filter,
    String query = '',
  }) {
    final normalizedQuery = query.trim().toLowerCase();

    return artworks.where((artwork) {
      if (!_matchesFilter(artwork, filter)) return false;
      if (normalizedQuery.isEmpty) return true;

      return artwork.title.toLowerCase().contains(normalizedQuery) ||
          artwork.room.toLowerCase().contains(normalizedQuery) ||
          artwork.code.toLowerCase().contains(normalizedQuery) ||
          artwork.artist.toLowerCase().contains(normalizedQuery);
    }).toList(growable: false);
  }

  static int count({
    required List<Artwork> artworks,
    required String filter,
  }) {
    if (filter == all) return artworks.length;
    return artworks.where((artwork) => _matchesFilter(artwork, filter)).length;
  }

  static bool _matchesFilter(Artwork artwork, String filter) => switch (filter) {
    all => true,
    enrich => needsEnrichment(artwork),
    unavailable => !artwork.isExhibited,
    unmapped => artwork.needsPlacement,
    _ => true,
  };
}

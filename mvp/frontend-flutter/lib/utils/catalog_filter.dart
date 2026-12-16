/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import '../models/artwork.dart';

/// Pure catalog filtering. The museum scope comes from the active catalog;
/// floor and text criteria are applied without changing source order.
abstract final class CatalogFilter {
  static List<Artwork> apply({
    required Iterable<Artwork> artworks,
    required String museumId,
    int? floor,
    String query = '',
  }) {
    final normalizedQuery = query.trim().toLowerCase();

    return artworks.where((artwork) {
      if (artwork.museumId != museumId) return false;
      if (floor != null && artwork.floor != floor) return false;
      if (normalizedQuery.isEmpty) return true;

      return artwork.title.toLowerCase().contains(normalizedQuery) ||
          artwork.artist.toLowerCase().contains(normalizedQuery) ||
          artwork.room.toLowerCase().contains(normalizedQuery) ||
          artwork.code.toLowerCase().contains(normalizedQuery);
    }).toList(growable: false);
  }
}

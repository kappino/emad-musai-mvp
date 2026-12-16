/// Funzioni pure di filtraggio del catalogo: applicano criteri testuali, piano e museo senza alterare l'ordine originale.


import '../models/artwork.dart';

/// Il filtro del museo deriva dal catalogo attivo;
/// i criteri relativi al piano e al testo non modificano l'ordine dei risultati.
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

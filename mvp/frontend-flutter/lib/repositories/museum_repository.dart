import '../models/artwork.dart';

class RepositoryException implements Exception {
  final String message;
  final int statusCode;

  const RepositoryException(this.message, {this.statusCode = 0});

  @override
  String toString() => message;
}

/// Repository Pattern: interfaccia unica per confrontare FastAPI self-hosted vs Supabase.
abstract class MuseumRepository {
  String get backendLabel;

  Future<List<Artwork>> getArtworks({int? floor, String? query});

  Future<FocusRoute> buildRoute(List<int> artworkIds);

  Future<GuideAnswer> askGuide({
    required Artwork artwork,
    required String question,
    required String language,
    required String tone,
  });

  // --- Area Curatore ---
  Future<String?> restoreCuratorEmail();
  Future<String> loginCurator(String email, String password);
  Future<void> logoutCurator();

  Future<Artwork> saveArtwork(Artwork artwork, {bool isNew = false});

  Future<CuratorDraft> generateCuratorDraft({
    required String title,
    required String artist,
    required String period,
    required String rawNotes,
  });

  Future<List<ArtworkDoubts>> getCuratorDoubts();

  Future<String> synthesizeDoubts(int artworkId);
}

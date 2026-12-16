/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


import '../models/artwork.dart';
import '../models/map_graph.dart';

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

  Future<List<Artwork>> getArtworks({
    String museumId = 'mann',
    int? floor,
    String? query,
  });

  Future<FocusRoute> buildRoute(List<int> artworkIds);

  Future<GuideAnswer> askGuide({
    required Artwork artwork,
    required String question,
    required String language,
    required String tone,
    String? tourTitle,
    List<int>? tourStopIds,
    List<GuideAnswer> history = const [],
  });

  Future<String> narrateTourStop({
    required Artwork artwork,
    Artwork? nextArtwork,
    required int stepIndex,
    required int totalSteps,
    required String tourTitle,
    required String language,
    required String tone,
  });

  // --- Area Curatore ---
  String? get curatorMuseumId;
  Future<String?> restoreCuratorEmail();
  Future<String> loginCurator(String email, String password);
  Future<void> logoutCurator();

  Future<Artwork> saveArtwork(Artwork artwork, {bool isNew = false});

  Future<Artwork> updateArtworkStatus(
    int artworkId, {
    required String status,
    required String note,
  });

  Future<CuratorDraft> generateCuratorDraft({
    required String title,
    required String artist,
    required String period,
    required String rawNotes,
  });

  Future<List<ArtworkDoubts>> getCuratorDoubts();

  Future<CuratorReport> getCuratorReport();

  Future<String> synthesizeDoubts(int artworkId);

  // --- Percorsi curati stackabili ---
  Future<List<CuratedTour>> getTours({String museumId = 'mann'});

  Future<CustomTourPlan> buildCustomVoiceTour({
    required String museumId,
    required String requestText,
    String language = 'it',
  });

  Future<CuratedTour> createTour({
    String museumId = 'mann',
    required String title,
    required String category,
    required String description,
    required int estimatedMinutes,
    required List<int> artworkIds,
  });

  Future<void> deleteTour(int tourId);

  // --- Assistente conversazionale globale in-app ---
  Future<AssistantReply> chatAssistant({
    required String museumId,
    required String message,
    String language = 'it',
  });

  // --- Connettore Open Data & AI Tour Draft (Curatore) ---
  Future<Map<String, dynamic>> previewOpenData({
    String qid = '',
    int limit = 30,
  });

  Future<Map<String, dynamic>> importOpenData(List<Map<String, dynamic>> items);

  Future<Map<String, dynamic>> aiDraftTour(String prompt);

  // --- Spatial CMS (Mappa & Nodi Curatore) ---
  Future<MapGraph> getCuratorMapGraph();

  Future<MapNode> createMapNode({
    required int floor,
    required String label,
    required String nodeType,
    required double x,
    required double y,
    double radius = 0.05,
    String nodeKey = '',
  });

  Future<void> deleteMapNode(int nodeId);

  Future<MapEdge> createMapEdge({
    required int fromNodeId,
    required int toNodeId,
    required double weight,
    bool requiresStairs = false,
  });

  Future<void> deleteMapEdge(int edgeId);

  Future<MapGraph> seedMapFromCatalog();
}

/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


class Artwork {
  final int id;
  final String museumId;
  final String code;
  final String title;
  final String artist;
  final String period;
  final int floor;
  final String floorLabel;
  final String room;
  final int roomOrder;
  final double mapX;
  final double mapY;
  final String status; // exhibited | on_loan | restoration
  final String statusNote;
  final String summary;
  final String description;
  final String imageUrl;
  final DateTime updatedAt;

  const Artwork({
    required this.id,
    this.museumId = 'mann',
    required this.code,
    required this.title,
    required this.artist,
    required this.period,
    required this.floor,
    required this.floorLabel,
    required this.room,
    required this.roomOrder,
    required this.mapX,
    required this.mapY,
    required this.status,
    required this.statusNote,
    required this.summary,
    required this.description,
    required this.imageUrl,
    required this.updatedAt,
  });

  bool get isExhibited => status == 'exhibited';

  /// Coordinate diverse dal sentinel centrale usato per le opere non mappate.
  bool get hasMappedLocation => mapX != 0.5 || mapY != 0.5;

  /// Una sala Open Data è una proposta da verificare, non una collocazione certa.
  bool get hasVerifiedRoom {
    final value = room.trim().toLowerCase();
    return value.isNotEmpty &&
        !value.contains('(open data)') &&
        !value.startsWith('da posizionare') &&
        !value.startsWith('sala da verificare');
  }

  bool get needsPlacement => !hasVerifiedRoom || !hasMappedLocation;

  bool get canSuggestAsReplacement =>
      isExhibited && hasMappedLocation && hasVerifiedRoom;

  String get statusLabel => switch (status) {
    'exhibited' => 'Esposta',
    'on_loan' => 'In prestito',
    'restoration' => 'In restauro',
    _ => status,
  };

  factory Artwork.fromJson(Map<String, dynamic> j) => Artwork(
    id: (j['id'] as num).toInt(),
    museumId: (j['museum_id'] ?? 'mann') as String,
    code: (j['code'] ?? '') as String,
    title: (j['title'] ?? '') as String,
    artist: (j['artist'] ?? '') as String,
    period: (j['period'] ?? '') as String,
    floor: (j['floor'] as num?)?.toInt() ?? 0,
    floorLabel: (j['floor_label'] ?? 'Piano Terra') as String,
    room: (j['room'] ?? '') as String,
    roomOrder: (j['room_order'] as num?)?.toInt() ?? 1,
    mapX: (j['map_x'] as num?)?.toDouble() ?? 0.5,
    mapY: (j['map_y'] as num?)?.toDouble() ?? 0.5,
    status: (j['status'] ?? 'exhibited') as String,
    statusNote: (j['status_note'] ?? '') as String,
    summary: (j['summary'] ?? '') as String,
    description: (j['description'] ?? '') as String,
    imageUrl: (j['image_url'] ?? '') as String,
    updatedAt:
        DateTime.tryParse((j['updated_at'] ?? '').toString()) ?? DateTime.now(),
  );

  Map<String, dynamic> toUpsertJson() => {
    'code': code,
    'title': title,
    'artist': artist,
    'period': period,
    'floor': floor,
    'floor_label': floorLabel,
    'room': room,
    'room_order': roomOrder,
    'map_x': mapX,
    'map_y': mapY,
    'status': status,
    'status_note': statusNote,
    'summary': summary,
    'description': description,
    'image_url': imageUrl,
  };
}

class RouteStop {
  final int step;
  final Artwork artwork;
  final bool available;
  final String warning;

  const RouteStop({
    required this.step,
    required this.artwork,
    required this.available,
    required this.warning,
  });

  factory RouteStop.fromJson(Map<String, dynamic> j) => RouteStop(
    step: (j['step'] as num).toInt(),
    artwork: Artwork.fromJson((j['artwork'] as Map).cast<String, dynamic>()),
    available: j['available'] == true,
    warning: (j['warning'] ?? '') as String,
  );
}

class FocusRoute {
  final int totalSelected;
  final int availableCount;
  final int unavailableCount;
  final int estimatedMinutes;
  final List<RouteStop> stops;

  const FocusRoute({
    required this.totalSelected,
    required this.availableCount,
    required this.unavailableCount,
    required this.estimatedMinutes,
    required this.stops,
  });

  factory FocusRoute.fromJson(Map<String, dynamic> j) => FocusRoute(
    totalSelected: (j['total_selected'] as num).toInt(),
    availableCount: (j['available_count'] as num).toInt(),
    unavailableCount: (j['unavailable_count'] as num).toInt(),
    estimatedMinutes: (j['estimated_minutes'] as num).toInt(),
    stops: ((j['stops'] as List?) ?? const [])
        .map((e) => RouteStop.fromJson((e as Map).cast<String, dynamic>()))
        .toList(),
  );
}

class GuideAnswer {
  final String question;
  final String answer;
  final String language;
  final String tone;
  final String llmProvider;
  final String llmModel;
  final int latencyMs;

  const GuideAnswer({
    required this.question,
    required this.answer,
    required this.language,
    required this.tone,
    required this.llmProvider,
    required this.llmModel,
    required this.latencyMs,
  });

  factory GuideAnswer.fromJson(Map<String, dynamic> j) => GuideAnswer(
    question: (j['question'] ?? '') as String,
    answer: (j['answer'] ?? '') as String,
    language: (j['language'] ?? 'it') as String,
    tone: (j['tone'] ?? 'standard') as String,
    llmProvider: (j['llm_provider'] ?? '') as String,
    llmModel: (j['llm_model'] ?? '') as String,
    latencyMs: (j['latency_ms'] as num?)?.toInt() ?? 0,
  );
}

class CuratorDraft {
  final String summary;
  final String description;
  final String llmProvider;
  final String llmModel;
  final int latencyMs;

  const CuratorDraft({
    required this.summary,
    required this.description,
    required this.llmProvider,
    required this.llmModel,
    required this.latencyMs,
  });

  factory CuratorDraft.fromJson(Map<String, dynamic> j) => CuratorDraft(
    summary: (j['summary'] ?? '') as String,
    description: (j['description'] ?? '') as String,
    llmProvider: (j['llm_provider'] ?? '') as String,
    llmModel: (j['llm_model'] ?? '') as String,
    latencyMs: (j['latency_ms'] as num?)?.toInt() ?? 0,
  );
}

class VisitorQuestion {
  final int id;
  final int artworkId;
  final String question;
  final String answer;
  final String language;
  final String tone;
  final bool isGap;
  final DateTime createdAt;

  const VisitorQuestion({
    required this.id,
    required this.artworkId,
    required this.question,
    required this.answer,
    required this.language,
    required this.tone,
    this.isGap = false,
    required this.createdAt,
  });

  factory VisitorQuestion.fromJson(Map<String, dynamic> j) => VisitorQuestion(
    id: (j['id'] as num).toInt(),
    artworkId: (j['artwork_id'] as num).toInt(),
    question: (j['question'] ?? '') as String,
    answer: (j['answer'] ?? '') as String,
    language: (j['language'] ?? 'it') as String,
    tone: (j['tone'] ?? 'standard') as String,
    isGap: (j['is_gap'] as bool?) ?? false,
    createdAt:
        DateTime.tryParse((j['created_at'] ?? '').toString()) ?? DateTime.now(),
  );
}

class ArtworkDoubts {
  final int artworkId;
  final String artworkTitle;
  final String room;
  final String status;
  final int questionsCount;
  final int gapsCount;
  final List<VisitorQuestion> recentQuestions;

  const ArtworkDoubts({
    required this.artworkId,
    required this.artworkTitle,
    required this.room,
    required this.status,
    required this.questionsCount,
    this.gapsCount = 0,
    required this.recentQuestions,
  });

  factory ArtworkDoubts.fromJson(Map<String, dynamic> j) => ArtworkDoubts(
    artworkId: (j['artwork_id'] as num).toInt(),
    artworkTitle: (j['artwork_title'] ?? '') as String,
    room: (j['room'] ?? '') as String,
    status: (j['status'] ?? 'exhibited') as String,
    questionsCount: (j['questions_count'] as num).toInt(),
    gapsCount: (j['gaps_count'] as num?)?.toInt() ?? 0,
    recentQuestions: ((j['recent_questions'] as List?) ?? const [])
        .map(
          (e) => VisitorQuestion.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList(),
  );
}

class CuratedTour {
  final int id;
  final String title;
  final String category; // Collezione | Piano | Tema
  final String description;
  final int estimatedMinutes;
  final List<int> artworkIds;

  const CuratedTour({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    required this.estimatedMinutes,
    required this.artworkIds,
  });

  factory CuratedTour.fromJson(Map<String, dynamic> j) => CuratedTour(
    id: (j['id'] as num).toInt(),
    title: (j['title'] ?? '') as String,
    category: (j['category'] ?? 'Collezione') as String,
    description: (j['description'] ?? '') as String,
    estimatedMinutes: (j['estimated_minutes'] as num?)?.toInt() ?? 25,
    artworkIds: ((j['artwork_ids'] as List?) ?? const [])
        .map((e) => (e as num).toInt())
        .toList(),
  );
}

class AssistantArtworkRef {
  final int id;
  final String title;
  final String room;
  final String floorLabel;
  final String status;

  const AssistantArtworkRef({
    required this.id,
    required this.title,
    required this.room,
    required this.floorLabel,
    required this.status,
  });

  factory AssistantArtworkRef.fromJson(Map<String, dynamic> j) =>
      AssistantArtworkRef(
        id: (j['id'] as num).toInt(),
        title: (j['title'] ?? '') as String,
        room: (j['room'] ?? '') as String,
        floorLabel: (j['floor_label'] ?? '') as String,
        status: (j['status'] ?? 'exhibited') as String,
      );
}

class AssistantReply {
  final String userMessage;
  final String reply;
  final List<AssistantArtworkRef> suggestedArtworks;
  final int latencyMs;

  const AssistantReply({
    required this.userMessage,
    required this.reply,
    required this.suggestedArtworks,
    required this.latencyMs,
  });
}

class CuratorReport {
  final String museumId;
  final String generatedAt;
  final int totalArtworks;
  final int exhibitedArtworks;
  final int unavailableArtworks;
  final int enrichedArtworks;
  final int totalQuestions;
  final int totalGaps;
  final double gapRatePct;
  final int unaskedExhibitedArtworks;
  final Map<String, int> languagesBreakdown;
  final Map<String, int> tonesBreakdown;
  final List<({int artworkId, String title, String room, int questions, int gaps})>
  topArtworks;
  final List<({int artworkId, String title, String room, String question, String lang})>
  topGaps;

  const CuratorReport({
    required this.museumId,
    required this.generatedAt,
    required this.totalArtworks,
    required this.exhibitedArtworks,
    required this.unavailableArtworks,
    required this.enrichedArtworks,
    required this.totalQuestions,
    required this.totalGaps,
    required this.gapRatePct,
    required this.unaskedExhibitedArtworks,
    required this.languagesBreakdown,
    required this.tonesBreakdown,
    required this.topArtworks,
    required this.topGaps,
  });

  factory CuratorReport.fromJson(Map<String, dynamic> j) => CuratorReport(
    museumId: (j['museum_id'] ?? 'mann') as String,
    generatedAt: (j['generated_at'] ?? '') as String,
    totalArtworks: (j['total_artworks'] as num?)?.toInt() ?? 0,
    exhibitedArtworks: (j['exhibited_artworks'] as num?)?.toInt() ?? 0,
    unavailableArtworks: (j['unavailable_artworks'] as num?)?.toInt() ?? 0,
    enrichedArtworks: (j['enriched_artworks'] as num?)?.toInt() ?? 0,
    totalQuestions: (j['total_questions'] as num?)?.toInt() ?? 0,
    totalGaps: (j['total_gaps'] as num?)?.toInt() ?? 0,
    gapRatePct: (j['gap_rate_pct'] as num?)?.toDouble() ?? 0,
    unaskedExhibitedArtworks:
        (j['unasked_exhibited_artworks'] as num?)?.toInt() ?? 0,
    languagesBreakdown: ((j['languages_breakdown'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k.toString(), (v as num).toInt()),
    ),
    tonesBreakdown: ((j['tones_breakdown'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k.toString(), (v as num).toInt()),
    ),
    topArtworks: ((j['top_artworks'] as List?) ?? const []).map((e) {
      final m = (e as Map).cast<String, dynamic>();
      return (
        artworkId: (m['artwork_id'] as num).toInt(),
        title: (m['title'] ?? '') as String,
        room: (m['room'] ?? '') as String,
        questions: (m['questions_count'] as num?)?.toInt() ?? 0,
        gaps: (m['gaps_count'] as num?)?.toInt() ?? 0,
      );
    }).toList(),
    topGaps: ((j['top_gaps'] as List?) ?? const []).map((e) {
      final m = (e as Map).cast<String, dynamic>();
      return (
        artworkId: (m['artwork_id'] as num).toInt(),
        title: (m['artwork_title'] ?? '') as String,
        room: (m['room'] ?? '') as String,
        question: (m['question'] ?? '') as String,
        lang: (m['language'] ?? 'it') as String,
      );
    }).toList(),
  );
}

class CustomTourPlan {
  final String title;
  final String tone;
  final int estimatedMinutes;
  final String rationale;
  final List<int> artworkIds;

  const CustomTourPlan({
    required this.title,
    required this.tone,
    required this.estimatedMinutes,
    required this.rationale,
    required this.artworkIds,
  });

  factory CustomTourPlan.fromJson(Map<String, dynamic> j) => CustomTourPlan(
    title: (j['title'] ?? 'Percorso su misura') as String,
    tone: (j['tone'] ?? 'standard') as String,
    estimatedMinutes: (j['estimated_minutes'] as num?)?.toInt() ?? 35,
    rationale: (j['rationale'] ?? '') as String,
    artworkIds: ((j['artwork_ids'] as List?) ?? const [])
        .map((e) => (e as num).toInt())
        .toList(),
  );
}

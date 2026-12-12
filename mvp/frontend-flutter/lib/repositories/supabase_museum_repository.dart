import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../models/artwork.dart';
import 'museum_repository.dart';

/// Implementazione BaaS (Supabase Postgres + Groq client-side, stile L8/api)
/// per confronto diretto con FastApiMuseumRepository.
class SupabaseMuseumRepository implements MuseumRepository {
  SupabaseClient get _sb => Supabase.instance.client;

  @override
  String get backendLabel => 'Supabase BaaS';

  Future<({String text, int latencyMs})> _callGroq(
    String systemPrompt,
    String userPrompt,
  ) async {
    final sw = Stopwatch()..start();
    if (AppConfig.groqApiKey.isEmpty) {
      return (
        text: '[GROQ_API_KEY non passata via --dart-define]',
        latencyMs: 0,
      );
    }
    final res = await http
        .post(
          Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
          headers: {
            'Authorization': 'Bearer ${AppConfig.groqApiKey}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': AppConfig.groqModel,
            'temperature': 0.3,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {'role': 'user', 'content': userPrompt},
            ],
          }),
        )
        .timeout(AppConfig.timeout);
    sw.stop();
    if (res.statusCode != 200) {
      throw RepositoryException('Errore Groq (${res.statusCode})');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final text = (data['choices'][0]['message']['content'] ?? '')
        .toString()
        .trim();
    return (text: text, latencyMs: sw.elapsedMilliseconds);
  }

  @override
  Future<List<Artwork>> getArtworks({
    String museumId = 'mann',
    int? floor,
    String? query,
  }) async {
    if (museumId != 'mann') return [];
    var req = _sb.from('artworks').select();
    if (floor != null) req = req.eq('floor', floor);
    if (query != null && query.trim().isNotEmpty) {
      req = req.ilike('title', '%${query.trim()}%');
    }
    final rows = await req
        .order('floor', ascending: true)
        .order('room_order', ascending: true);
    return (rows as List)
        .map((e) => Artwork.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<FocusRoute> buildRoute(List<int> artworkIds) async {
    final all = await getArtworks();
    final selected = all.where((a) => artworkIds.contains(a.id)).toList();
    final stops = <RouteStop>[];
    var step = 0;
    var available = 0;
    for (final art in selected) {
      final ok = art.isExhibited && art.hasMappedLocation;
      if (ok) {
        available++;
        step++;
      }
      stops.add(
        RouteStop(
          step: ok ? step : 0,
          artwork: art,
          available: ok,
          warning: ok
              ? ''
              : art.isExhibited
              ? 'Posizione in planimetria da verificare.'
              : (art.statusNote.isNotEmpty
                    ? art.statusNote
                    : 'Opera non esposta (${art.statusLabel}).'),
        ),
      );
    }
    return FocusRoute(
      totalSelected: stops.length,
      availableCount: available,
      unavailableCount: stops.length - available,
      estimatedMinutes: available * 8 < 10 ? 10 : available * 8,
      stops: stops,
    );
  }

  @override
  Future<GuideAnswer> askGuide({
    required Artwork artwork,
    required String question,
    required String language,
    required String tone,
  }) async {
    final sys =
        'Sei MusAI, guida del MANN di Napoli. Rispondi in lingua "$language" con tono "$tone" '
        'basandoti solo su: ${artwork.title} (${artwork.artist}, ${artwork.period}), '
        '${artwork.floorLabel} ${artwork.room}, stato: ${artwork.statusLabel} ${artwork.statusNote}. '
        'Scheda: ${artwork.description}';
    final llm = await _callGroq(sys, question);
    await _sb.from('visitor_questions').insert({
      'artwork_id': artwork.id,
      'question': question,
      'answer': llm.text,
      'language': language,
      'tone': tone,
      'llm_provider': 'groq-client',
      'llm_model': AppConfig.groqModel,
      'latency_ms': llm.latencyMs,
    });
    return GuideAnswer(
      question: question,
      answer: llm.text,
      language: language,
      tone: tone,
      llmProvider: 'groq-client',
      llmModel: AppConfig.groqModel,
      latencyMs: llm.latencyMs,
    );
  }

  @override
  Future<String?> restoreCuratorEmail() async => _sb.auth.currentUser?.email;

  @override
  Future<String> loginCurator(String email, String password) async {
    final res = await _sb.auth.signInWithPassword(
      email: email,
      password: password,
    );
    return res.user?.email ?? email;
  }

  @override
  Future<void> logoutCurator() async => _sb.auth.signOut();

  @override
  Future<Artwork> saveArtwork(Artwork artwork, {bool isNew = false}) async {
    if (artwork.museumId != 'mann') {
      throw const RepositoryException(
        'Il catalogo Supabase include solo il MANN.',
      );
    }
    final payload = artwork.toUpsertJson();
    final row = isNew
        ? await _sb.from('artworks').insert(payload).select().single()
        : await _sb
              .from('artworks')
              .update(payload)
              .eq('id', artwork.id)
              .select()
              .single();
    return Artwork.fromJson(row);
  }

  @override
  Future<Artwork> updateArtworkStatus(
    int artworkId, {
    required String status,
    required String note,
  }) async {
    final row = await _sb
        .from('artworks')
        .update({
          'status': status,
          'status_note': status == 'exhibited' ? '' : note,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', artworkId)
        .select()
        .single();
    return Artwork.fromJson(row);
  }

  @override
  Future<CuratorDraft> generateCuratorDraft({
    required String title,
    required String artist,
    required String period,
    required String rawNotes,
  }) async {
    final llm = await _callGroq(
      'Sei un curatore museale. Rispondi SOLO con JSON {"summary":"...","description":"..."} in italiano.',
      'Titolo: $title\nAutore: $artist\nPeriodo: $period\nAppunti: $rawNotes',
    );
    var summary = llm.text;
    var description = llm.text;
    try {
      final j = jsonDecode(llm.text) as Map<String, dynamic>;
      summary = (j['summary'] ?? summary).toString();
      description = (j['description'] ?? description).toString();
    } catch (_) {}
    return CuratorDraft(
      summary: summary,
      description: description,
      llmProvider: 'groq-client',
      llmModel: AppConfig.groqModel,
      latencyMs: llm.latencyMs,
    );
  }

  @override
  Future<List<ArtworkDoubts>> getCuratorDoubts() async {
    final arts = await getArtworks();
    final qRows = await _sb
        .from('visitor_questions')
        .select()
        .order('id', ascending: false);
    final questions = (qRows as List)
        .map(
          (e) => VisitorQuestion.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();

    final list = arts.map((a) {
      final mine = questions.where((q) => q.artworkId == a.id).toList();
      return ArtworkDoubts(
        artworkId: a.id,
        artworkTitle: a.title,
        room: a.room,
        status: a.status,
        questionsCount: mine.length,
        recentQuestions: mine.take(10).toList(),
      );
    }).toList();
    list.sort((a, b) => b.questionsCount.compareTo(a.questionsCount));
    return list;
  }

  @override
  Future<String> synthesizeDoubts(int artworkId) async {
    final qRows = await _sb
        .from('visitor_questions')
        .select('question,language')
        .eq('artwork_id', artworkId)
        .limit(25);
    final joined = (qRows as List)
        .map((r) => '- [${r['language']}] ${r['question']}')
        .join('\n');
    final llm = await _callGroq(
      'Sintetizza in italiano i 2-3 dubbi ricorrenti dei visitatori e suggerisci come migliorare la scheda (max 120 parole).',
      joined,
    );
    return llm.text;
  }

  final List<CuratedTour> _localTours = [];

  @override
  Future<List<CuratedTour>> getTours({String museumId = 'mann'}) async =>
      List.unmodifiable(_localTours);

  @override
  Future<CuratedTour> createTour({
    String museumId = 'mann',
    required String title,
    required String category,
    required String description,
    required int estimatedMinutes,
    required List<int> artworkIds,
  }) async {
    final tour = CuratedTour(
      id: DateTime.now().millisecondsSinceEpoch,
      title: title,
      category: category,
      description: description,
      estimatedMinutes: estimatedMinutes,
      artworkIds: artworkIds,
    );
    _localTours.add(tour);
    return tour;
  }

  @override
  Future<void> deleteTour(int tourId) async {
    _localTours.removeWhere((t) => t.id == tourId);
  }

  @override
  Future<AssistantReply> chatAssistant({
    required String museumId,
    required String message,
    String language = 'it',
  }) async {
    final llm = await _callGroq(
      'Sei l\'assistente del museo ($museumId). Rispondi in modo breve e pratico in $language.',
      message,
    );
    return AssistantReply(
      userMessage: message,
      reply: llm.text,
      suggestedArtworks: const [],
      latencyMs: llm.latencyMs,
    );
  }
}

/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/artwork.dart';
import '../models/map_graph.dart';
import 'museum_repository.dart';

class FastApiMuseumRepository implements MuseumRepository {
  static const _tokenKey = 'musai_fastapi_token';

  final http.Client _client = http.Client();
  final Map<String, ({String etag, List<Artwork> artworks})> _catalogCache = {};
  final Map<String, String> _narrationCache = {};
  String? _token;
  String? _curatorMuseumId;

  @override
  String? get curatorMuseumId => _curatorMuseumId;

  @override
  String get backendLabel => 'FastAPI Self-Hosted';

  void clearCache() => _catalogCache.clear();

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async => _decode(await _send(method, path, query: query, body: body));

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? etag,
  }) async {
    var uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    final req = http.Request(method, uri);
    req.headers['Accept'] = 'application/json';
    if (etag != null) req.headers['If-None-Match'] = etag;
    if (_token != null) {
      req.headers['Authorization'] = 'Bearer $_token';
    }
    if (body != null) {
      req.headers['Content-Type'] = 'application/json; charset=utf-8';
      req.body = jsonEncode(body);
    }

    try {
      final streamed = await _client.send(req).timeout(AppConfig.timeout);
      return await http.Response.fromStream(streamed)
          .timeout(AppConfig.timeout);
    } on TimeoutException {
      throw const RepositoryException('Timeout connessione al server FastAPI.');
    } on SocketException {
      throw const RepositoryException(
        'Server FastAPI non raggiungibile. Verifica indirizzo e connessione.',
      );
    } on http.ClientException {
      throw const RepositoryException(
        'Errore di rete verso il server FastAPI.',
      );
    }
  }

  dynamic _decode(http.Response res) {
    if (res.statusCode == 204 || res.bodyBytes.isEmpty) {
      return null;
    }

    final decoded = jsonDecode(
      utf8.decode(res.bodyBytes, allowMalformed: true),
    );
    if (res.statusCode >= 400) {
      var msg = 'Errore server (${res.statusCode})';
      if (decoded is Map && decoded['detail'] is String) {
        msg = decoded['detail'] as String;
      }
      throw RepositoryException(msg, statusCode: res.statusCode);
    }
    return decoded;
  }

  @override
  Future<List<Artwork>> getArtworks({
    String museumId = 'mann',
    int? floor,
    String? query,
  }) async {
    museumId = museumId.trim().toLowerCase();
    final q = <String, String>{'museum_id': museumId};
    if (floor != null) q['floor'] = '$floor';
    if (query != null && query.trim().isNotEmpty) q['q'] = query.trim();
    final fullCatalog = q.length == 1;
    final cached = fullCatalog ? _catalogCache[museumId] : null;
    final res = await _send(
      'GET',
      '/api/artworks',
      query: q,
      etag: cached?.etag,
    );
    if (res.statusCode == 304 && cached != null) return cached.artworks;
    final data = _decode(res) as List;
    final artworks = List<Artwork>.unmodifiable(
      data.map((e) => Artwork.fromJson((e as Map).cast<String, dynamic>())),
    );
    if (fullCatalog) {
      final etag = res.headers['etag'];
      if (etag == null) {
        _catalogCache.remove(museumId);
      } else {
        _catalogCache[museumId] = (etag: etag, artworks: artworks);
      }
    }
    return artworks;
  }

  @override
  Future<FocusRoute> buildRoute(List<int> artworkIds) async {
    final data = await _request(
      'POST',
      '/api/route',
      body: {'artwork_ids': artworkIds},
    ) as Map<String, dynamic>;
    return FocusRoute.fromJson(data);
  }

  @override
  Future<GuideAnswer> askGuide({
    required Artwork artwork,
    required String question,
    required String language,
    required String tone,
    String? tourTitle,
    List<int>? tourStopIds,
    List<GuideAnswer> history = const [],
  }) async {
    final payload = <String, dynamic>{
      'question': question,
      'language': language,
      'tone': tone,
      if (tourStopIds != null && tourStopIds.isNotEmpty)
        'tour': {'title': tourTitle ?? '', 'stop_ids': tourStopIds},
      if (history.isNotEmpty)
        'history': [
          for (final turn in history.skip(
            history.length > 3 ? history.length - 3 : 0,
          ))
            {'question': turn.question, 'answer': turn.answer},
        ],
      if (AppConfig.llmProviderOverride != null)
        'provider': AppConfig.llmProviderOverride,
      if (AppConfig.llmModelOverride != null)
        'model': AppConfig.llmModelOverride,
    };
    final data = await _request(
      'POST',
      '/api/artworks/${artwork.id}/ask',
      body: payload,
    ) as Map<String, dynamic>;
    return GuideAnswer.fromJson(data);
  }

  @override
  Future<String> narrateTourStop({
    required Artwork artwork,
    Artwork? nextArtwork,
    required int stepIndex,
    required int totalSteps,
    required String tourTitle,
    required String language,
    required String tone,
  }) async {
    final cacheKey =
        '${artwork.id}_${nextArtwork?.id ?? 0}_${language}_$tone';
    final cached = _narrationCache[cacheKey];
    if (cached != null) return cached;

    final payload = <String, dynamic>{
      'language': language,
      'tone': tone,
      'step_index': stepIndex,
      'total_steps': totalSteps,
      'tour_title': tourTitle,
      if (nextArtwork != null) 'next_artwork_id': nextArtwork.id,
      if (AppConfig.llmProviderOverride != null)
        'provider': AppConfig.llmProviderOverride,
      if (AppConfig.llmModelOverride != null)
        'model': AppConfig.llmModelOverride,
    };
    final data = await _request(
      'POST',
      '/api/artworks/${artwork.id}/narrate',
      body: payload,
    ) as Map<String, dynamic>;
    final narration = (data['narration'] as String? ?? '').trim();
    if (narration.isNotEmpty) {
      _narrationCache[cacheKey] = narration;
    }
    return narration;
  }

  @override
  Future<String?> restoreCuratorEmail() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_tokenKey);
    if (saved == null) return null;
    _token = saved;
    try {
      final data =
          await _request('GET', '/api/auth/me') as Map<String, dynamic>;
      _curatorMuseumId = (data['museum_id'] as String?)?.toLowerCase() ?? 'mann';
      return data['email'] as String?;
    } on RepositoryException catch (e) {
      if (e.statusCode == 401) {
        _token = null;
        _curatorMuseumId = null;
        await prefs.remove(_tokenKey);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> loginCurator(String email, String password) async {
    final data = await _request(
      'POST',
      '/api/auth/login',
      body: {'email': email, 'password': password},
    ) as Map<String, dynamic>;
    _token = data['token'] as String;
    final curator = data['curator'] as Map<String, dynamic>;
    _curatorMuseumId =
        (curator['museum_id'] as String?)?.toLowerCase() ?? 'mann';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, _token!);
    return curator['email'] as String;
  }

  @override
  Future<void> logoutCurator() async {
    try {
      await _request('POST', '/api/auth/logout');
    } catch (_) {}
    _token = null;
    _curatorMuseumId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  @override
  Future<Artwork> saveArtwork(Artwork artwork, {bool isNew = false}) async {
    final data =
        (isNew
                ? await _request(
                    'POST',
                    '/api/curator/artworks',
                    body: {
                      ...artwork.toUpsertJson(),
                      'museum_id': artwork.museumId,
                    },
                  )
                : await _request(
                    'PUT',
                    '/api/curator/artworks/${artwork.id}',
                    body: artwork.toUpsertJson(),
                  ))
            as Map<String, dynamic>;
    return Artwork.fromJson(data);
  }

  @override
  Future<Artwork> updateArtworkStatus(
    int artworkId, {
    required String status,
    required String note,
  }) async {
    final data = await _request(
      'PATCH',
      '/api/curator/artworks/$artworkId/availability',
      body: {'status': status, 'status_note': note},
    ) as Map<String, dynamic>;
    return Artwork.fromJson(data);
  }

  @override
  Future<CuratorDraft> generateCuratorDraft({
    required String title,
    required String artist,
    required String period,
    required String rawNotes,
  }) async {
    final data = await _request(
      'POST',
      '/api/curator/artworks/ai-draft',
      body: {
        'title': title,
        'artist': artist,
        'period': period,
        'raw_notes': rawNotes,
        if (AppConfig.llmProviderOverride != null)
          'provider': AppConfig.llmProviderOverride,
        if (AppConfig.llmModelOverride != null)
          'model': AppConfig.llmModelOverride,
      },
    ) as Map<String, dynamic>;
    return CuratorDraft.fromJson(data);
  }

  @override
  Future<List<ArtworkDoubts>> getCuratorDoubts() async {
    final data = await _request('GET', '/api/curator/doubts') as List;
    return data
        .map((e) => ArtworkDoubts.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<CuratorReport> getCuratorReport() async {
    final data =
        await _request('GET', '/api/curator/report') as Map<String, dynamic>;
    return CuratorReport.fromJson(data);
  }

  @override
  Future<CustomTourPlan> buildCustomVoiceTour({
    required String museumId,
    required String requestText,
    String language = 'it',
  }) async {
    final data =
        await _request(
              'POST',
              '/api/tours/custom-plan',
              body: {
                'museum_id': museumId,
                'request_text': requestText,
                'language': language,
                if (AppConfig.llmProviderOverride != null)
                  'provider': AppConfig.llmProviderOverride,
                if (AppConfig.llmModelOverride != null)
                  'model': AppConfig.llmModelOverride,
              },
            )
            as Map<String, dynamic>;
    return CustomTourPlan.fromJson(data);
  }

  @override
  Future<String> synthesizeDoubts(int artworkId) async {
    final q = <String, String>{
      if (AppConfig.llmProviderOverride != null)
        'provider': AppConfig.llmProviderOverride!,
      if (AppConfig.llmModelOverride != null)
        'model': AppConfig.llmModelOverride!,
    };
    final data = await _request(
      'POST',
      '/api/curator/artworks/$artworkId/doubts-summary',
      query: q.isEmpty ? null : q,
    ) as Map<String, dynamic>;
    return data['synthesis'] as String;
  }

  @override
  Future<List<CuratedTour>> getTours({String museumId = 'mann'}) async {
    final data = await _request(
      'GET',
      '/api/tours',
      query: {'museum_id': museumId},
    ) as List;
    return data
        .map((e) => CuratedTour.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<CuratedTour> createTour({
    String museumId = 'mann',
    required String title,
    required String category,
    required String description,
    required int estimatedMinutes,
    required List<int> artworkIds,
  }) async {
    final data = await _request(
      'POST',
      '/api/tours',
      body: {
        'museum_id': museumId,
        'title': title,
        'category': category,
        'description': description,
        'estimated_minutes': estimatedMinutes,
        'artwork_ids': artworkIds,
      },
    ) as Map<String, dynamic>;
    return CuratedTour.fromJson(data);
  }

  @override
  Future<void> deleteTour(int tourId) async {
    await _request('DELETE', '/api/tours/$tourId');
  }

  @override
  Future<AssistantReply> chatAssistant({
    required String museumId,
    required String message,
    String language = 'it',
  }) async {
    final data = await _request(
      'POST',
      '/api/assistant/chat',
      body: {
        'museum_id': museumId,
        'message': message,
        'language': language,
        if (AppConfig.llmProviderOverride != null)
          'provider': AppConfig.llmProviderOverride,
        if (AppConfig.llmModelOverride != null)
          'model': AppConfig.llmModelOverride,
      },
    ) as Map<String, dynamic>;
    final refs = ((data['suggested_artworks'] as List?) ?? const [])
        .map(
          (e) =>
              AssistantArtworkRef.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();
    return AssistantReply(
      userMessage: message,
      reply: (data['reply'] ?? '') as String,
      suggestedArtworks: refs,
      latencyMs: (data['latency_ms'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<Map<String, dynamic>> previewOpenData({
    String qid = '',
    int limit = 30,
  }) async {
    return await _request(
          'POST',
          '/api/curator/opendata/preview',
          body: {'qid': qid, 'limit': limit},
        )
        as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> importOpenData(
    List<Map<String, dynamic>> items,
  ) async {
    return await _request(
          'POST',
          '/api/curator/opendata/import',
          body: {'items': items},
        )
        as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> aiDraftTour(String prompt) async {
    return await _request(
          'POST',
          '/api/tours/ai-draft',
          body: {'prompt': prompt},
        )
        as Map<String, dynamic>;
  }

  @override
  Future<MapGraph> getCuratorMapGraph() async {
    final data = await _request('GET', '/api/curator/map/graph')
        as Map<String, dynamic>;
    return MapGraph.fromJson(data);
  }

  @override
  Future<MapNode> createMapNode({
    required int floor,
    required String label,
    required String nodeType,
    required double x,
    required double y,
    double radius = 0.05,
    String nodeKey = '',
  }) async {
    final data = await _request(
          'POST',
          '/api/curator/map/nodes',
          body: {
            'floor': floor,
            'node_key': nodeKey,
            'label': label,
            'node_type': nodeType,
            'x': x,
            'y': y,
            'radius': radius,
          },
        )
        as Map<String, dynamic>;
    return MapNode.fromJson(data);
  }

  @override
  Future<void> deleteMapNode(int nodeId) async {
    await _request('DELETE', '/api/curator/map/nodes/$nodeId');
  }

  @override
  Future<MapEdge> createMapEdge({
    required int fromNodeId,
    required int toNodeId,
    required double weight,
    bool requiresStairs = false,
  }) async {
    final data = await _request(
          'POST',
          '/api/curator/map/edges',
          body: {
            'from_node_id': fromNodeId,
            'to_node_id': toNodeId,
            'weight': weight,
            'requires_stairs': requiresStairs,
          },
        )
        as Map<String, dynamic>;
    return MapEdge.fromJson(data);
  }

  @override
  Future<void> deleteMapEdge(int edgeId) async {
    await _request('DELETE', '/api/curator/map/edges/$edgeId');
  }

  @override
  Future<MapGraph> seedMapFromCatalog() async {
    final data = await _request('POST', '/api/curator/map/seed-from-catalog')
        as Map<String, dynamic>;
    return MapGraph.fromJson(data);
  }
}

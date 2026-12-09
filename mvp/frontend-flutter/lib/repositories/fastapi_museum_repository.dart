import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/artwork.dart';
import 'museum_repository.dart';

class FastApiMuseumRepository implements MuseumRepository {
  static const _tokenKey = 'musai_fastapi_token';

  final http.Client _client = http.Client();
  String? _token;

  @override
  String get backendLabel => 'FastAPI Self-Hosted';

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    var uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    final req = http.Request(method, uri);
    req.headers['Accept'] = 'application/json';
    if (_token != null) {
      req.headers['Authorization'] = 'Bearer $_token';
    }
    if (body != null) {
      req.headers['Content-Type'] = 'application/json; charset=utf-8';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      final streamed = await _client.send(req).timeout(AppConfig.timeout);
      res = await http.Response.fromStream(streamed).timeout(AppConfig.timeout);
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
  Future<List<Artwork>> getArtworks({int? floor, String? query}) async {
    final q = <String, String>{};
    if (floor != null) q['floor'] = '$floor';
    if (query != null && query.trim().isNotEmpty) q['q'] = query.trim();
    final data = await _request('GET', '/api/artworks', query: q) as List;
    return data
        .map((e) => Artwork.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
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
  }) async {
    final data = await _request(
      'POST',
      '/api/artworks/${artwork.id}/ask',
      body: {'question': question, 'language': language, 'tone': tone},
    ) as Map<String, dynamic>;
    return GuideAnswer.fromJson(data);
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
      return data['email'] as String?;
    } on RepositoryException catch (e) {
      if (e.statusCode == 401) {
        _token = null;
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, _token!);
    return (data['curator'] as Map)['email'] as String;
  }

  @override
  Future<void> logoutCurator() async {
    try {
      await _request('POST', '/api/auth/logout');
    } catch (_) {}
    _token = null;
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
                    body: artwork.toUpsertJson(),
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
  Future<String> synthesizeDoubts(int artworkId) async {
    final data = await _request(
      'POST',
      '/api/curator/artworks/$artworkId/doubts-summary',
    ) as Map<String, dynamic>;
    return data['synthesis'] as String;
  }
}

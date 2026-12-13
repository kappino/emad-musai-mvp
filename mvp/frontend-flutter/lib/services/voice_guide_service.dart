import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Servizio audioguida vocale:
/// 1. Prova prima la voce neurale server-side (`POST /api/tts`, Microsoft Neural Voices:
///    Isabella IT / Aria EN / Elvira ES / Denise FR) con cache MP3 in memoria.
/// 2. Se il server non è raggiungibile, usa `flutter_tts` locale come fallback.
class VoiceGuideService {
  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _fallbackTts = FlutterTts();
  final Map<String, Uint8List> _audioCache = {};
  StreamSubscription<void>? _completeSub;
  bool _speaking = false;
  int _sessionId = 0;

  bool get isSpeaking => _speaking;

  static String _localeFor(String lang) => switch (lang) {
    'en' => 'en-US',
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    _ => 'it-IT',
  };

  Future<Uint8List?> _fetchNeuralMp3(String cleanText, String language) async {
    final key = '$language:$cleanText';
    final cached = _audioCache[key];
    if (cached != null) return cached;

    final base = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = base.isEmpty ? Uri.parse('/api/tts') : Uri.parse('$base/api/tts');
    try {
      final res = await http
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'audio/mpeg',
            },
            body: jsonEncode({
              'text': cleanText.length > 2100
                  ? cleanText.substring(0, 2100)
                  : cleanText,
              'language': language,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        if (_audioCache.length >= 24) {
          _audioCache.remove(_audioCache.keys.first);
        }
        _audioCache[key] = res.bodyBytes;
        return res.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> speak(
    String text, {
    String language = 'it',
    void Function()? onDone,
  }) async {
    await stop();
    final clean = text
        .replaceAll(RegExp(r'[*_`#]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) {
      onDone?.call();
      return;
    }

    final mySession = ++_sessionId;
    _speaking = true;

    final mp3 = await _fetchNeuralMp3(clean, language);
    if (mySession != _sessionId || !_speaking) return;

    if (mp3 != null) {
      try {
        await _completeSub?.cancel();
        _completeSub = _player.onPlayerComplete.listen((_) {
          if (mySession == _sessionId) {
            _speaking = false;
            onDone?.call();
          }
        });
        await _player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
        return;
      } catch (_) {
        // fallback locale se l'audio player fallisce
      }
    }

    if (mySession != _sessionId || !_speaking) return;
    try {
      await _fallbackTts.setLanguage(_localeFor(language));
      await _fallbackTts.setSpeechRate(kIsWeb ? 0.98 : 0.50);
      await _fallbackTts.awaitSpeakCompletion(true);
      await _fallbackTts.speak(clean);
    } catch (_) {}
    if (mySession == _sessionId) {
      _speaking = false;
      onDone?.call();
    }
  }

  Future<void> stop() async {
    _sessionId++;
    _speaking = false;
    await _completeSub?.cancel();
    _completeSub = null;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _fallbackTts.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
    _player.dispose();
  }
}

/// Pulsante discreto "Ascolta / Ferma" per riprodurre on-demand una risposta del chatbot via TTS neurale.
class SpeakReplyButton extends StatelessWidget {
  final bool speaking;
  final Color accent;
  final VoidCallback onTap;

  const SpeakReplyButton({
    super.key,
    required this.speaking,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: speaking
              ? accent.withValues(alpha: 0.12)
              : const Color(0xFFF3F2EE),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: speaking ? accent : const Color(0xFFE4E4E0),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              speaking ? '■' : '▶',
              style: TextStyle(
                fontSize: 9.5,
                color: speaking ? accent : const Color(0xFF4A4A46),
                height: 1.0,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              speaking ? 'Ferma audio' : 'Ascolta',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: speaking ? accent : const Color(0xFF3A3A36),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

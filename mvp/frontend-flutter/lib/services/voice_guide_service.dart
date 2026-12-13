import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';

/// Servizio di sintesi vocale ottimizzato per audioguida museale:
/// - seleziona la migliore voce neurale/naturale disponibile sul dispositivo/browser
/// - calibra la velocità per piattaforma (su Web 1.0 = normale; su Android 0.50 = normale)
/// - legge frase per frase per pause naturali ed evitare il cutoff a 15 s di Chrome.
class VoiceGuideService {
  final FlutterTts _tts = FlutterTts();
  bool _speaking = false;
  int _sessionId = 0;
  final Map<String, Map<String, String>?> _voiceCache = {};

  bool get isSpeaking => _speaking;

  static String _localeFor(String lang) => switch (lang) {
    'en' => 'en-US',
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    _ => 'it-IT',
  };

  static int _voiceScore(String name, String locale, String targetLang) {
    final n = name.toLowerCase();
    final l = locale.toLowerCase().replaceAll('_', '-');
    if (!l.startsWith(targetLang)) return -1000;

    var score = 0;
    if (l == _localeFor(targetLang).toLowerCase()) score += 20;
    if (n.contains('natural') || n.contains('neural') || n.contains('online')) {
      score += 100;
    }
    if (n.contains('enhanced') || n.contains('premium') || n.contains('wavenet')) {
      score += 80;
    }
    if (n.contains('google')) score += 65;
    if (n.contains('isabella') ||
        n.contains('elsa') ||
        n.contains('diego') ||
        n.contains('federica') ||
        n.contains('alice') ||
        n.contains('aria') ||
        n.contains('samantha') ||
        n.contains('denise') ||
        n.contains('elvira')) {
      score += 55;
    }
    if (n.contains('microsoft') && !n.contains('natural')) score += 10;
    if (n.contains('espeak') || n.contains('compact') || n.contains('robot')) {
      score -= 80;
    }
    return score;
  }

  Future<void> _configureVoice(String lang) async {
    final locale = _localeFor(lang);
    try {
      await _tts.setLanguage(locale);
      await _tts.setSpeechRate(kIsWeb ? 0.98 : 0.50);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}

    if (_voiceCache.containsKey(lang)) {
      final cached = _voiceCache[lang];
      if (cached != null) {
        try {
          await _tts.setVoice(cached);
        } catch (_) {}
      }
      return;
    }

    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      Map<String, String>? best;
      var bestScore = -999;
      for (final item in raw) {
        if (item is! Map) continue;
        final name = item['name']?.toString() ?? '';
        final vLocale = item['locale']?.toString() ?? '';
        if (name.isEmpty || vLocale.isEmpty) continue;
        final s = _voiceScore(name, vLocale, lang);
        if (s > bestScore) {
          bestScore = s;
          best = {'name': name, 'locale': vLocale};
        }
      }
      _voiceCache[lang] = best;
      if (best != null) {
        await _tts.setVoice(best);
      }
    } catch (_) {}
  }

  static List<String> _splitIntoChunks(String raw) {
    final clean = raw
        .replaceAll(RegExp(r'[*_`#]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return const [];
    final sentences = clean
        .split(RegExp(r'(?<=[.!?])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (sentences.isEmpty) return [clean];

    // Raggruppa frasi molto brevi (< 150 caratteri) per un ritmo fluido senza tagli Chrome.
    final chunks = <String>[];
    final buf = StringBuffer();
    for (final s in sentences) {
      if (buf.isNotEmpty && buf.length + s.length > 180) {
        chunks.add(buf.toString().trim());
        buf.clear();
      }
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(s);
    }
    if (buf.isNotEmpty) chunks.add(buf.toString().trim());
    return chunks;
  }

  Future<void> speak(
    String text, {
    String language = 'it',
    void Function()? onDone,
  }) async {
    await stop();
    final chunks = _splitIntoChunks(text);
    if (chunks.isEmpty) {
      onDone?.call();
      return;
    }

    final mySession = ++_sessionId;
    _speaking = true;
    await _configureVoice(language);
    if (mySession != _sessionId) return;

    for (var i = 0; i < chunks.length; i++) {
      if (mySession != _sessionId || !_speaking) return;
      try {
        await _tts.speak(chunks[i]);
      } catch (_) {
        break;
      }
      if (mySession != _sessionId || !_speaking) return;
      if (i < chunks.length - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
    }

    if (mySession == _sessionId) {
      _speaking = false;
      onDone?.call();
    }
  }

  Future<void> stop() async {
    _sessionId++;
    _speaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
  }
}

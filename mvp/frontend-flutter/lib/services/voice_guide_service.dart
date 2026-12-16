/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../widgets/common/simple_markdown_text.dart';

String voiceLocaleForLanguage(String language) {
  final code = language.trim().toLowerCase().split(RegExp(r'[-_]')).first;
  return switch (code) {
    'en' => 'en-US',
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    _ => 'it-IT',
  };
}

/// Seleziona una voce nella lingua richiesta, dando priorità alla corrispondenza esatta del locale.
/// Non sceglie mai una voce appartenente a una lingua diversa come soluzione di ripiego.
Map<String, String>? selectVoiceForLocale(
  Iterable<dynamic> voices,
  String locale,
) {
  final normalizedLocale = locale.trim().toLowerCase().replaceAll('_', '-');
  final language = normalizedLocale.split('-').first;
  Map<String, String>? sameLanguageVoice;

  for (final item in voices) {
    if (item is! Map) continue;

    final name = item['name']?.toString().trim() ?? '';
    final voiceLocale = item['locale']?.toString().trim() ?? '';
    if (name.isEmpty || voiceLocale.isEmpty) continue;

    final normalizedVoiceLocale = voiceLocale
        .toLowerCase()
        .replaceAll('_', '-');
    final selected = {'name': name, 'locale': voiceLocale};

    if (normalizedVoiceLocale == normalizedLocale) return selected;
    if (sameLanguageVoice == null &&
        normalizedVoiceLocale.startsWith('$language-')) {
      sameLanguageVoice = selected;
    }
  }

  return sameLanguageVoice;
}

/// Servizio audioguida vocale:
/// 1. Prova prima la voce neurale server-side (`POST /api/tts`, Microsoft Neural Voices:
///    Isabella IT / Aria EN / Elvira ES / Denise FR) con cache MP3 in memoria.
/// 2. Se il server non è raggiungibile, usa `flutter_tts` locale come fallback.
/// Espone `progress` (`0.0..1.0` o `null`) per evidenziare in tempo reale il testo letto.
class VoiceGuideService {
  // Avvia rapidamente la riproduzione locale, senza attendere una sintesi remota lenta.
  // La richiesta remota continua in background e può riempire la cache MP3 per le riproduzioni successive.
  static const Duration _neuralStartupBudget = Duration(milliseconds: 2500);

  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _fallbackTts = FlutterTts();
  final Map<String, Uint8List> _audioCache = {};
  final Map<String, Future<Uint8List?>> _inFlight = {};
  final ValueNotifier<double?> progress = ValueNotifier<double?>(null);

  StreamSubscription<void>? _completeSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<Duration>? _posSub;
  Timer? _pollTimer;
  Duration _totalDuration = Duration.zero;

  bool _speaking = false;
  int _sessionId = 0;

  bool get isSpeaking => _speaking;

  static String _normalizeText(String text) => text
      .replaceAll(RegExp(r'[*_`#]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Pre-carica in background l'MP3 neurale così il tap su Play parte istantaneamente.
  void prefetch(String text, {String language = 'it'}) {
    final clean = _normalizeText(text);
    if (clean.isEmpty) return;
    unawaited(_fetchNeuralMp3(clean, language));
  }

  Future<Uint8List?> _fetchNeuralMp3(String cleanText, String language) {
    final key = '$language:$cleanText';
    final cached = _audioCache[key];
    if (cached != null) return Future.value(cached);
    final running = _inFlight[key];
    if (running != null) return running;

    final future = _downloadNeuralMp3(key, cleanText, language);
    _inFlight[key] = future;
    return future;
  }

  Future<Uint8List?> _downloadNeuralMp3(
    String key,
    String cleanText,
    String language,
  ) async {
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
    } catch (_) {
    } finally {
      _inFlight.remove(key);
    }
    return null;
  }

  Future<void> speak(
    String text, {
    String language = 'it',
    void Function()? onDone,
  }) async {
    await stop();
    final clean = _normalizeText(text);
    if (clean.isEmpty) {
      onDone?.call();
      return;
    }

    final mySession = ++_sessionId;
    _speaking = true;

    // Future.timeout non interrompe la richiesta sottostante: se la sintesi neurale
    // è soltanto lenta, il risultato viene comunque memorizzato e sarà disponibile al prossimo avvio.
    final mp3 = await _fetchNeuralMp3(clean, language).timeout(
      _neuralStartupBudget,
      onTimeout: () => null,
    );
    if (mySession != _sessionId || !_speaking) return;

    if (mp3 != null) {
      try {
        await _cancelStreams();
        _totalDuration = Duration.zero;
        progress.value = 0.0;

        void updateRatio(Duration pos) {
          if (mySession != _sessionId || !_speaking) return;
          final totalMs = _totalDuration.inMilliseconds;
          if (totalMs > 0) {
            progress.value = (pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
          }
        }

        _durSub = _player.onDurationChanged.listen((d) {
          if (mySession == _sessionId && d.inMilliseconds > 0) {
            _totalDuration = d;
          }
        });
        _posSub = _player.onPositionChanged.listen(updateRatio);
        _completeSub = _player.onPlayerComplete.listen((_) {
          if (mySession == _sessionId) {
            _speaking = false;
            progress.value = null;
            _cancelStreams();
            onDone?.call();
          }
        });
        await _player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
        _pollTimer = Timer.periodic(const Duration(milliseconds: 140), (_) async {
          if (mySession != _sessionId || !_speaking) return;
          try {
            if (_totalDuration.inMilliseconds <= 0) {
              final d = await _player.getDuration();
              if (d != null && d.inMilliseconds > 0) _totalDuration = d;
            }
            final pos = await _player.getCurrentPosition();
            if (pos != null) updateRatio(pos);
          } catch (_) {}
        });
        return;
      } catch (_) {
        await _cancelStreams();
        // Attiva la sintesi vocale locale se il riproduttore audio remoto non è disponibile.
      }
    }

    if (mySession != _sessionId || !_speaking) return;
    try {
      progress.value = 0.0;
      _fallbackTts.setProgressHandler((text, start, end, word) {
        if (mySession == _sessionId && _speaking && clean.isNotEmpty) {
          progress.value = (end / clean.length).clamp(0.0, 1.0);
        }
      });
      await _configureFallbackVoice(language);
      await _fallbackTts.setSpeechRate(kIsWeb ? 0.98 : 0.50);
      await _fallbackTts.awaitSpeakCompletion(true);
      await _fallbackTts.speak(clean);
    } catch (_) {}
    if (mySession == _sessionId) {
      _speaking = false;
      progress.value = null;
      onDone?.call();
    }
  }

  Future<void> _configureFallbackVoice(String language) async {
    final locale = voiceLocaleForLanguage(language);
    try {
      await _fallbackTts.setLanguage(locale);
    } catch (_) {
      // Continua a cercare una voce compatibile: alcuni motori espongono le voci
      // anche quando il controllo preliminare della lingua non è completo.
    }

    try {
      final dynamic available = await _fallbackTts.getVoices;
      if (available is List) {
        final voice = selectVoiceForLocale(available, locale);
        if (voice != null) {
          await _fallbackTts.setVoice(voice);
        }
      }
    } catch (_) {
      // La chiamata precedente a setLanguage comunica comunque al motore il locale richiesto.
    }
  }

  Future<void> _cancelStreams() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    await _completeSub?.cancel();
    _completeSub = null;
    await _durSub?.cancel();
    _durSub = null;
    await _posSub?.cancel();
    _posSub = null;
    _totalDuration = Duration.zero;
  }

  Future<void> stop() async {
    _sessionId++;
    _speaking = false;
    progress.value = null;
    await _cancelStreams();
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _fallbackTts.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
    progress.dispose();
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

/// Testo con evidenziazione sincronizzata alla riproduzione TTS.
/// Quando `active` è false (o l'audio non è ancora partito), renderizza il normale [SimpleMarkdownText].
/// Durante la riproduzione evidenzia frase corrente e parola attiva in stile editoriale.
class SpokenHighlightText extends StatelessWidget {
  final String text;
  final bool active;
  final ValueListenable<double?> progress;
  final TextStyle style;
  final Color accent;

  const SpokenHighlightText({
    super.key,
    required this.text,
    required this.active,
    required this.progress,
    required this.style,
    required this.accent,
  });

  static String _stripMarkdown(String raw) => raw
      .replaceAll(RegExp(r'[*_`#]'), '')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();

  static double _tokenWeight(String token) {
    if (token.trim().isEmpty) {
      return token.contains('\n') ? 10.0 : 1.0;
    }
    var w = token.length.toDouble();
    final last = token[token.length - 1];
    if (last == '.' || last == '!' || last == '?') {
      w += 12.0;
    } else if (last == ',' || last == ';' || last == ':') {
      w += 5.0;
    }
    return w;
  }

  static bool _isSentenceEnd(String token) {
    if (token.contains('\n')) return true;
    final t = token.trim();
    if (t.isEmpty) return false;
    final last = t[t.length - 1];
    return last == '.' || last == '!' || last == '?';
  }

  @override
  Widget build(BuildContext context) {
    if (!active) {
      return SimpleMarkdownText(text, style: style);
    }

    return ValueListenableBuilder<double?>(
      valueListenable: progress,
      builder: (_, ratio, _) {
        if (ratio == null) {
          return SimpleMarkdownText(text, style: style);
        }
        final clean = _stripMarkdown(text);
        if (clean.isEmpty) return const SizedBox.shrink();

        final tokens = RegExp(r'\S+|\s+')
            .allMatches(clean)
            .map((m) => m.group(0)!)
            .toList(growable: false);
        if (tokens.isEmpty) {
          return Text(clean, style: style);
        }

        final weights = <double>[
          for (final tok in tokens) _tokenWeight(tok),
        ];
        final totalWeight = weights.fold<double>(0.0, (a, b) => a + b);
        final target = ratio.clamp(0.0, 1.0) * totalWeight;

        var acc = 0.0;
        var activeIdx = tokens.length - 1;
        for (var i = 0; i < tokens.length; i++) {
          acc += weights[i];
          if (acc >= target) {
            activeIdx = i;
            break;
          }
        }
        // Se il cursore cade su uno spazio, aggancialo alla parola adiacente
        if (tokens[activeIdx].trim().isEmpty) {
          if (activeIdx + 1 < tokens.length &&
              tokens[activeIdx + 1].trim().isNotEmpty) {
            activeIdx++;
          } else if (activeIdx > 0) {
            activeIdx--;
          }
        }

        // Trova inizio e fine della frase corrente
        var sentStart = activeIdx;
        while (sentStart > 0 && !_isSentenceEnd(tokens[sentStart - 1])) {
          sentStart--;
        }
        while (sentStart < activeIdx && tokens[sentStart].trim().isEmpty) {
          sentStart++;
        }
        var sentEnd = activeIdx;
        while (sentEnd < tokens.length - 1 && !_isSentenceEnd(tokens[sentEnd])) {
          sentEnd++;
        }

        final baseColor = style.color ?? const Color(0xFF232220);
        final upcomingStyle = style.copyWith(
          color: baseColor.withValues(alpha: 0.54),
        );
        final sentenceStyle = style.copyWith(
          color: const Color(0xFF141414),
          backgroundColor: accent.withValues(alpha: 0.13),
        );

        final spans = <TextSpan>[];
        if (sentStart > 0) {
          spans.add(
            TextSpan(
              text: tokens.sublist(0, sentStart).join(),
              style: style,
            ),
          );
        }
        spans.add(
          TextSpan(
            text: tokens.sublist(sentStart, sentEnd + 1).join(),
            style: sentenceStyle,
          ),
        );
        if (sentEnd + 1 < tokens.length) {
          spans.add(
            TextSpan(
              text: tokens.sublist(sentEnd + 1).join(),
              style: upcomingStyle,
            ),
          );
        }

        return Text.rich(TextSpan(style: style, children: spans));
      },
    );
  }
}

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Servizio di riconoscimento vocale (dettatura domande al chatbot) su Android e Web PWA.
class VoiceInputService {
  final SpeechToText _stt = SpeechToText();
  bool _initialized = false;
  bool _available = false;
  final Map<String, String> _resolvedLocales = {};

  bool get isListening => _stt.isListening;

  /// Tag BCP-47 con trattino (obbligatorio per Web Speech API `SpeechRecognition.lang`).
  static String _bcp47For(String lang) => switch (lang) {
    'en' => 'en-US',
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    _ => 'it-IT',
  };

  Future<String> _resolveLocale(String lang) async {
    final cached = _resolvedLocales[lang];
    if (cached != null) return cached;

    final bcp47 = _bcp47For(lang);
    if (kIsWeb) {
      _resolvedLocales[lang] = bcp47;
      return bcp47;
    }

    try {
      final locales = await _stt.locales();
      final exact = locales.where(
        (l) => l.localeId.toLowerCase().replaceAll('_', '-') == bcp47.toLowerCase(),
      );
      if (exact.isNotEmpty) {
        _resolvedLocales[lang] = exact.first.localeId;
        return exact.first.localeId;
      }
      final prefix = locales.where(
        (l) => l.localeId.toLowerCase().startsWith('${lang.toLowerCase()}-') ||
            l.localeId.toLowerCase().startsWith('${lang.toLowerCase()}_'),
      );
      if (prefix.isNotEmpty) {
        _resolvedLocales[lang] = prefix.first.localeId;
        return prefix.first.localeId;
      }
    } catch (_) {}

    _resolvedLocales[lang] = bcp47;
    return bcp47;
  }

  /// Avvia o ferma la dettatura. Restituisce `null` se OK, oppure un messaggio di errore utente.
  Future<String?> toggle({
    String language = 'it',
    required void Function(String recognizedText, bool isFinal) onText,
    required void Function(bool listening) onListeningChanged,
    void Function(String errorMessage)? onError,
  }) async {
    if (_stt.isListening) {
      await stop();
      onListeningChanged(false);
      return null;
    }

    if (!_initialized) {
      try {
        _available = await _stt.initialize(
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              onListeningChanged(false);
            }
          },
          onError: (err) {
            onListeningChanged(false);
            final code = err.errorMsg.toLowerCase();
            if (code.contains('not-allowed') || code.contains('permission')) {
              onError?.call(
                'Permesso microfono negato. Abilitalo nelle impostazioni del browser.',
              );
            } else if (code.contains('network') || code.contains('service')) {
              onError?.call(
                'Riconoscimento vocale non supportato da questo browser (usa Chrome o l\'app Android).',
              );
            }
          },
        );
        _initialized = true;
      } catch (_) {
        _available = false;
        _initialized = true;
      }
    }

    if (!_available) {
      onListeningChanged(false);
      return 'Dettatura vocale non supportata su questo browser (funziona su Chrome, Safari e app Android).';
    }

    final localeId = await _resolveLocale(language);
    onListeningChanged(true);
    try {
      // Su Web (specie Android Chrome) continuous=true + partialResults=true duplica
      // i prefissi parziali ("DoveDoveDove si..."); confirmation + partialResults=false
      // emette un unico risultato finale pulito appena l'utente finisce la frase.
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          partialResults: !kIsWeb,
          cancelOnError: true,
          listenMode: kIsWeb ? ListenMode.confirmation : ListenMode.dictation,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 20),
        ),
        onResult: (result) {
          final words = result.recognizedWords.trim();
          if (words.isNotEmpty) {
            onText(words, result.finalResult);
          }
          if (result.finalResult) {
            onListeningChanged(false);
          }
        },
      );
      return null;
    } catch (_) {
      onListeningChanged(false);
      return 'Impossibile avviare la dettatura vocale su questo browser.';
    }
  }

  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
  }
}

/// Icona microfono / stop vettoriale (CustomPaint): non dipende da MaterialIcons.otf né dalla cache font PWA.
class MicGlyphIcon extends StatelessWidget {
  final bool listening;
  final Color color;
  final double size;

  const MicGlyphIcon({
    super.key,
    required this.listening,
    required this.color,
    this.size = 19,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _MicGlyphPainter(listening: listening, color: color),
    );
  }
}

class _MicGlyphPainter extends CustomPainter {
  final bool listening;
  final Color color;

  const _MicGlyphPainter({required this.listening, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (listening) {
      final fill = Paint()..color = color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: w * 0.48,
            height: h * 0.48,
          ),
          Radius.circular(w * 0.12),
        ),
        fill,
      );
      return;
    }

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.105
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;

    // Capsula microfono
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.34, h * 0.10, w * 0.32, h * 0.46),
        Radius.circular(w * 0.16),
      ),
      fill,
    );
    // Arco inferiore
    canvas.drawArc(
      Rect.fromLTWH(w * 0.20, h * 0.28, w * 0.60, h * 0.42),
      0.15,
      2.84,
      false,
      stroke,
    );
    // Asta e base
    canvas.drawLine(Offset(w * 0.50, h * 0.70), Offset(w * 0.50, h * 0.88), stroke);
    canvas.drawLine(Offset(w * 0.33, h * 0.88), Offset(w * 0.67, h * 0.88), stroke);
  }

  @override
  bool shouldRepaint(covariant _MicGlyphPainter oldDelegate) =>
      oldDelegate.listening != listening || oldDelegate.color != color;
}

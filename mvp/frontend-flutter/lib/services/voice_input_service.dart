import 'package:speech_to_text/speech_to_text.dart';

/// Servizio di riconoscimento vocale (dettatura domande al chatbot) su Android e Web PWA.
class VoiceInputService {
  final SpeechToText _stt = SpeechToText();
  bool _initialized = false;
  bool _available = false;

  bool get isListening => _stt.isListening;

  static String _localeFor(String lang) => switch (lang) {
    'en' => 'en_US',
    'es' => 'es_ES',
    'fr' => 'fr_FR',
    _ => 'it_IT',
  };

  /// Avvia o ferma la dettatura. Restituisce `null` se OK, oppure un messaggio di errore utente.
  Future<String?> toggle({
    String language = 'it',
    required void Function(String recognizedText, bool isFinal) onText,
    required void Function(bool listening) onListeningChanged,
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
          onError: (_) => onListeningChanged(false),
        );
        _initialized = true;
      } catch (_) {
        _available = false;
        _initialized = true;
      }
    }

    if (!_available) {
      onListeningChanged(false);
      return 'Microfono o riconoscimento vocale non disponibile su questo browser/dispositivo.';
    }

    onListeningChanged(true);
    try {
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: _localeFor(language),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 25),
        ),
        onResult: (result) {
          onText(result.recognizedWords, result.finalResult);
          if (result.finalResult) {
            onListeningChanged(false);
          }
        },
      );
      return null;
    } catch (_) {
      onListeningChanged(false);
      return 'Impossibile avviare la dettatura vocale.';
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

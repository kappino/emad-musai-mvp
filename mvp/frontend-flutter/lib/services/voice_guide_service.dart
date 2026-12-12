import 'package:flutter_tts/flutter_tts.dart';

/// Servizio leggero di sintesi vocale (audioguida reale su Android e Safari Web).
class VoiceGuideService {
  final FlutterTts _tts = FlutterTts();
  bool _speaking = false;

  bool get isSpeaking => _speaking;

  static String _localeFor(String lang) => switch (lang) {
    'en' => 'en-US',
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    _ => 'it-IT',
  };

  Future<void> speak(
    String text, {
    String language = 'it',
    void Function()? onDone,
  }) async {
    await stop();
    await _tts.setLanguage(_localeFor(language));
    await _tts.setSpeechRate(0.48);
    _tts.setCompletionHandler(() {
      _speaking = false;
      onDone?.call();
    });
    _tts.setCancelHandler(() {
      _speaking = false;
      onDone?.call();
    });
    _speaking = true;
    await _tts.speak(text);
  }

  Future<void> stop() async {
    _speaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void dispose() {
    stop();
  }
}

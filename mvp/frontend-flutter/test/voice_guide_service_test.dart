import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/services/voice_guide_service.dart';

void main() {
  group('voiceLocaleForLanguage', () {
    test('maps supported languages to their intended locales', () {
      expect(voiceLocaleForLanguage('it'), 'it-IT');
      expect(voiceLocaleForLanguage('en'), 'en-US');
      expect(voiceLocaleForLanguage('es'), 'es-ES');
      expect(voiceLocaleForLanguage('fr'), 'fr-FR');
    });

    test('accepts locale-shaped input and defaults unknown languages to Italian', () {
      expect(voiceLocaleForLanguage('it-CH'), 'it-IT');
      expect(voiceLocaleForLanguage('EN_us'), 'en-US');
      expect(voiceLocaleForLanguage('unknown'), 'it-IT');
    });
  });

  group('selectVoiceForLocale', () {
    test('prefers an exact locale over another regional voice', () {
      final selected = selectVoiceForLocale(
        [
          {'name': 'Italian Swiss', 'locale': 'it-CH'},
          {'name': 'Italian Italy', 'locale': 'it-IT'},
          {'name': 'English US', 'locale': 'en-US'},
        ],
        'it-IT',
      );

      expect(selected, {'name': 'Italian Italy', 'locale': 'it-IT'});
    });

    test('uses another regional voice only when the exact locale is absent', () {
      final selected = selectVoiceForLocale(
        [
          {'name': 'Italian Swiss', 'locale': 'it-CH'},
          {'name': 'English US', 'locale': 'en-US'},
        ],
        'it-IT',
      );

      expect(selected, {'name': 'Italian Swiss', 'locale': 'it-CH'});
    });

    test('never selects a voice from a different language', () {
      final selected = selectVoiceForLocale(
        [
          {'name': 'English US', 'locale': 'en-US'},
          {'name': 'French France', 'locale': 'fr-FR'},
        ],
        'it-IT',
      );

      expect(selected, isNull);
    });

    test('ignores malformed voice entries', () {
      final selected = selectVoiceForLocale(
        [
          null,
          {'name': '', 'locale': 'it-IT'},
          {'name': 'Missing locale'},
          {'name': 'Italian', 'locale': 'it-IT'},
        ],
        'it-IT',
      );

      expect(selected, {'name': 'Italian', 'locale': 'it-IT'});
    });
  });
}

import 'package:flutter/foundation.dart';

/// Configurazione dinamica via --dart-define.
/// Esempio FastAPI locale (adb reverse tcp:8001 tcp:8001):
///   flutter run --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=http://127.0.0.1:8001
/// Esempio Web PWA servita same-origin da FastAPI:
///   flutter build web --dart-define=BACKEND=fastapi --dart-define=API_BASE_URL=
/// Esempio Supabase + Groq:
///   flutter run --dart-define=BACKEND=supabase --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=GROQ_API_KEY=...
class AppConfig {
  static const String backend = String.fromEnvironment(
    'BACKEND',
    defaultValue: 'fastapi',
  );

  static const String _rawApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8001',
  );

  static String get apiBaseUrl {
    if (kIsWeb && _rawApiBaseUrl.isEmpty) {
      return Uri.base.origin;
    }
    return _rawApiBaseUrl;
  }

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static const String groqApiKey = String.fromEnvironment(
    'GROQ_API_KEY',
    defaultValue: '',
  );

  static const String groqModel = String.fromEnvironment(
    'GROQ_MODEL',
    defaultValue: 'openai/gpt-oss-20b',
  );

  static const Duration timeout = Duration(seconds: 30);

  static bool get useSupabase => backend.toLowerCase() == 'supabase';
}

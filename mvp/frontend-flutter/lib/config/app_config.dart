import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Configurazione dinamica via --dart-define + override runtime da pannello Admin.
class AppConfig {
  static const _prefApiUrl = 'musai_admin_api_url';
  static const _prefLlmProvider = 'musai_admin_llm_provider';
  static const _prefLlmModel = 'musai_admin_llm_model';

  static const String backend = String.fromEnvironment(
    'BACKEND',
    defaultValue: 'fastapi',
  );

  static const String _rawApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://musai.kappino.me',
  );

  static String? _runtimeApiBaseUrl;
  static String? _runtimeLlmProvider;
  static String? _runtimeLlmModel;

  static Future<void> loadRuntimeOverrides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_prefApiUrl)?.trim();
      _runtimeApiBaseUrl = (savedUrl != null && savedUrl.isNotEmpty)
          ? _normalizeUrl(savedUrl)
          : null;
      final savedProvider = prefs.getString(_prefLlmProvider)?.trim();
      _runtimeLlmProvider = (savedProvider != null && savedProvider.isNotEmpty)
          ? savedProvider
          : null;
      final savedModel = prefs.getString(_prefLlmModel)?.trim();
      _runtimeLlmModel = (savedModel != null && savedModel.isNotEmpty)
          ? savedModel
          : null;
    } catch (_) {}
  }

  static String _normalizeUrl(String raw) {
    var v = raw.trim();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  static String get defaultApiBaseUrl {
    if (kIsWeb && _rawApiBaseUrl.isEmpty) {
      return Uri.base.origin;
    }
    return _normalizeUrl(_rawApiBaseUrl);
  }

  static String get apiBaseUrl => _runtimeApiBaseUrl ?? defaultApiBaseUrl;

  static String? get llmProviderOverride => _runtimeLlmProvider;
  static String? get llmModelOverride => _runtimeLlmModel;

  static Future<void> setRuntimeApiBaseUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = url == null ? '' : _normalizeUrl(url);
    if (cleaned.isEmpty || cleaned == defaultApiBaseUrl) {
      _runtimeApiBaseUrl = null;
      await prefs.remove(_prefApiUrl);
    } else {
      _runtimeApiBaseUrl = cleaned;
      await prefs.setString(_prefApiUrl, cleaned);
    }
  }

  static Future<void> setRuntimeLlm({String? provider, String? model}) async {
    final prefs = await SharedPreferences.getInstance();
    final p = provider?.trim() ?? '';
    final m = model?.trim() ?? '';
    if (p.isEmpty) {
      _runtimeLlmProvider = null;
      await prefs.remove(_prefLlmProvider);
    } else {
      _runtimeLlmProvider = p;
      await prefs.setString(_prefLlmProvider, p);
    }
    if (m.isEmpty) {
      _runtimeLlmModel = null;
      await prefs.remove(_prefLlmModel);
    } else {
      _runtimeLlmModel = m;
      await prefs.setString(_prefLlmModel, m);
    }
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

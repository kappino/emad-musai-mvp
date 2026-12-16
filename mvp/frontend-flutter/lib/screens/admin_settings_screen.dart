/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/fastapi_museum_repository.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';

class _HealthStatus {
  final bool online;
  final int? latencyMs;
  final String? serverProvider;
  final String? serverModel;
  final String? error;

  const _HealthStatus({
    required this.online,
    this.latencyMs,
    this.serverProvider,
    this.serverModel,
    this.error,
  });
}

class _ModelPreset {
  final String label;
  final String subtitle;
  final String? provider;
  final String? model;

  const _ModelPreset({
    required this.label,
    required this.subtitle,
    this.provider,
    this.model,
  });
}

const _endpointPresets = [
  (
    label: 'Proxmox Cloud (musai.kappino.me)',
    url: 'https://musai.kappino.me',
    note: 'Self-hosted 24/7 via Cloudflare HTTPS',
  ),
  (
    label: 'Locale / ADB (127.0.0.1:8001)',
    url: 'http://127.0.0.1:8001',
    note: 'Uvicorn locale + adb reverse',
  ),
];

const _modelPresets = [
  _ModelPreset(
    label: 'Default del server',
    subtitle: 'Usa provider e modello configurati sul backend',
  ),
  _ModelPreset(
    label: 'Groq · openai/gpt-oss-20b',
    subtitle: 'Default consigliato · veloce e bilanciato',
    provider: 'groq',
    model: 'openai/gpt-oss-20b',
  ),
  _ModelPreset(
    label: 'Groq · openai/gpt-oss-120b',
    subtitle: 'Ragionamento esteso per approfondimenti',
    provider: 'groq',
    model: 'openai/gpt-oss-120b',
  ),
  _ModelPreset(
    label: 'Groq · qwen/qwen3.8-27b',
    subtitle: 'Italiano naturale e registro bambini',
    provider: 'groq',
    model: 'qwen/qwen3.8-27b',
  ),
  _ModelPreset(
    label: 'Ollama · qwen3.5:4b-q4_K_M',
    subtitle: 'Qwen locale su GPU GTX 1070 tramite server Ollama',
    provider: 'local',
    model: 'qwen3.5:4b-q4_K_M',
  ),
  _ModelPreset(
    label: 'Locale · qwen3.6-35b-a3b (legacy)',
    subtitle: 'Modello locale precedente, se ancora installato sul server',
    provider: 'local',
    model: 'qwen3.6-35b-a3b',
  ),
  _ModelPreset(
    label: 'Gemini · gemini-2.5-flash',
    subtitle: 'Google AI (richiede GEMINI_API_KEY sul server)',
    provider: 'gemini',
    model: 'gemini-2.5-flash',
  ),
];

class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  late final TextEditingController _urlCtrl;
  final Map<String, _HealthStatus> _endpointHealth = {};
  _HealthStatus? _activeHealth;
  bool _checking = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: AppConfig.apiBaseUrl);
    _checkAllHealth();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<_HealthStatus> _probeUrl(String baseUrl) async {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty && !kIsWeb) {
      return const _HealthStatus(online: false, error: 'URL vuoto');
    }
    final uri = clean.isEmpty
        ? Uri.parse('/api/health')
        : Uri.parse('$clean/api/health');
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 6));
      sw.stop();
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        return _HealthStatus(
          online: data['status'] == 'ok',
          latencyMs: sw.elapsedMilliseconds,
          serverProvider: data['llm_provider'] as String?,
          serverModel: data['llm_model'] as String?,
        );
      }
      return _HealthStatus(
        online: false,
        latencyMs: sw.elapsedMilliseconds,
        error: 'HTTP ${res.statusCode}',
      );
    } catch (_) {
      sw.stop();
      return const _HealthStatus(online: false, error: 'Non raggiungibile');
    }
  }

  Future<void> _checkAllHealth() async {
    setState(() => _checking = true);
    final activeUrl = AppConfig.apiBaseUrl;
    final futures = <Future<void>>[
      _probeUrl(activeUrl).then((st) {
        _activeHealth = st;
        _endpointHealth[activeUrl] = st;
      }),
      for (final p in _endpointPresets)
        if (p.url != activeUrl)
          _probeUrl(p.url).then((st) => _endpointHealth[p.url] = st),
    ];
    await Future.wait(futures);
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _applyEndpoint(String url) async {
    setState(() => _saving = true);
    await AppConfig.setRuntimeApiBaseUrl(url);
    _urlCtrl.text = AppConfig.apiBaseUrl;
    if (!mounted) return;
    final repo = context.read<MuseumRepository>();
    if (repo is FastApiMuseumRepository) repo.clearCache();
    final st = await _probeUrl(AppConfig.apiBaseUrl);
    if (!mounted) return;
    setState(() {
      _activeHealth = st;
      _endpointHealth[AppConfig.apiBaseUrl] = st;
      _saving = false;
    });
    if (st.online) {
      try {
        await context.read<VisitPlanProvider>().refreshCatalog(repo);
      } catch (_) {}
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          st.online
              ? 'Backend attivo: ${AppConfig.apiBaseUrl.isEmpty ? "same-origin" : AppConfig.apiBaseUrl} (${st.latencyMs} ms)'
              : 'Endpoint salvato, ma al momento non raggiungibile.',
        ),
      ),
    );
  }

  Future<void> _selectModel(_ModelPreset preset) async {
    await AppConfig.setRuntimeLlm(
      provider: preset.provider,
      model: preset.model,
    );
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Modello AI impostato su: ${preset.label}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Color _dotFor(_HealthStatus? st) => st == null
      ? const Color(0xFF9CA3AF)
      : (st.online ? const Color(0xFF16A34A) : const Color(0xFFDC2626));

  Color _modelDotColor(_ModelPreset preset) {
    final health = _activeHealth;
    if (health == null || !health.online) return const Color(0xFFDC2626);
    if (preset.provider == null || preset.provider == health.serverProvider) {
      return const Color(0xFF16A34A);
    }
    return preset.provider == 'groq'
        ? const Color(0xFFD97706)
        : const Color(0xFF9CA3AF);
  }

  String _modelStatusLabel(_ModelPreset preset) {
    final health = _activeHealth;
    if (health == null || !health.online) return 'Server offline';
    if (preset.provider == null) {
      return 'Attivo (${health.serverProvider ?? "auto"}/${health.serverModel ?? ""})';
    }
    return preset.provider == health.serverProvider
        ? 'Pronto sul server'
        : 'Override su richiesta';
  }

  @override
  Widget build(BuildContext context) {
    final accent = MuseumTheme.accentFor(
      context.watch<VisitPlanProvider>().isUffizi,
    );
    final activeUrl = AppConfig.apiBaseUrl;
    final activeProvider = AppConfig.llmProviderOverride;
    final activeModel = AppConfig.llmModelOverride;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Impostazioni sistema'),
        actions: [
          IconButton(
            tooltip: 'Ricontrolla stato',
            icon: _checking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: _checking ? null : _checkAllHealth,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _buildHealthCard(accent, activeUrl, activeProvider, activeModel),
          const SizedBox(height: 22),
          Text('Endpoint Backend', style: MuseumTheme.serifTitle(size: 17)),
          const SizedBox(height: 4),
          const Text(
            'Cambia server in tempo reale tra Proxmox self-hosted e locale.',
            style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
          ),
          const SizedBox(height: 10),
          for (final p in _endpointPresets)
            _OptionTile(
              dotColor: _dotFor(_endpointHealth[p.url]),
              title: p.label,
              subtitle: _endpointHealth[p.url] == null
                  ? p.note
                  : _endpointHealth[p.url]!.online
                  ? 'Online · ${_endpointHealth[p.url]!.latencyMs} ms · ${p.note}'
                  : 'Offline · ${p.note}',
              selected: activeUrl == p.url,
              accent: accent,
              onTap: _saving ? null : () => _applyEndpoint(p.url),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: const InputDecoration(
                    labelText: 'Endpoint personalizzato (https://...)',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _saving ? null : () => _applyEndpoint(_urlCtrl.text),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Applica'),
              ),
            ],
          ),
          const SizedBox(height: 26),
          Text('Modello linguistico', style: MuseumTheme.serifTitle(size: 17)),
          const SizedBox(height: 4),
          const Text(
            'Override del modello LLM usato dal curatore per guide e bozze.',
            style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
          ),
          const SizedBox(height: 10),
          for (final m in _modelPresets)
            _OptionTile(
              dotColor: _modelDotColor(m),
              title: m.label,
              subtitle: '${m.subtitle} · ${_modelStatusLabel(m)}',
              selected: activeProvider == m.provider && activeModel == m.model,
              accent: accent,
              onTap: () => _selectModel(m),
            ),
        ],
      ),
    );
  }

  Widget _buildHealthCard(
    Color accent,
    String activeUrl,
    String? activeProvider,
    String? activeModel,
  ) {
    final h = _activeHealth;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MuseumTheme.border),
      ),
      child: Row(
        children: [
          _StatusDot(color: _dotFor(h), size: 11),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  h == null
                      ? 'Verifica connessione...'
                      : h.online
                      ? 'Backend Online · ${h.latencyMs} ms'
                      : 'Backend Offline (${h.error ?? "errore"})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  activeUrl.isEmpty ? 'Same-origin (Web PWA)' : activeUrl,
                  style: const TextStyle(
                    fontSize: 12,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
                if (h?.online == true) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Modello attivo: ${activeProvider ?? h!.serverProvider} / ${activeModel ?? h!.serverModel}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final Color dotColor;
  final String title;
  final String subtitle;
  final bool selected;
  final Color accent;
  final VoidCallback? onTap;

  const _OptionTile({
    required this.dotColor,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : MuseumTheme.border,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              _StatusDot(color: dotColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: MuseumTheme.mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle, size: 19, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final Color color;
  final double size;

  const _StatusDot({required this.color, this.size = 9});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

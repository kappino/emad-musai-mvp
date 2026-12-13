import 'dart:convert';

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
    note: 'Richiede uvicorn locale + adb reverse',
  ),
];

const _modelPresets = [
  _ModelPreset(
    label: 'Default del server',
    subtitle: 'Usa provider e modello configurati sul backend',
  ),
  _ModelPreset(
    label: 'Groq · openai/gpt-oss-20b',
    subtitle: 'Veloce (~615 ms p50) · Default consigliato',
    provider: 'groq',
    model: 'openai/gpt-oss-20b',
  ),
  _ModelPreset(
    label: 'Groq · openai/gpt-oss-120b',
    subtitle: 'Ragionamento esteso (~857 ms p50)',
    provider: 'groq',
    model: 'openai/gpt-oss-120b',
  ),
  _ModelPreset(
    label: 'Groq · qwen/qwen3.8-27b',
    subtitle: 'Italiano naturale / registro bambini (~875 ms p50)',
    provider: 'groq',
    model: 'qwen/qwen3.8-27b',
  ),
  _ModelPreset(
    label: 'Locale · qwen3.6-35b-a3b',
    subtitle: 'On-premise GPU (€0 API · 100% GDPR)',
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
    if (clean.isEmpty) {
      return const _HealthStatus(online: false, error: 'URL vuoto');
    }
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(
            Uri.parse('$clean/api/health'),
            headers: const {'Accept': 'application/json'},
          )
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
    } catch (e) {
      sw.stop();
      return _HealthStatus(online: false, error: 'Non raggiungibile');
    }
  }

  Future<void> _checkAllHealth() async {
    setState(() => _checking = true);
    final activeUrl = AppConfig.apiBaseUrl;
    final futures = <Future<void>>[];

    futures.add(
      _probeUrl(activeUrl).then((st) {
        _activeHealth = st;
        _endpointHealth[activeUrl] = st;
      }),
    );
    for (final p in _endpointPresets) {
      if (p.url != activeUrl) {
        futures.add(
          _probeUrl(p.url).then((st) {
            _endpointHealth[p.url] = st;
          }),
        );
      }
    }
    await Future.wait(futures);
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _applyEndpoint(String url) async {
    setState(() => _saving = true);
    await AppConfig.setRuntimeApiBaseUrl(url);
    _urlCtrl.text = AppConfig.apiBaseUrl;
    if (!mounted) return;
    final repo = context.read<MuseumRepository>();
    if (repo is FastApiMuseumRepository) {
      repo.clearCache();
    }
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
              ? 'Backend attivo: ${AppConfig.apiBaseUrl} (${st.latencyMs} ms)'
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

  Color _modelDotColor(_ModelPreset preset) {
    final health = _activeHealth;
    if (health == null || !health.online) return const Color(0xFFDC2626);
    if (preset.provider == null) return const Color(0xFF16A34A);
    if (preset.provider == health.serverProvider) {
      return const Color(0xFF16A34A);
    }
    if (preset.provider == 'groq') return const Color(0xFFD97706);
    return const Color(0xFF9CA3AF);
  }

  String _modelStatusLabel(_ModelPreset preset) {
    final health = _activeHealth;
    if (health == null || !health.online) return 'Server offline';
    if (preset.provider == null) {
      return 'Attivo (${health.serverProvider ?? "auto"}/${health.serverModel ?? ""})';
    }
    if (preset.provider == health.serverProvider) return 'Pronto sul server';
    return 'Override su richiesta';
  }

  @override
  Widget build(BuildContext context) {
    final isUffizi = context.watch<VisitPlanProvider>().isUffizi;
    final accent = MuseumTheme.accentFor(isUffizi);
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
          // --- STATO ATTUALE LIVE ---
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: MuseumTheme.border),
            ),
            child: Row(
              children: [
                _StatusDot(
                  color: _activeHealth == null
                      ? const Color(0xFF9CA3AF)
                      : (_activeHealth!.online
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFDC2626)),
                  size: 11,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _activeHealth == null
                            ? 'Verifica connessione...'
                            : _activeHealth!.online
                            ? 'Backend Online · ${_activeHealth!.latencyMs} ms'
                            : 'Backend Offline (${_activeHealth!.error ?? "errore"})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        activeUrl,
                        style: const TextStyle(
                          fontSize: 12,
                          color: MuseumTheme.mutedInk,
                        ),
                      ),
                      if (_activeHealth?.online == true) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Modello attivo: ${activeProvider ?? _activeHealth!.serverProvider} / ${activeModel ?? _activeHealth!.serverModel}',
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
          ),

          const SizedBox(height: 22),
          Text('Endpoint Backend', style: MuseumTheme.serifTitle(size: 17)),
          const SizedBox(height: 4),
          const Text(
            'Cambia server in tempo reale per confrontare Proxmox self-hosted e locale.',
            style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
          ),
          const SizedBox(height: 10),

          for (final p in _endpointPresets) ...[
            Builder(
              builder: (_) {
                final st = _endpointHealth[p.url];
                final isSelected = activeUrl == p.url;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _saving ? null : () => _applyEndpoint(p.url),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? accent : MuseumTheme.border,
                          width: isSelected ? 1.6 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          _StatusDot(
                            color: st == null
                                ? const Color(0xFF9CA3AF)
                                : (st.online
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFDC2626)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  st == null
                                      ? p.note
                                      : st.online
                                      ? 'Online · ${st.latencyMs} ms · ${p.note}'
                                      : 'Offline · ${p.note}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: MuseumTheme.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            Icon(Icons.check_circle, size: 19, color: accent),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],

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
            'Seleziona il modello LLM usato per le risposte della guida alle opere.',
            style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
          ),
          const SizedBox(height: 10),

          for (final m in _modelPresets) ...[
            Builder(
              builder: (_) {
                final isSelected =
                    activeProvider == m.provider && activeModel == m.model;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _selectModel(m),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? accent : MuseumTheme.border,
                          width: isSelected ? 1.6 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          _StatusDot(color: _modelDotColor(m)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  '${m.subtitle} · ${_modelStatusLabel(m)}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: MuseumTheme.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            Icon(Icons.check_circle, size: 19, color: accent),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final Color color;
  final double size;

  const _StatusDot({required this.color, this.size = 9});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

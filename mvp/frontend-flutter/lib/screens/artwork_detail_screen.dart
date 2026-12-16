/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/voice_guide_service.dart';
import '../services/voice_input_service.dart';
import '../widgets/common/artwork_photo.dart';
import '../widgets/common/simple_markdown_text.dart';
import '../widgets/common/status_badge.dart';
import 'tour_player_screen.dart';

class ArtworkDetailScreen extends StatefulWidget {
  final Artwork artwork;

  const ArtworkDetailScreen({super.key, required this.artwork});

  @override
  State<ArtworkDetailScreen> createState() => _ArtworkDetailScreenState();
}

class _ArtworkDetailScreenState extends State<ArtworkDetailScreen> {
  final TextEditingController _questionCtrl = TextEditingController();
  final VoiceGuideService _voice = VoiceGuideService();
  final VoiceInputService _voiceInput = VoiceInputService();
  final List<GuideAnswer> _messages = [];
  String _language = 'it';
  String _tone = 'standard';
  bool _asking = false;
  bool _listening = false;
  int? _speakingMsgId;

  @override
  void dispose() {
    _voice.dispose();
    _voiceInput.dispose();
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleSpeakAnswer(GuideAnswer ans) async {
    if (_speakingMsgId == ans.hashCode) {
      await _voice.stop();
      if (mounted) setState(() => _speakingMsgId = null);
      return;
    }
    setState(() => _speakingMsgId = ans.hashCode);
    await _voice.speak(
      ans.answer,
      language: ans.language.isNotEmpty ? ans.language : _language,
      onDone: () {
        if (mounted && _speakingMsgId == ans.hashCode) {
          setState(() => _speakingMsgId = null);
        }
      },
    );
  }

  Future<void> _toggleDictation() async {
    final err = await _voiceInput.toggle(
      language: _language,
      onText: (text, _) {
        if (!mounted) return;
        setState(() {
          _questionCtrl.text = text;
          _questionCtrl.selection = TextSelection.collapsed(
            offset: text.length,
          );
        });
      },
      onListeningChanged: (listening) {
        if (mounted) setState(() => _listening = listening);
      },
      onError: (msg) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(msg)));
        }
      },
    );
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  static const _languages = [
    ('it', 'Italiano'),
    ('en', 'English'),
    ('es', 'Español'),
    ('fr', 'Français'),
  ];

  static const _tones = [
    ('standard', 'Divulgativo'),
    ('kids', 'Semplice / Bambini'),
    ('expert', 'Approfondito'),
  ];

  void _openStyleSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Lingua e stile della guida',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (code, label) in _languages)
                    ChoiceChip(
                      label: Text(label),
                      selected: _language == code,
                      onSelected: (_) {
                        setState(() => _language = code);
                        setModal(() {});
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (code, label) in _tones)
                    ChoiceChip(
                      label: Text(label),
                      selected: _tone == code,
                      onSelected: (_) {
                        setState(() => _tone = code);
                        setModal(() {});
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendQuestion([String? preset]) async {
    final q = (preset ?? _questionCtrl.text).trim();
    if (q.length < 3 || _asking) return;
    setState(() => _asking = true);
    if (preset == null) _questionCtrl.clear();
    try {
      final repo = context.read<MuseumRepository>();
      final ans = await repo.askGuide(
        artwork: widget.artwork,
        question: q,
        language: _language,
        tone: _tone,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(ans);
        _asking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _asking = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore risposta: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    final art =
        plan.allArtworks.where((a) => a.id == widget.artwork.id).firstOrNull ??
        widget.artwork;
    final inFocus = plan.isInFocus(art.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(art.title, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => plan.toggleFocus(art.id),
            child: Text(
              inFocus ? 'Nel percorso ✓' : '+ Percorso',
              style: TextStyle(
                color: inFocus
                    ? const Color(0xFF1F5C4E)
                    : const Color(0xFF8C2D19),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Hero(
                tag: 'artwork_${art.code}',
                child: ArtworkPhoto(artwork: art),
              ),
            ),
          ),
          const SizedBox(height: 14),

          Row(
            children: [
              StatusBadge(status: art.status, compact: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  art.hasMappedLocation
                      ? '${art.floorLabel} · ${art.room}'
                      : 'Posizione in planimetria da verificare',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF52524E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          Text(
            art.title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: Color(0xFF141414),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${art.artist} · ${art.period} · ${art.code}',
            style: const TextStyle(fontSize: 13, color: Color(0xFF6E6E6A)),
          ),
          const SizedBox(height: 2),
          const Text(
            'Foto: Wikimedia Commons (CC BY-SA / Pubblico Dominio)',
            style: TextStyle(fontSize: 10.8, color: Color(0xFF9C9992)),
          ),

          if (!art.isExhibited && art.statusNote.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Text(
                art.statusNote,
                style: const TextStyle(
                  color: Color(0xFF78350F),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),
          if (art.hasMappedLocation)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  plan.focusOnMap(art);
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.map_outlined, size: 18),
                label: const Text('Mostra sulla planimetria'),
              ),
            ),

          const SizedBox(height: 16),
          SimpleMarkdownText(
            art.description,
            style: const TextStyle(
              fontSize: 15,
              height: 1.55,
              color: Color(0xFF262624),
            ),
          ),

          const SizedBox(height: 22),
          const Divider(),
          const SizedBox(height: 14),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Curiosità su quest\'opera',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF141414),
                ),
              ),
              TextButton(
                onPressed: _openStyleSheet,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  '${_language.toUpperCase()} · ${_tone == 'kids'
                      ? 'Bambini'
                      : _tone == 'expert'
                      ? 'Esperto'
                      : 'Standard'} ▾',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF52524E),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          for (final hook in curiosityHooksFor(art))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _asking ? null : () => _sendQuestion(hook),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE4E4E0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          hook,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF141414),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_ios,
                        size: 13,
                        color: Color(0xFF8C2D19),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_messages.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final m in _messages)
              _MessageCard(
                answer: m,
                speaking: _speakingMsgId == m.hashCode,
                progress: _voice.progress,
                onToggleSpeak: () => _toggleSpeakAnswer(m),
              ),
          ],

          if (_asking)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Elaborazione risposta...',
                    style: TextStyle(fontSize: 13, color: Color(0xFF6E6E6A)),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _questionCtrl,
                  decoration: InputDecoration(
                    hintText: _listening
                        ? 'Registrazione attiva... tocca ■ per trascrivere'
                        : 'Scrivi una domanda...',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted: (_) => _sendQuestion(),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: _asking ? null : _toggleDictation,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _listening
                        ? const Color(0xFF9B2B23)
                        : const Color(0xFFF3F2EE),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _listening
                          ? const Color(0xFF9B2B23)
                          : const Color(0xFFE4E4E0),
                    ),
                  ),
                  child: Center(
                    child: MicGlyphIcon(
                      listening: _listening,
                      size: 19,
                      color: _listening
                          ? Colors.white
                          : const Color(0xFF141414),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _asking ? null : () => _sendQuestion(),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.all(12),
                  minimumSize: const Size(46, 46),
                ),
                child: const Icon(Icons.arrow_upward, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final GuideAnswer answer;
  final bool speaking;
  final ValueNotifier<double?> progress;
  final VoidCallback onToggleSpeak;

  const _MessageCard({
    required this.answer,
    required this.speaking,
    required this.progress,
    required this.onToggleSpeak,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF141414),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                answer.question,
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE4E4E0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SpokenHighlightText(
                  text: answer.answer,
                  active: speaking,
                  progress: progress,
                  accent: const Color(0xFF9B2B23),
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.48,
                    color: Color(0xFF141414),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SpeakReplyButton(
                      speaking: speaking,
                      accent: const Color(0xFF9B2B23),
                      onTap: onToggleSpeak,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${answer.llmProvider} · ${answer.llmModel} · ${answer.latencyMs} ms',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF8C8C87),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

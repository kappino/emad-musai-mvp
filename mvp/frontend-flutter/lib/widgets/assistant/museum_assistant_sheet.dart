/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artwork.dart';
import '../../providers/visit_plan_provider.dart';
import '../../repositories/museum_repository.dart';
import '../../screens/artwork_detail_screen.dart';
import '../../services/voice_guide_service.dart';
import '../../services/voice_input_service.dart';
import '../../theme/museum_theme.dart';

/// Assistente conversazionale globale in-app (bolla + chat sheet).
/// La cronologia e lo stato di ascolto/lettura sono effimeri; il contesto museo
/// viene letto dai provider e le azioni di navigazione vengono delegate al flusso host.
class MuseumAssistantSheet extends StatefulWidget {
  const MuseumAssistantSheet({super.key});

  @override
  State<MuseumAssistantSheet> createState() => _MuseumAssistantSheetState();
}

class _MuseumAssistantSheetState extends State<MuseumAssistantSheet> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final VoiceGuideService _voice = VoiceGuideService();
  final VoiceInputService _voiceInput = VoiceInputService();
  final List<AssistantReply> _history = [];
  bool _loading = false;
  bool _listening = false;
  int? _speakingIndex;

  @override
  void dispose() {
    _voice.dispose();
    _voiceInput.dispose();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toggleSpeakReply(int idx, String text) async {
    if (_speakingIndex == idx) {
      await _voice.stop();
      if (mounted) setState(() => _speakingIndex = null);
      return;
    }
    setState(() => _speakingIndex = idx);
    await _voice.speak(
      text,
      language: 'it',
      onDone: () {
        if (mounted && _speakingIndex == idx) {
          setState(() => _speakingIndex = null);
        }
      },
    );
  }

  Future<void> _toggleDictation() async {
    final err = await _voiceInput.toggle(
      language: 'it',
      onText: (text, _) {
        if (!mounted) return;
        setState(() {
          _ctrl.text = text;
          _ctrl.selection = TextSelection.collapsed(offset: text.length);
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

  List<String> _starterPrompts(bool isUffizi) => isUffizi
      ? const [
          'Dove trovo il Tondo Doni di Michelangelo?',
          'Ho circa 1 ora: che percorso mi consigli?',
          'Ci sono opere in prestito oggi agli Uffizi?',
        ]
      : const [
          'Ho 1 ora: cosa non devo perdere al MANN?',
          'Dove si trova l\'Ercole Farnese?',
          'Quali opere sono in prestito o restauro oggi?',
        ];

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ctrl.text).trim();
    if (text.length < 2 || _loading) return;
    if (preset == null) _ctrl.clear();
    setState(() => _loading = true);
    try {
      final plan = context.read<VisitPlanProvider>();
      final repo = context.read<MuseumRepository>();
      final res = await repo.chatAssistant(
        museumId: plan.activeMuseumId,
        message: text,
      );
      if (!mounted) return;
      setState(() {
        _history.add(res);
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Assistente non raggiungibile: $e')),
      );
    }
  }

  void _openArtworkById(int id, {required bool onMap}) {
    final plan = context.read<VisitPlanProvider>();
    final art = plan.allArtworks.where((a) => a.id == id).firstOrNull;
    if (art == null) return;
    Navigator.of(context).pop();
    if (onMap) {
      plan.focusOnMap(art);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ArtworkDetailScreen(artwork: art)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    final isUffizi = plan.isUffizi;
    final accent = MuseumTheme.accentFor(isUffizi);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: Column(
          children: [
            // Maniglia di trascinamento e intestazione editoriale.
            const SizedBox(height: 10),
            MuseumTheme.sheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isUffizi
                              ? 'Assistente · Galleria degli Uffizi'
                              : 'Assistente · MANN Napoli',
                          style: MuseumTheme.serifTitle(size: 17),
                        ),
                        const Text(
                          'Sale, percorsi a tempo e stato opere in tempo reale',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MuseumTheme.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Corpo della conversazione.
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                children: [
                  // Messaggio di benvenuto e suggerimenti per iniziare.
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: MuseumTheme.canvasFor(isUffizi),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: MuseumTheme.border),
                    ),
                    child: Text(
                      isUffizi
                          ? 'Benvenuto agli Uffizi. Chiedimi dove trovare un\'opera, un percorso in base al tempo che hai o quali sale visitare.'
                          : 'Benvenuto al MANN. Chiedimi dove trovare un\'opera, un percorso su misura o quali opere sono esposte oggi.',
                      style: const TextStyle(
                        fontSize: 13.8,
                        height: 1.45,
                        color: MuseumTheme.ink,
                      ),
                    ),
                  ),
                  if (_history.isEmpty) ...[
                    const SizedBox(height: 12),
                    for (final q in _starterPrompts(isUffizi))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _loading ? null : () => _send(q),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: MuseumTheme.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    q,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_ios,
                                  size: 12,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],

                  // Messaggi della conversazione.
                  for (var idx = 0; idx < _history.length; idx++) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: MuseumTheme.ink,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _history[idx].userMessage,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: MuseumTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SpokenHighlightText(
                            text: _history[idx].reply,
                            active: _speakingIndex == idx,
                            progress: _voice.progress,
                            accent: accent,
                            style: const TextStyle(
                              fontSize: 13.8,
                              height: 1.48,
                              color: MuseumTheme.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SpeakReplyButton(
                            speaking: _speakingIndex == idx,
                            accent: accent,
                            onTap: () =>
                                _toggleSpeakReply(idx, _history[idx].reply),
                          ),
                          if (_history[idx].suggestedArtworks.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            const Divider(height: 1),
                            const SizedBox(height: 8),
                            for (final ref in _history[idx].suggestedArtworks)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () => _openArtworkById(
                                          ref.id,
                                          onMap: false,
                                        ),
                                        child: Text(
                                          '${ref.title} · ${ref.room.split('·').first.trim()}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          _openArtworkById(ref.id, onMap: true),
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Mappa',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Consulto la guida del museo...',
                            style: TextStyle(
                              fontSize: 13,
                              color: MuseumTheme.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // Barra di inserimento del messaggio.
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: MuseumTheme.border)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        decoration: InputDecoration(
                          hintText: _listening
                              ? 'Registrazione attiva... tocca ■ per trascrivere'
                              : 'Chiedi una sala, un\'opera o un percorso...',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: _loading ? null : _toggleDictation,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: _listening
                              ? accent
                              : const Color(0xFFF3F2EE),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _listening ? accent : MuseumTheme.border,
                          ),
                        ),
                        child: Center(
                          child: MicGlyphIcon(
                            listening: _listening,
                            size: 19,
                            color: _listening ? Colors.white : MuseumTheme.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: _loading ? null : () => _send(),
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        padding: const EdgeInsets.all(11),
                        minimumSize: const Size(44, 44),
                      ),
                      child: const Icon(Icons.arrow_upward, size: 19),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

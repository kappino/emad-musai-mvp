import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/voice_guide_service.dart';
import '../services/voice_input_service.dart';
import '../theme/museum_theme.dart';
import '../widgets/artwork_photo.dart';
import '../widgets/status_badge.dart';
import '../widgets/tour_player_panels.dart';

/// Restituisce domande rapide contestuali all'opera (valide per tutte le 173 opere).
List<String> curiosityHooksFor(Artwork art) {
  if (!art.isExhibited) {
    return const [
      'Dove si trova oggi e quando torna?',
      'Perché quest\'opera è così celebre?',
      'Quale opera simile posso vedere qui vicino?',
    ];
  }
  return [
    'Dettaglio più curioso?',
    'Raccontamela in 30 secondi',
    if (art.artist.isNotEmpty && art.artist != 'Ignoto')
      'Chi era ${art.artist.split('(').first.trim()}?'
    else
      'Contesto storico e periodo?',
  ];
}

/// Player Audioguida ispirato a musa.guide:
/// - Top bar pulita con miniatura opera, titolo e Play/Pausa audio
/// - Vista centrata sull'opera con toggle immediato "Leggi testo" / "Mostra opera"
/// - Dock inferiore fisso con chip curiosità, campo "Chiedi qualsiasi cosa...",
///   pulsanti Mappa / Tappe e pillola "Prossima" con miniatura circolare della tappa successiva.
class TourPlayerScreen extends StatefulWidget {
  final String tourTitle;
  final List<Artwork> stops;
  final String initialTone;

  const TourPlayerScreen({
    super.key,
    required this.tourTitle,
    required this.stops,
    this.initialTone = 'standard',
  });

  @override
  State<TourPlayerScreen> createState() => _TourPlayerScreenState();
}

class _TourPlayerScreenState extends State<TourPlayerScreen> {
  late final PageController _pageCtrl;
  int _index = 0;
  bool _showText = false;
  String _language = 'it';
  late String _tone = widget.initialTone;

  final Map<int, List<GuideAnswer>> _answersByArtId = {};
  final List<GuideAnswer> _history = [];
  final Map<String, String> _narrations = {};
  final Set<String> _loadingNarrations = {};
  Timer? _narrationDebounce;
  final TextEditingController _inputCtrl = TextEditingController();
  final VoiceGuideService _voice = VoiceGuideService();
  final VoiceInputService _voiceInput = VoiceInputService();
  bool _asking = false;
  bool _speaking = false;
  int? _speakingAnswerId;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.stops.isNotEmpty) {
        _ensureNarration(0);
      }
    });
  }

  String _narrationKey(int idx) {
    final stop = widget.stops[idx];
    final next = idx + 1 < widget.stops.length ? widget.stops[idx + 1] : null;
    return '${stop.id}_${next?.id ?? 0}_${_language}_$_tone';
  }

  Future<String?> _ensureNarration(int idx) async {
    if (idx < 0 || idx >= widget.stops.length) return null;
    final key = _narrationKey(idx);
    if (_narrations.containsKey(key)) return _narrations[key];
    if (_loadingNarrations.contains(key)) return null;

    final stop = widget.stops[idx];
    // Una tappa indisponibile resta nel flusso editoriale ma non genera
    // narrazione AI/audio che possa far credere che l'opera sia visitabile.
    if (!stop.isExhibited) return null;
    final next = idx + 1 < widget.stops.length ? widget.stops[idx + 1] : null;
    setState(() => _loadingNarrations.add(key));
    try {
      final repo = context.read<MuseumRepository>();
      final text = await repo.narrateTourStop(
        artwork: stop,
        nextArtwork: next,
        stepIndex: idx + 1,
        totalSteps: widget.stops.length,
        tourTitle: widget.tourTitle,
        language: _language,
        tone: _tone,
      );
      if (!mounted) return null;
      setState(() {
        _loadingNarrations.remove(key);
        if (text.isNotEmpty) _narrations[key] = text;
      });
      if (text.isNotEmpty && idx == _index) {
        _voice.prefetch(text, language: _language);
      }
      return text;
    } catch (_) {
      if (mounted) {
        setState(() => _loadingNarrations.remove(key));
      }
      return null;
    }
  }

  @override
  void dispose() {
    _narrationDebounce?.cancel();
    _voice.dispose();
    _voiceInput.dispose();
    _pageCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleDictation() async {
    if (_speaking) {
      await _voice.stop();
      if (mounted) setState(() => _speaking = false);
    }
    final err = await _voiceInput.toggle(
      language: _language,
      onText: (text, _) {
        if (!mounted) return;
        setState(() {
          _inputCtrl.text = text;
          _inputCtrl.selection = TextSelection.collapsed(offset: text.length);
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

  Artwork get _current => widget.stops[_index];

  Future<void> _toggleVoice(Artwork art) async {
    if (!art.isExhibited) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${art.title}: ${art.statusNote.isNotEmpty ? art.statusNote : art.statusLabel}. Puoi proseguire con la tappa successiva.',
          ),
        ),
      );
      return;
    }
    if (_speaking) {
      await _voice.stop();
      if (mounted) {
        setState(() {
          _speaking = false;
          _speakingAnswerId = null;
        });
      }
      return;
    }
    setState(() {
      _speaking = true;
      _speakingAnswerId = null;
    });
    final key = _narrationKey(_index);
    final narrated = _narrations[key] ?? await _ensureNarration(_index);
    if (!mounted || !_speaking) return;
    final rawText = (narrated != null && narrated.isNotEmpty)
        ? narrated
        : art.description;
    await _voice.speak(
      rawText,
      language: _language,
      onDone: () {
        if (mounted) setState(() => _speaking = false);
      },
    );
  }

  Future<void> _toggleAnswerVoice(GuideAnswer ans) async {
    if (_speakingAnswerId == ans.hashCode) {
      await _voice.stop();
      if (mounted) setState(() => _speakingAnswerId = null);
      return;
    }
    setState(() {
      _speaking = false;
      _speakingAnswerId = ans.hashCode;
    });
    await _voice.speak(
      ans.answer,
      language: ans.language.isNotEmpty ? ans.language : _language,
      onDone: () {
        if (mounted && _speakingAnswerId == ans.hashCode) {
          setState(() => _speakingAnswerId = null);
        }
      },
    );
  }

  Future<void> _ask(Artwork art, [String? preset]) async {
    final q = (preset ?? _inputCtrl.text).trim();
    if (q.length < 3 || _asking) return;
    if (preset == null) _inputCtrl.clear();
    setState(() {
      _asking = true;
      _showText = true; // passa alla vista testo/conversazione automaticamente
    });
    try {
      final repo = context.read<MuseumRepository>();
      final ans = await repo.askGuide(
        artwork: art,
        question: q,
        language: _language,
        tone: _tone,
        tourTitle: widget.tourTitle,
        tourStopIds: widget.stops.map((s) => s.id).toList(),
        history: _history,
      );
      if (!mounted) return;
      setState(() {
        _history.add(ans);
        _answersByArtId.putIfAbsent(art.id, () => []).add(ans);
        _asking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _asking = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore guida: $e')));
    }
  }

  void _openStopsDrawer() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: MuseumTheme.sheetShape,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.85,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 10),
            MuseumTheme.sheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${widget.tourTitle} (${widget.stops.length} tappe)',
                      style: MuseumTheme.serifTitle(size: 16.5),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: widget.stops.length,
                itemBuilder: (_, i) {
                  final s = widget.stops[i];
                  final active = i == _index;
                  return ListTile(
                    selected: active,
                    leading: ArtworkPhoto(
                      artwork: s,
                      width: 42,
                      height: 42,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    title: Text(
                      '${i + 1}. ${s.title}',
                      style: TextStyle(
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      s.isExhibited
                          ? '${s.floorLabel} · ${s.room.split('·').first.trim()}'
                          : '${s.statusLabel}${s.statusNote.isEmpty ? '' : ' · ${s.statusNote}'}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: s.isExhibited
                            ? MuseumTheme.mutedInk
                            : const Color(0xFF92400E),
                      ),
                    ),
                    trailing: active
                        ? const Icon(Icons.graphic_eq, size: 18)
                        : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      _pageCtrl.jumpToPage(i);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openStyleSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: MuseumTheme.sheetShape,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Lingua e stile', style: MuseumTheme.serifTitle(size: 17)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (code, label) in [
                    ('it', 'Italiano'),
                    ('en', 'English'),
                    ('es', 'Español'),
                    ('fr', 'Français'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _language == code,
                      onSelected: (_) {
                        setState(() => _language = code);
                        setModal(() {});
                        _ensureNarration(_index);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (code, label) in [
                    ('standard', 'Divulgativo'),
                    ('kids', 'Bambini'),
                    ('expert', 'Esperto'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _tone == code,
                      onSelected: (_) {
                        setState(() => _tone = code);
                        setModal(() {});
                        _ensureNarration(_index);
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

  void _goTo(int nextIndex) {
    if (nextIndex < 0 || nextIndex >= widget.stops.length) return;
    final plan = context.read<VisitPlanProvider>();
    if (_current.isExhibited && !plan.isVisited(_current.id)) {
      plan.toggleVisited(_current.id);
    }
    _pageCtrl.animateToPage(
      nextIndex,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    final accent = MuseumTheme.accentFor(plan.isUffizi);
    final art = _current;
    final isLast = _index == widget.stops.length - 1;
    final nextArt = isLast ? null : widget.stops[_index + 1];
    final hooks = [
      if (!isLast) 'Cosa vediamo dopo?',
      ...curiosityHooksFor(art),
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.close, size: 22),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            ArtworkPhoto(
              artwork: art,
              width: 30,
              height: 30,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    art.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: MuseumTheme.ink,
                    ),
                  ),
                  Text(
                    '${art.floorLabel} · ${art.room.split('·').first.trim()}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: MuseumTheme.mutedInk,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Lingua e tono',
            icon: Text(
              _language.toUpperCase(),
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: MuseumTheme.mutedInk,
              ),
            ),
            onPressed: _openStyleSheet,
          ),
          IconButton(
            tooltip: _speaking ? 'Ferma audio' : 'Ascolta guida',
            icon: Icon(
              _speaking
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_filled_rounded,
              size: 30,
              color: _speaking ? accent : MuseumTheme.ink,
            ),
            onPressed: () => _toggleVoice(art),
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2.5),
          child: LinearProgressIndicator(
            value: (_index + 1) / widget.stops.length,
            minHeight: 2.5,
            backgroundColor: const Color(0xFFECEAE4),
            color: accent,
          ),
        ),
      ),
      body: Column(
        children: [
          // Center stage: Artwork-first OR Editorial Transcript + Chat
          Expanded(
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: widget.stops.length,
              onPageChanged: (i) {
                _voice.stop();
                setState(() {
                  _index = i;
                  _speaking = false;
                  _speakingAnswerId = null;
                });
                _narrationDebounce?.cancel();
                _narrationDebounce = Timer(
                  const Duration(milliseconds: 450),
                  () {
                    if (mounted && _index == i) _ensureNarration(i);
                  },
                );
              },
              itemBuilder: (context, idx) {
                final stop = widget.stops[idx];
                final answers = _answersByArtId[stop.id] ?? const [];

                if (!_showText) {
                  return TourPlayerArtworkView(artwork: stop);
                }

                final narrationKey = _narrationKey(idx);
                final narration = _narrations[narrationKey];
                final isNarrating = _loadingNarrations.contains(narrationKey);
                final nextStop = idx + 1 < widget.stops.length
                    ? widget.stops[idx + 1]
                    : null;

                return TourPlayerConversationView(
                  artwork: stop,
                  nextArtwork: nextStop,
                  narration: narration,
                  isNarrating: isNarrating,
                  isSpeaking: _speaking && idx == _index,
                  isAsking: _asking,
                  answers: answers,
                  speakingAnswerId: _speakingAnswerId,
                  speechProgress: _voice.progress,
                  accent: accent,
                  onGenerateNarration: () => _ensureNarration(idx),
                  onOpenNext: () => _goTo(idx + 1),
                  onSpeakAnswer: _toggleAnswerVoice,
                );
              }
              },
            ),
          ),

          // Quick actions are a separate presentation component.
          TourPlayerQuickActions(
            showText: _showText,
            hooks: hooks,
            isAsking: _asking,
            onToggleText: () {
              setState(() => _showText = !_showText);
              if (_showText) _ensureNarration(_index);
            },
            onAsk: (question) => _ask(art, question),
          ),

          TourPlayerComposer(
            controller: _inputCtrl,
            accent: accent,
            isListening: _listening,
            isAsking: _asking,
            currentStep: _index + 1,
            totalSteps: widget.stops.length,
            nextArtwork: nextArt,
            isLastStep: isLast,
            onToggleDictation: _toggleDictation,
            onSend: () => _ask(art),
            onInputChanged: () => setState(() {}),
            onSubmit: (_) => _ask(art),
            onOpenStops: _openStopsDrawer,
            onOpenMap: () {
              plan.focusOnMap(art);
              Navigator.of(context).pop();
            },
            onAdvance: () {
              if (isLast) {
                if (_current.isExhibited && !plan.isVisited(_current.id)) {
                  plan.toggleVisited(_current.id);
                }
                Navigator.of(context).pop();
              } else {
                _goTo(_index + 1);
              }
            },
          ),
        ],
      ),
    );
  }
}

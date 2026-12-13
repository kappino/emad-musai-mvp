import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/voice_guide_service.dart';
import '../theme/museum_theme.dart';
import '../widgets/artwork_photo.dart';
import '../widgets/simple_markdown_text.dart';
import '../widgets/status_badge.dart';

/// Restituisce domande curiose e specifiche per l'opera.
List<String> curiosityHooksFor(Artwork art) {
  final t = art.title.toLowerCase();
  if (!art.isExhibited) {
    return [
      'Dove si trova oggi e quando torna?',
      'Perché quest\'opera è così celebre?',
      'Quale opera simile posso vedere qui vicino?',
    ];
  }
  if (t.contains('ercole')) {
    return [
      'Cosa nasconde dietro la schiena?',
      'Perché sembra esausto?',
      'Come fu ritrovata?',
    ];
  }
  if (t.contains('alessandro') || t.contains('isso')) {
    return [
      'Dov\'è Dario III nella scena?',
      'Quante tessere ci sono?',
      'Cosa accade in questo istante?',
    ];
  }
  if (t.contains('cave canem')) {
    return ['Avvertimento o ironia?', 'Dove si trovava nella casa?'];
  }
  if (t.contains('toro farnese')) {
    return ['Che scena sta accadendo?', 'È davvero un unico blocco?'];
  }
  if (t.contains('doriforo')) {
    return ['Cos\'è il chiasmo?', 'Cosa teneva in mano?'];
  }
  if (t.contains('callipigia')) {
    return ['Perché "Callipigia"?', 'Cosa c\'è di innovativo?'];
  }
  if (t.contains('atlante')) {
    return ['Cosa c\'è sul globo?', 'Perché è unico?'];
  }
  if (t.contains('saffo') || t.contains('stilo')) {
    return ['Era davvero Saffo?', 'Cosa raccontano stilo e tavolette?'];
  }
  if (t.contains('corridori')) {
    return ['Di cosa sono fatti gli occhi?', 'Dove furono trovati?'];
  }
  if (t.contains('tirannicidi')) {
    return ['Chi erano Armodio e Aristogitone?', 'Simbolo della democrazia?'];
  }
  if (t.contains('venere') && t.contains('nascita')) {
    return ['Chi sono le figure ai lati?', 'Perché su tela e non tavola?'];
  }
  if (t.contains('primavera')) {
    return ['In che ordine leggerla?', 'Quante specie di fiori ci sono?'];
  }
  if (t.contains('tondo doni')) {
    return ['Unica tavola di Michelangelo?', 'Chi disegnò la cornice?'];
  }
  if (t.contains('annunciazione') || t.contains('magi')) {
    return ['Tecnica di Leonardo qui?', 'Perché rimase incompiuta?'];
  }
  if (t.contains('medusa')) {
    return ['Perché su uno scudo?', 'Come ottiene il 3D?'];
  }
  if (t.contains('urbino')) {
    return ['Cosa simboleggia il cagnolino?', 'Perché rivoluzionò il nudo?'];
  }
  return [
    'Dettaglio più curioso?',
    'Raccontamela in 30 secondi',
    'Contesto storico?',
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

  const TourPlayerScreen({
    super.key,
    required this.tourTitle,
    required this.stops,
  });

  @override
  State<TourPlayerScreen> createState() => _TourPlayerScreenState();
}

class _TourPlayerScreenState extends State<TourPlayerScreen> {
  late final PageController _pageCtrl;
  int _index = 0;
  bool _showText = false;
  String _language = 'it';
  String _tone = 'standard';

  final Map<int, List<GuideAnswer>> _answersByArtId = {};
  final TextEditingController _inputCtrl = TextEditingController();
  final VoiceGuideService _voice = VoiceGuideService();
  bool _asking = false;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
  }

  @override
  void dispose() {
    _voice.dispose();
    _pageCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  Artwork get _current => widget.stops[_index];

  Future<void> _toggleVoice(Artwork art) async {
    if (_speaking) {
      await _voice.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    setState(() => _speaking = true);
    await _voice.speak(
      '${art.title}, di ${art.artist}. ${art.description}',
      language: _language,
      onDone: () {
        if (mounted) setState(() => _speaking = false);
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
      );
      if (!mounted) return;
      setState(() {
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.85,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD6D3CB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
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
                      '${s.floorLabel} · ${s.room.split('·').first.trim()}',
                      style: const TextStyle(fontSize: 11.5),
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
    final hooks = curiosityHooksFor(art);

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
                });
              },
              itemBuilder: (context, idx) {
                final stop = widget.stops[idx];
                final answers = _answersByArtId[stop.id] ?? const [];

                if (!_showText) {
                  // VISTA OPERA (stile musa.guide: pulita, ariosa, foto grande al centro)
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                    child: Column(
                      children: [
                        if (!stop.isExhibited)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [StatusBadge(status: stop.status)],
                            ),
                          ),
                        Expanded(
                          child: Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: ArtworkPhoto(
                                artwork: stop,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          stop.title,
                          textAlign: TextAlign.center,
                          style: MuseumTheme.serifTitle(size: 19),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${stop.artist} · ${stop.period}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: MuseumTheme.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                // VISTA TESTO & CONVERSAZIONE (stile musa.guide: testo grande leggibile in sala)
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  children: [
                    if (!stop.isExhibited && stop.statusNote.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          stop.statusNote,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF78350F),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    SimpleMarkdownText(
                      stop.description,
                      style: const TextStyle(
                        fontSize: 16.2,
                        height: 1.58,
                        color: Color(0xFF232220),
                      ),
                    ),
                    if (answers.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Divider(),
                      const SizedBox(height: 10),
                      for (final ans in answers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ans.question,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(height: 5),
                              SimpleMarkdownText(
                                ans.answer,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  height: 1.55,
                                  color: MuseumTheme.ink,
                                ),
                              ),
                            ],
                          ),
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
                              'Sto rispondendo...',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: MuseumTheme.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),

          // Docked Musa-style Bottom Controls:
          // 1) Scrollable pill bar: [Leggi testo / Mostra opera] + curiosity hooks
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                ActionChip(
                  avatar: Icon(
                    _showText ? Icons.image_outlined : Icons.subject_rounded,
                    size: 16,
                    color: MuseumTheme.ink,
                  ),
                  label: Text(
                    _showText ? 'Mostra opera' : 'Leggi testo',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  backgroundColor: const Color(0xFFF3F2EE),
                  onPressed: () => setState(() => _showText = !_showText),
                ),
                const SizedBox(width: 6),
                for (final h in hooks) ...[
                  ActionChip(
                    label: Text(h, style: const TextStyle(fontSize: 12)),
                    backgroundColor: Colors.white,
                    onPressed: _asking ? null : () => _ask(art, h),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),

          // 2) "Chiedi qualsiasi cosa..." pill input + bottom action row
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFECEAE4))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _inputCtrl,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Chiedi qualsiasi cosa su quest\'opera...',
                      hintStyle: const TextStyle(
                        color: Color(0xFF9C9992),
                        fontSize: 13.5,
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF6F5F2),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: accent, width: 1.2),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _inputCtrl.text.trim().isEmpty
                              ? Icons.mic_none_rounded
                              : Icons.arrow_upward_rounded,
                          size: 20,
                          color: MuseumTheme.ink,
                        ),
                        onPressed: () {
                          if (_inputCtrl.text.trim().length >= 3) {
                            _ask(art);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Input vocale in arrivo nel prossimo step.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _ask(art),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      // Tappe list pill
                      OutlinedButton.icon(
                        onPressed: _openStopsDrawer,
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                        ),
                        icon: const Icon(Icons.alt_route_rounded, size: 17),
                        label: Text(
                          '${_index + 1}/${widget.stops.length}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Map jump pill
                      OutlinedButton.icon(
                        onPressed: () {
                          plan.focusOnMap(art);
                          Navigator.of(context).pop();
                        },
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                        ),
                        icon: const Icon(Icons.map_outlined, size: 17),
                        label: const Text(
                          'Mappa',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      const Spacer(),
                      // Iconic Musa-style "Prossima" pill with circular next-artwork thumbnail!
                      FilledButton(
                        onPressed: isLast
                            ? () {
                                if (_current.isExhibited &&
                                    !plan.isVisited(_current.id)) {
                                  plan.toggleVisited(_current.id);
                                }
                                Navigator.of(context).pop();
                              }
                            : () => _goTo(_index + 1),
                        style: FilledButton.styleFrom(
                          backgroundColor: MuseumTheme.ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          padding: const EdgeInsets.fromLTRB(16, 7, 8, 7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isLast ? 'Fine ✓' : 'Prossima',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (nextArt != null) ...[
                              const SizedBox(width: 8),
                              ClipOval(
                                child: ArtworkPhoto(
                                  artwork: nextArt,
                                  width: 26,
                                  height: 26,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

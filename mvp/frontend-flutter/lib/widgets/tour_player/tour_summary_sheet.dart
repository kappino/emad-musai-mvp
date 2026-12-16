/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';

class TourSummaryConfig {
  final String tone;
  final List<Artwork> stops;

  const TourSummaryConfig({required this.tone, required this.stops});
}

/// Mostra il sommario del percorso selezionato con opzioni di personalizzazione
/// (pubblico/tono, eventuale disclaimer per bambini su percorsi lunghi, focus AI)
/// prima di avviare il [TourPlayerScreen].
/// Permette al visitatore di rivedere, configurare e confermare le tappe prima della riproduzione.
/// Restituisce un oggetto con le scelte effettuate, senza modificare il piano di visita attivo.
Future<TourSummaryConfig?> showTourSummarySheet(
  BuildContext context, {
  required String title,
  required List<Artwork> stops,
  required Color accent,
  String? durationNote,
  String? durationDetail,
}) {
  return showModalBottomSheet<TourSummaryConfig>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: MuseumTheme.sheetShape,
    builder: (ctx) => _TourSummarySheet(
      title: title,
      stops: stops,
      accent: accent,
      durationNote: durationNote,
      durationDetail: durationDetail,
    ),
  );
}

class _TourSummarySheet extends StatefulWidget {
  final String title;
  final List<Artwork> stops;
  final Color accent;
  final String? durationNote;
  final String? durationDetail;

  const _TourSummarySheet({
    required this.title,
    required this.stops,
    required this.accent,
    this.durationNote,
    this.durationDetail,
  });

  @override
  State<_TourSummarySheet> createState() => _TourSummarySheetState();
}

class _TourSummarySheetState extends State<_TourSummarySheet> {
  String _tone = 'standard';
  bool _kidsCompact = false;
  bool _focusCuriosity = true;
  bool _focusConcise = false;
  bool _focusHistory = false;

  @override
  Widget build(BuildContext context) {
    final totalStops = widget.stops.length;
    final estMinutes = (totalStops * 4).clamp(10, 180);
    final isLongForKids = _tone == 'kids' && totalStops > 8;
    final floors = widget.stops.map((s) => s.floorLabel).toSet().toList();
    final preview = widget.stops.take(4).toList();

    final effectiveStops = (isLongForKids && _kidsCompact)
        ? widget.stops.take(6).toList()
        : widget.stops;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: MuseumTheme.sheetHandle()),
              const SizedBox(height: 14),
              Text(
                widget.title,
                style: MuseumTheme.serifTitle(size: 20),
              ),
              const SizedBox(height: 6),
              Text(
                '${effectiveStops.length} tappe · ${widget.durationNote != null && effectiveStops.length == totalStops ? widget.durationNote : widget.durationNote != null ? 'durata da stimare' : '~${(effectiveStops.length * 4).clamp(10, 180)} min'} · ${floors.join(', ')}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: MuseumTheme.mutedInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.durationDetail != null &&
                  effectiveStops.length == totalStops) ...[
                const SizedBox(height: 4),
                Text(
                  widget.durationDetail!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF6F5F1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: MuseumTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ANTEPRIMA TAPPE',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: MuseumTheme.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < preview.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '${i + 1}. ${preview[i].title} (${preview[i].floorLabel})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: MuseumTheme.ink,
                          ),
                        ),
                      ),
                    if (totalStops > preview.length)
                      Text(
                        '+ altre ${totalStops - preview.length} opere nel percorso',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: MuseumTheme.mutedInk,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Stile della guida AI',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MuseumTheme.ink,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _toneChip('standard', 'Standard'),
                  _toneChip('kids', 'Bambini / Famiglie'),
                  _toneChip('expert', 'Esperto'),
                ],
              ),
              if (isLongForKids) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8EC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE6C88A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Percorso impegnativo per bambini ($totalStops tappe${widget.durationNote != null ? '' : ', ~$estMinutes min'}): adattiamo comunque il tono AI, ma puoi ridurlo alle 6 opere principali.',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Color(0xFF6B4E16),
                        ),
                      ),
                      const SizedBox(height: 4),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: widget.accent,
                        value: _kidsCompact,
                        onChanged: (v) =>
                            setState(() => _kidsCompact = v ?? false),
                        title: const Text(
                          'Riduci a 6 tappe principali (consigliato)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF543C0E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Preferenze narrazione',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MuseumTheme.ink,
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: widget.accent,
                value: _focusCuriosity,
                onChanged: (v) =>
                    setState(() => _focusCuriosity = v ?? true),
                title: const Text(
                  'Privilegia curiosità e dettagli visivi',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: widget.accent,
                value: _focusConcise,
                onChanged: (v) => setState(() => _focusConcise = v ?? false),
                title: const Text(
                  'Spiegazioni brevi per ascolto rapido',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: widget.accent,
                value: _focusHistory,
                onChanged: (v) => setState(() => _focusHistory = v ?? false),
                title: const Text(
                  'Approfondisci contesto storico e mitologico',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: widget.accent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.pop(
                    context,
                    TourSummaryConfig(tone: _tone, stops: effectiveStops),
                  );
                },
                child: Text(
                  'Inizia percorso (${effectiveStops.length} tappe)',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toneChip(String value, String label) {
    final selected = _tone == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: widget.accent.withValues(alpha: 0.14),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? widget.accent : MuseumTheme.ink,
      ),
      side: BorderSide(
        color: selected ? widget.accent : MuseumTheme.border,
      ),
      onSelected: (_) => setState(() => _tone = value),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../models/map_graph.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';
import '../widgets/common/simple_markdown_text.dart';

class CuratorArtworkEditorScreen extends StatefulWidget {
  final Artwork? existing;
  final String museumId;
  final String? initialRawNotes;

  const CuratorArtworkEditorScreen({
    super.key,
    required this.museumId,
    this.existing,
    this.initialRawNotes,
  });

  @override
  State<CuratorArtworkEditorScreen> createState() =>
      _CuratorArtworkEditorScreenState();
}

class _CuratorArtworkEditorScreenState
    extends State<CuratorArtworkEditorScreen> {
  late final TextEditingController _code;
  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _period;
  late final TextEditingController _room;
  late final TextEditingController _statusNote;
  late final TextEditingController _rawNotes;
  late final TextEditingController _summary;
  late final TextEditingController _description;

  int _floor = 0;
  double? _pickedMapX;
  double? _pickedMapY;
  String _status = 'exhibited';
  bool _generating = false;
  bool _saving = false;
  bool _previewMarkdown = false;

  String _floorLabel(int floor) =>
      widget.museumId == 'uffizi' ? '$floor° Piano' : 'Livello $floor';

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(
      text: e?.code ?? (widget.museumId == 'uffizi' ? 'UFF-' : 'MANN-'),
    );
    _title = TextEditingController(text: e?.title ?? '');
    _artist = TextEditingController(text: e?.artist ?? '');
    _period = TextEditingController(text: e?.period ?? '');
    _room = TextEditingController(text: e?.room ?? '');
    _statusNote = TextEditingController(text: e?.statusNote ?? '');
    _rawNotes = TextEditingController(text: widget.initialRawNotes ?? '');
    _summary = TextEditingController(text: e?.summary ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _floor = e?.floor ?? (widget.museumId == 'uffizi' ? 2 : 0);
    _pickedMapX = e?.mapX;
    _pickedMapY = e?.mapY;
    _status = e?.status ?? 'exhibited';
  }

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _artist.dispose();
    _period.dispose();
    _room.dispose();
    _statusNote.dispose();
    _rawNotes.dispose();
    _summary.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _generateDraft() async {
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci almeno il titolo dell\'opera.'),
        ),
      );
      return;
    }
    setState(() => _generating = true);
    try {
      final notes = _rawNotes.text.trim().isNotEmpty
          ? _rawNotes.text.trim()
          : [
              if (_room.text.trim().isNotEmpty)
                'Collocazione: ${_room.text.trim().replaceAll(' (Open Data)', '')}',
              if (_summary.text.trim().isNotEmpty)
                'Nota esistente: ${_summary.text.trim()}',
            ].join('. ');
      final draft = await context.read<MuseumRepository>().generateCuratorDraft(
        title: _title.text.trim(),
        artist: _artist.text.trim(),
        period: _period.text.trim(),
        rawNotes: notes,
      );
      if (!mounted) return;
      setState(() {
        _summary.text = draft.summary;
        _description.text = draft.description;
        _generating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Scheda generata da ${draft.llmProvider}/${draft.llmModel} in ${draft.latencyMs} ms!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Errore generazione bozza: $e')));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final e = widget.existing;
      final room = _room.text.trim();
      final keepPosition = e != null && e.floor == _floor && e.room == room;
      final art = Artwork(
        id: e?.id ?? 0,
        museumId: e?.museumId ?? widget.museumId,
        code: _code.text.trim(),
        title: _title.text.trim(),
        artist: _artist.text.trim().isEmpty ? 'Ignoto' : _artist.text.trim(),
        period: _period.text.trim().isEmpty
            ? 'Età classica'
            : _period.text.trim(),
        floor: _floor,
        floorLabel: e != null && e.floor == _floor
            ? e.floorLabel
            : _floorLabel(_floor),
        room: room,
        roomOrder: keepPosition ? e.roomOrder : 999,
        mapX: _pickedMapX ?? (keepPosition ? e.mapX : 0.5),
        mapY: _pickedMapY ?? (keepPosition ? e.mapY : 0.5),
        status: _status,
        statusNote: _status == 'exhibited' ? '' : _statusNote.text.trim(),
        summary: _summary.text.trim(),
        description: _description.text.trim(),
        imageUrl: e?.imageUrl ?? '',
        updatedAt: DateTime.now(),
      );
      final saved = await context.read<MuseumRepository>().saveArtwork(
        art,
        isNew: widget.existing == null,
      );
      if (!mounted) return;
      context.read<VisitPlanProvider>().applyArtworkUpdate(saved);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore salvataggio: $e')));
    }
  }

  String _mapAssetForFloor() {
    if (widget.museumId == 'uffizi') {
      return _floor == 1
          ? 'assets/images/maps/uffizi_level_1.png'
          : 'assets/images/maps/uffizi_level_2.png';
    }
    return switch (_floor) {
      -1 => 'assets/images/maps/mann_level_-1.png',
      1 => 'assets/images/maps/mann_level_1.png',
      2 => 'assets/images/maps/mann_level_2.png',
      _ => 'assets/images/maps/mann_level_0.png',
    };
  }

  Future<void> _openMapPinPicker() async {
    var tempX = _pickedMapX ?? 0.5;
    var tempY = _pickedMapY ?? 0.5;
    String? snappedRoom;
    final floorArtworks = context
        .read<VisitPlanProvider>()
        .allArtworks
        .where(
          (a) =>
              a.floor == _floor &&
              a.id != widget.existing?.id &&
              !a.room.contains('(Open Data)'),
        )
        .toList();
    List<MapNode> roomNodes = const [];
    try {
      final graph = await context.read<MuseumRepository>().getCuratorMapGraph();
      roomNodes = graph.nodes
          .where((n) => n.floor == _floor && n.nodeType == 'room')
          .toList(growable: false);
    } catch (_) {}
    if (!mounted) return;
    final txCtrl = TransformationController();

    void zoomBy(double factor) {
      final current = txCtrl.value.getMaxScaleOnAxis();
      final next = (current * factor).clamp(1.0, 4.0);
      final ratio = next / current;
      txCtrl.value = txCtrl.value.clone()
        ..scaleByDouble(ratio, ratio, ratio, 1.0);
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Row(
            children: [
              Expanded(
                child: Text(
                  'Tocca la planimetria (${_floorLabel(_floor)})',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Zoom +',
                onPressed: () => zoomBy(1.4),
                icon: const Icon(Icons.zoom_in, size: 20),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Zoom -',
                onPressed: () => zoomBy(1 / 1.4),
                icon: const Icon(Icons.zoom_out, size: 20),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Reset zoom',
                onPressed: () => txCtrl.value = Matrix4.identity(),
                icon: const Icon(Icons.center_focus_strong, size: 18),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (_, box) {
                    final w = box.maxWidth;
                    final h = w * 0.72;
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: w,
                        height: h,
                        child: InteractiveViewer(
                          transformationController: txCtrl,
                          minScale: 1.0,
                          maxScale: 4.0,
                          child: GestureDetector(
                            onTapDown: (details) {
                              final nx = (details.localPosition.dx / w).clamp(
                                0.02,
                                0.98,
                              );
                              final ny = (details.localPosition.dy / h).clamp(
                                0.02,
                                0.98,
                              );
                              Artwork? nearest;
                              var bestDistSq = 0.04 * 0.04;
                              for (final a in floorArtworks) {
                                final dx = a.mapX - nx;
                                final dy = a.mapY - ny;
                                final dSq = dx * dx + dy * dy;
                                if (dSq <= bestDistSq) {
                                  bestDistSq = dSq;
                                  nearest = a;
                                }
                              }
                              setDlg(() {
                                if (nearest != null) {
                                  tempX = nearest.mapX;
                                  tempY = nearest.mapY;
                                  snappedRoom =
                                      !nearest.room.contains('(Open Data)')
                                      ? nearest.room
                                      : null;
                                } else {
                                  tempX = nx;
                                  tempY = ny;
                                  MapNode? hitZone;
                                  var bestZoneDist = double.infinity;
                                  for (final zn in roomNodes) {
                                    final d = math.sqrt(
                                      math.pow(zn.x - nx, 2) +
                                          math.pow(zn.y - ny, 2),
                                    );
                                    if (d <= zn.radius && d < bestZoneDist) {
                                      bestZoneDist = d;
                                      hitZone = zn;
                                    }
                                  }
                                  snappedRoom = hitZone?.label;
                                }
                              });
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.asset(
                                  _mapAssetForFloor(),
                                  fit: BoxFit.fill,
                                ),
                                for (final zn in roomNodes)
                                  Positioned(
                                    left: (zn.x - zn.radius) * w,
                                    top: zn.y * h - zn.radius * w,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: zn.radius * 2 * w,
                                        height: zn.radius * 2 * w,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF9B2B23)
                                              .withValues(alpha: 0.12),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: const Color(0xFF9B2B23)
                                                .withValues(alpha: 0.45),
                                            width: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                for (final a in floorArtworks)
                                  Positioned(
                                    left: a.mapX * w - 4,
                                    top: a.mapY * h - 4,
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  left: tempX * w - 14,
                                  top: tempY * h - 28,
                                  child: const Icon(
                                    Icons.location_on,
                                    color: Color(0xFF9B2B23),
                                    size: 28,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  snappedRoom != null
                      ? 'Agganciato a: $snappedRoom (la sala verrà compilata)'
                      : 'Nuovo pin libero (${(tempX * 100).round()}%, ${(tempY * 100).round()}%) · Pizzica o usa +/- per zoomare',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: snappedRoom != null
                        ? FontWeight.w600
                        : FontWeight.normal,
                    color: snappedRoom != null
                        ? const Color(0xFF2E7D32)
                        : Colors.black54,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Usa questo punto'),
            ),
          ],
        ),
      ),
    );
    txCtrl.dispose();
    if (confirmed == true && mounted) {
      setState(() {
        _pickedMapX = tempX;
        _pickedMapY = tempY;
        if (snappedRoom != null && snappedRoom!.isNotEmpty) {
          _room.text = snappedRoom!;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Nuova Opera' : 'Modifica Opera'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'Codice'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _floor,
                  decoration: const InputDecoration(labelText: 'Piano'),
                  items: [
                    for (final floor in {
                      if (widget.museumId != 'uffizi') -1,
                      if (widget.museumId != 'uffizi') 0,
                      1,
                      2,
                      _floor,
                    })
                      DropdownMenuItem(
                        value: floor,
                        child: Text(_floorLabel(floor)),
                      ),
                  ],
                  onChanged: (v) => setState(() => _floor = v ?? 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _openMapPinPicker,
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: Text(
              (_pickedMapX != null &&
                      (_pickedMapX != 0.5 || _pickedMapY != 0.5))
                  ? 'Pin impostato (${(_pickedMapX! * 100).round()}%, ${(_pickedMapY! * 100).round()}%) · Modifica'
                  : 'Posiziona su mappa (Tap-to-Pin)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Titolo opera'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _artist,
            decoration: const InputDecoration(labelText: 'Autore / Ambito'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _period,
            decoration: const InputDecoration(labelText: 'Periodo'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _room,
            decoration: const InputDecoration(labelText: 'Sala'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(
              labelText: 'Stato esposizione live',
            ),
            items: const [
              DropdownMenuItem(
                value: 'exhibited',
                child: Text('Esposta in sala'),
              ),
              DropdownMenuItem(
                value: 'on_loan',
                child: Text('In prestito temporaneo'),
              ),
              DropdownMenuItem(
                value: 'restoration',
                child: Text('In restauro'),
              ),
            ],
            onChanged: (v) => setState(() => _status = v ?? 'exhibited'),
          ),
          if (_status != 'exhibited') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _statusNote,
              decoration: const InputDecoration(
                labelText: 'Nota prestito / restauro (visibile ai visitatori)',
              ),
            ),
          ],
          const Divider(height: 28),
          Text(
            'Bozza automatica',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _rawNotes,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Appunti grezzi o dubbi da integrare (facoltativo su opere Open Data)',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _generating ? null : _generateDraft,
            icon: _generating
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.edit_note_rounded),
            label: const Text('Genera / arricchisci bozza scheda'),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Contenuto scheda (Markdown supportato)',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              TextButton.icon(
                onPressed: () =>
                    setState(() => _previewMarkdown = !_previewMarkdown),
                icon: Icon(
                  _previewMarkdown
                      ? Icons.edit_outlined
                      : Icons.visibility_outlined,
                  size: 17,
                ),
                label: Text(_previewMarkdown ? 'Modifica' : 'Anteprima'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_previewMarkdown)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: MuseumTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_summary.text.trim().isNotEmpty) ...[
                    SimpleMarkdownText(
                      _summary.text.trim(),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        color: MuseumTheme.ink,
                      ),
                    ),
                    const Divider(height: 20),
                  ],
                  SimpleMarkdownText(
                    _description.text.trim().isEmpty
                        ? '*Nessuna descrizione inserita.*'
                        : _description.text.trim(),
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.55,
                      color: Color(0xFF292524),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            TextField(
              controller: _summary,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Riassunto breve'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              maxLines: 5,
              decoration: const InputDecoration(labelText: 'Scheda completa'),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: const Text('Salva opera'),
          ),
        ],
      ),
    );
  }
}

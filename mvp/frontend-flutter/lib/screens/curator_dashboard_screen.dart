import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';
import '../widgets/artwork_photo.dart';
import '../widgets/curator_opendata_sheet.dart';
import '../widgets/curator_report_sheet.dart';
import '../widgets/simple_markdown_text.dart';
import '../widgets/status_badge.dart';
import 'admin_settings_screen.dart';
import 'curator_artwork_editor_screen.dart';
import 'curator_map_editor_screen.dart';
import 'curator_tour_editor_screen.dart';

class CuratorDashboardScreen extends StatefulWidget {
  const CuratorDashboardScreen({super.key});

  @override
  State<CuratorDashboardScreen> createState() => _CuratorDashboardScreenState();
}

class _CuratorDashboardScreenState extends State<CuratorDashboardScreen> {
  int _tab = 0;
  List<Artwork> _artworks = [];
  List<CuratedTour> _tours = [];
  List<ArtworkDoubts> _doubts = [];
  final Set<int> _updatingStatuses = {};
  bool _loading = true;
  String? _error;
  String _loadedMuseumId = 'mann';
  String _catalogQuery = '';
  String _catalogFilter = 'all'; // all | enrich | unavailable | unmapped
  final TextEditingController _catalogSearchCtrl = TextEditingController();

  @override
  void dispose() {
    _catalogSearchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      final museumId =
          context.read<CuratorAuthProvider>().museumId ??
          context.read<VisitPlanProvider>().activeMuseumId;
      _loadedMuseumId = museumId;
      final arts = await repo.getArtworks(museumId: museumId);
      final tours = await repo.getTours(museumId: museumId);
      final doubts = await repo.getCuratorDoubts();
      final artIds = arts.map((a) => a.id).toSet();
      if (!mounted) return;
      setState(() {
        _artworks = arts;
        _tours = tours;
        _doubts = doubts.where((d) => artIds.contains(d.artworkId)).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({Artwork? existing, String? initialRawNotes}) async {
    final museumId =
        context.read<CuratorAuthProvider>().museumId ??
        context.read<VisitPlanProvider>().activeMuseumId;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CuratorArtworkEditorScreen(
          museumId: museumId,
          existing: existing,
          initialRawNotes: initialRawNotes,
        ),
      ),
    );
    if (mounted && saved == true) _load();
  }

  Future<void> _openTourCreator() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CuratorTourEditorScreen(allArtworks: _artworks),
      ),
    );
    if (created == true) _load();
  }

  Future<void> _deleteTour(CuratedTour tour) async {
    try {
      await context.read<MuseumRepository>().deleteTour(tour.id);
      if (!mounted) return;
      _load();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Percorso "${tour.title}" eliminato.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore eliminazione: $e')));
    }
  }

  Future<void> _openReport() async {
    final auth = context.read<CuratorAuthProvider>();
    try {
      final report = await context.read<MuseumRepository>().getCuratorReport();
      if (!mounted) return;
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: MuseumTheme.sheetShape,
        builder: (_) => CuratorReportSheet(
          report: report,
          museumLabel: auth.museumLabel,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Errore caricamento report: $e')));
    }
  }

  Future<void> _showAiDoubtsSynthesis(ArtworkDoubts item) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Sintesi delle domande dei visitatori...')),
          ],
        ),
      ),
    );
    try {
      final text = await context.read<MuseumRepository>().synthesizeDoubts(
        item.artworkId,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      final targetArt = _artworks
          .where((a) => a.id == item.artworkId)
          .firstOrNull;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: MuseumTheme.sheetShape,
        builder: (ctx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (ctx, scrollCtrl) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MuseumTheme.sheetHandle(),
                const SizedBox(height: 14),
                Text(
                  'Sintesi domande · ${item.artworkTitle}',
                  style: MuseumTheme.serifTitle(size: 18),
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.questionsCount} domande analizzate · ${item.room.replaceAll(' (Open Data)', '')}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
                const Divider(height: 22),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scrollCtrl,
                    child: SimpleMarkdownText(
                      text,
                      style: const TextStyle(
                        fontSize: 14.2,
                        height: 1.55,
                        color: MuseumTheme.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (targetArt != null)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            final prefill = [
                              if (targetArt.description.isNotEmpty)
                                'Scheda attuale:\n${targetArt.description}',
                              'Chiarimenti emersi dalle domande dei visitatori:\n$text',
                            ].join('\n\n');
                            _openEditor(
                              existing: targetArt,
                              initialRawNotes: prefill,
                            );
                          },
                          icon: const Icon(Icons.edit_note_rounded, size: 18),
                          label: const Text('Integra nella scheda'),
                        ),
                      ),
                    if (targetArt != null) const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Chiudi'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore sintesi: $e')));
    }
  }

  Future<void> _quickChangeStatus(Artwork art, String newStatus) async {
    if (newStatus == art.status || _updatingStatuses.contains(art.id)) return;
    setState(() => _updatingStatuses.add(art.id));
    try {
      final note = switch (newStatus) {
        'on_loan' => 'Opera attualmente in prestito temporaneo.',
        'restoration' => 'In laboratorio di restauro conservativo.',
        _ => '',
      };
      final saved = await context.read<MuseumRepository>().updateArtworkStatus(
        art.id,
        status: newStatus,
        note: note,
      );
      if (!mounted) return;
      context.read<VisitPlanProvider>().applyArtworkUpdate(saved);
      setState(() {
        _artworks = [
          for (final item in _artworks) item.id == saved.id ? saved : item,
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${saved.title}: ${saved.statusLabel}.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore aggiornamento: $e')));
    } finally {
      if (mounted) setState(() => _updatingStatuses.remove(art.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<CuratorAuthProvider>();
    final plan = context.watch<VisitPlanProvider>();
    final curatorMuseumId = auth.museumId ?? plan.activeMuseumId;
    final isUffiziCurator = curatorMuseumId == 'uffizi';
    if (_loadedMuseumId != curatorMuseumId && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final exhibitedCount = _artworks.where((a) => a.isExhibited).length;
    final totalQuestions = _doubts.fold<int>(
      0,
      (sum, d) => sum + d.questionsCount,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isUffiziCurator ? 'Area Curatore · Uffizi' : 'Area Curatore · MANN',
        ),
        actions: [
          IconButton(
            tooltip: 'Report Direzione',
            icon: const Icon(Icons.assessment_outlined),
            onPressed: _openReport,
          ),
          IconButton(
            tooltip: 'Editor Mappa & Nodi',
            icon: const Icon(Icons.hub_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CuratorMapEditorScreen(museumId: curatorMuseumId),
                ),
              );
              if (mounted) _load();
            },
          ),
          IconButton(
            tooltip: 'Impostazioni sistema',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AdminSettingsScreen()),
              );
              if (mounted) _load();
            },
          ),
          IconButton(
            tooltip: 'Aggiorna dati',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
          IconButton(
            tooltip: 'Esci',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () async {
              await context.read<CuratorAuthProvider>().logout();
            },
          ),
        ],
      ),
      floatingActionButton: _tab == 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'opendata',
                  onPressed: () async {
                    final museumId =
                        context.read<CuratorAuthProvider>().museumId ??
                        context.read<VisitPlanProvider>().activeMuseumId;
                    final ok = await showCuratorOpenDataSheet(
                      context,
                      museumId: museumId,
                    );
                    if (ok && mounted) _load();
                  },
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF141414),
                  elevation: 2,
                  icon: const Icon(Icons.cloud_download_outlined, size: 19),
                  label: const Text('Open Data'),
                ),
                const SizedBox(width: 10),
                FloatingActionButton.extended(
                  heroTag: 'newart',
                  onPressed: () => _openEditor(),
                  backgroundColor: const Color(0xFF141414),
                  foregroundColor: Colors.white,
                  elevation: 2,
                  icon: const Icon(Icons.add),
                  label: const Text('Nuova opera'),
                ),
              ],
            )
          : _tab == 1
          ? FloatingActionButton.extended(
              onPressed: _openTourCreator,
              backgroundColor: const Color(0xFF8C2D19),
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add_road_rounded),
              label: const Text('Crea percorso'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Column(
                    children: [
                      if (plan.activeMuseumId != curatorMuseumId)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Text(
                            'Account attivo per ${auth.museumLabel}. Per gestire l\'altro museo effettua il logout e accedi con le relative credenziali.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF78350F),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      // KPI Strip
                      Row(
                        children: [
                          _KpiCard(
                            value: '$exhibitedCount/${_artworks.length}',
                            label: 'Esposte',
                            color: const Color(0xFF161614),
                          ),
                          const SizedBox(width: 8),
                          _KpiCard(
                            value: '${_artworks.length - exhibitedCount}',
                            label: 'Prestito / Rest.',
                            color: const Color(0xFF161614),
                          ),
                          const SizedBox(width: 8),
                          _KpiCard(
                            value: '$totalQuestions',
                            label: 'Domande',
                            color: const Color(0xFF161614),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: [
                            const ButtonSegment(
                              value: 0,
                              label: Text(
                                'Opere',
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                            ButtonSegment(
                              value: 1,
                              label: Text(
                                'Percorsi (${_tours.length})',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            const ButtonSegment(
                              value: 2,
                              label: Text(
                                'Dubbi',
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ],
                          selected: {_tab},
                          onSelectionChanged: (s) =>
                              setState(() => _tab = s.first),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: switch (_tab) {
                    0 => _buildCatalogTab(),
                    1 => _buildToursTab(),
                    _ => _buildDoubtsTab(),
                  },
                ),
              ],
            ),
    );
  }

  bool _needsEnrichment(Artwork a) =>
      a.room.contains('(Open Data)') || a.description.trim().length < 140;

  Widget _buildCatalogTab() {
    final q = _catalogQuery.trim().toLowerCase();
    final enrichCount = _artworks.where(_needsEnrichment).length;
    final unavailCount = _artworks.where((a) => !a.isExhibited).length;
    final unmappedCount = _artworks.where((a) => a.needsPlacement).length;
    final filtered = _artworks.where((a) {
      if (_catalogFilter == 'enrich' && !_needsEnrichment(a)) return false;
      if (_catalogFilter == 'unavailable' && a.isExhibited) return false;
      if (_catalogFilter == 'unmapped' && !a.needsPlacement) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.room.toLowerCase().contains(q) ||
          a.code.toLowerCase().contains(q) ||
          a.artist.toLowerCase().contains(q);
    }).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                TextField(
                  controller: _catalogSearchCtrl,
                  onChanged: (v) => setState(() => _catalogQuery = v),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Cerca opera, sala o codice...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    suffixIcon: _catalogQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 17),
                            onPressed: () {
                              _catalogSearchCtrl.clear();
                              setState(() => _catalogQuery = '');
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (String key, String label) in [
                        ('all', 'Tutte (${_artworks.length})'),
                        ('enrich', 'Da arricchire ($enrichCount)'),
                        ('unavailable', 'Non in sala ($unavailCount)'),
                        ('unmapped', 'Da posizionare ($unmappedCount)'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(
                            label,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _catalogFilter == key,
                          onSelected: (_) =>
                              setState(() => _catalogFilter = key),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('Nessuna opera trovata.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 96),
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final art = filtered[i];
                      final bare = _needsEnrichment(art);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => _openEditor(existing: art),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ArtworkPhoto(
                                  artwork: art,
                                  width: 56,
                                  height: 68,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        art.title,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: Color(0xFF1C1917),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        art.hasVerifiedRoom
                                            ? '${art.floorLabel} · ${art.room.replaceAll(' (Open Data)', '')}'
                                            : '${art.floorLabel} · ${art.room.isEmpty || art.room.startsWith('Da posizionare') ? 'Sala da assegnare' : 'Da verificare: ${art.room.replaceAll(' (Open Data)', '')}'}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF78716C),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          StatusBadge(
                                            artwork: art,
                                            compact: true,
                                          ),
                                          if (bare)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF3F2EE),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: MuseumTheme.border,
                                                ),
                                              ),
                                              child: const Text(
                                                'Da arricchire',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: MuseumTheme.mutedInk,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  enabled: !_updatingStatuses.contains(art.id),
                                  tooltip: 'Cambia stato rapido',
                                  icon: const Icon(Icons.more_vert_rounded),
                                  onSelected: (v) {
                                    if (v == 'edit') {
                                      _openEditor(existing: art);
                                    } else {
                                      _quickChangeStatus(art, v);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'exhibited',
                                      child: Text('Segna come Esposta'),
                                    ),
                                    PopupMenuItem(
                                      value: 'on_loan',
                                      child: Text('Segna In prestito'),
                                    ),
                                    PopupMenuItem(
                                      value: 'restoration',
                                      child: Text('Segna In restauro'),
                                    ),
                                    PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Modifica scheda'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildToursTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: _tours.isEmpty
          ? const Center(
              child: Text('Nessun percorso creato. Tocca "Crea percorso".'),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 96),
              itemCount: _tours.length,
              itemBuilder: (context, i) {
                final t = _tours[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3F2EE),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      t.category,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF52524E),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${t.artworkIds.length} opere · ~${t.estimatedMinutes} min',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF6E6E6A),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                t.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF141414),
                                ),
                              ),
                              if (t.description.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  t.description,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF6E6E6A),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Elimina percorso',
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: Color(0xFF8C8C87),
                          ),
                          onPressed: () => _deleteTour(t),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  String _doubtsMetaLine(ArtworkDoubts d) {
    final baseRoom = d.room.replaceAll(' (Open Data)', '');
    if (d.recentQuestions.isEmpty) return baseRoom;
    final langs = <String, int>{};
    var kidsCount = 0;
    for (final q in d.recentQuestions) {
      final code = q.language.toUpperCase();
      langs[code] = (langs[code] ?? 0) + 1;
      if (q.tone == 'kids') kidsCount++;
    }
    final langPart = langs.entries
        .map((e) => '${e.key} ${e.value}')
        .join(' · ');
    final kidsPart = kidsCount > 0 ? ' · Bambini $kidsCount' : '';
    return '$baseRoom\n$langPart$kidsPart';
  }

  Widget _buildDoubtsTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
        itemCount: _doubts.length,
        itemBuilder: (context, i) {
          final d = _doubts[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ExpansionTile(
              shape: const Border(),
              title: Text(
                d.artworkTitle,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                _doubtsMetaLine(d),
                style: const TextStyle(fontSize: 12, color: Color(0xFF78716C)),
              ),
              trailing: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (d.gapsCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Text(
                        '${d.gapsCount} ${d.gapsCount == 1 ? 'lacuna' : 'lacune'}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF9A3424).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${d.questionsCount} domande',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9A3424),
                      ),
                    ),
                  ),
                ],
              ),
              children: [
                if (d.recentQuestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('Nessuna domanda registrata finora.'),
                  )
                else ...[
                  for (final q in d.recentQuestions)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: const Color(0xFFF3ECE0),
                        child: Text(
                          q.language.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1C1917),
                          ),
                        ),
                      ),
                      title: Text(
                        q.question,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        q.isGap
                            ? 'Tono: ${q.tone} · Lacuna scheda (da integrare)'
                            : 'Tono: ${q.tone}',
                        style: TextStyle(
                          fontSize: 11,
                          color: q.isGap ? const Color(0xFFB45309) : null,
                          fontWeight: q.isGap ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _showAiDoubtsSynthesis(d),
                        icon: const Icon(Icons.summarize_outlined, size: 18),
                        label: const Text(
                          'Sintetizza dubbi e suggerisci aggiornamenti',
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String value;
  final String label;
  final Color color;

  const _KpiCard({
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE7DFD3)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF78716C),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


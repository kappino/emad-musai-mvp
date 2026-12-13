import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';
import '../widgets/artwork_photo.dart';
import '../widgets/simple_markdown_text.dart';
import '../widgets/status_badge.dart';
import 'admin_settings_screen.dart';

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
  String _catalogFilter = 'all'; // all | enrich | unavailable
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
      final museumId = context.read<VisitPlanProvider>().activeMuseumId;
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
    final museumId = context.read<VisitPlanProvider>().activeMuseumId;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _CuratorArtworkEditorScreen(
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
        builder: (_) => _CuratorTourEditorScreen(allArtworks: _artworks),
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
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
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
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD6D3CB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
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
        note: newStatus == art.status && art.statusNote.isNotEmpty
            ? art.statusNote
            : note,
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
    final plan = context.watch<VisitPlanProvider>();
    if (_loadedMuseumId != plan.activeMuseumId && !_loading) {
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
          plan.isUffizi ? 'Area Curatore · Uffizi' : 'Area Curatore · MANN',
        ),
        actions: [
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
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              backgroundColor: const Color(0xFF141414),
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add),
              label: const Text('Nuova opera'),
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
    final filtered = _artworks.where((a) {
      if (_catalogFilter == 'enrich' && !_needsEnrichment(a)) return false;
      if (_catalogFilter == 'unavailable' && a.isExhibited) return false;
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
                                        '${art.floorLabel} · ${art.room.replaceAll(' (Open Data)', '')}',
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
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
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
                        'Tono: ${q.tone}',
                        style: const TextStyle(fontSize: 11),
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

class _CuratorTourEditorScreen extends StatefulWidget {
  final List<Artwork> allArtworks;

  const _CuratorTourEditorScreen({required this.allArtworks});

  @override
  State<_CuratorTourEditorScreen> createState() =>
      _CuratorTourEditorScreenState();
}

class _CuratorTourEditorScreenState extends State<_CuratorTourEditorScreen> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  String _category = 'Collezione';
  int _minutes = 30;
  int? _floorFilter;
  String _query = '';
  final Set<int> _selectedIds = <int>{};
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_titleCtrl.text.trim().length < 2 || _selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci un titolo e seleziona almeno 1 opera.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final museumId = context.read<VisitPlanProvider>().activeMuseumId;
      await context.read<MuseumRepository>().createTour(
        museumId: museumId,
        title: _titleCtrl.text.trim(),
        category: _category,
        description: _descCtrl.text.trim(),
        estimatedMinutes: _minutes,
        artworkIds: _selectedIds.toList(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Errore salvataggio: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.allArtworks.where((a) {
      if (_floorFilter != null && a.floor != _floorFilter) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.room.toLowerCase().contains(q) ||
          a.artist.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crea percorso tematico'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(
              _saving ? 'Salvo...' : 'Salva (${_selectedIds.length})',
              style: const TextStyle(
                color: Color(0xFF8C2D19),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText:
                        'Nome percorso (es. Antico Egitto, Opere Romane)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descrizione breve (opzionale)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: 'Collezione',
                            label: Text(
                              'Collezione',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          ButtonSegment(
                            value: 'Piano',
                            label: Text(
                              'Piano',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          ButtonSegment(
                            value: 'Tema',
                            label: Text(
                              'Tema',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                        selected: {_category},
                        onSelectionChanged: (s) =>
                            setState(() => _category = s.first),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      value: _minutes,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 15, child: Text('15 min')),
                        DropdownMenuItem(value: 25, child: Text('25 min')),
                        DropdownMenuItem(value: 30, child: Text('30 min')),
                        DropdownMenuItem(value: 45, child: Text('45 min')),
                        DropdownMenuItem(value: 60, child: Text('60 min')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _minutes = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText: 'Filtra opere da includere (es. Pompei, Bronzo, Sala 11)...',
                    prefixIcon: Icon(Icons.search, size: 19),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (int? f, String lbl) in [
                        (null, 'Tutti'),
                        (0, 'Livello 0'),
                        (1, 'Livello 1'),
                        (2, 'Livello 2'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(lbl),
                            selected: _floorFilter == f,
                            onSelected: (_) => setState(() => _floorFilter = f),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, i) {
                final art = filtered[i];
                final checked = _selectedIds.contains(art.id);
                return CheckboxListTile(
                  value: checked,
                  dense: true,
                  secondary: ArtworkPhoto(
                    artwork: art,
                    width: 38,
                    height: 38,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  title: Text(
                    art.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${art.floorLabel} · ${art.room}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (_) => setState(() {
                    if (!_selectedIds.remove(art.id)) {
                      _selectedIds.add(art.id);
                    }
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CuratorArtworkEditorScreen extends StatefulWidget {
  final Artwork? existing;
  final String museumId;
  final String? initialRawNotes;

  const _CuratorArtworkEditorScreen({
    required this.museumId,
    this.existing,
    this.initialRawNotes,
  });

  @override
  State<_CuratorArtworkEditorScreen> createState() =>
      _CuratorArtworkEditorScreenState();
}

class _CuratorArtworkEditorScreenState
    extends State<_CuratorArtworkEditorScreen> {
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
        mapX: keepPosition ? e.mapX : 0.5,
        mapY: keepPosition ? e.mapY : 0.5,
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

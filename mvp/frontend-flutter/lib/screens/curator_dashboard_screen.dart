/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/curator_auth_provider.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../theme/museum_theme.dart';
import '../widgets/curator/curator_opendata_sheet.dart';
import '../widgets/curator/curator_report_sheet.dart';
import '../widgets/curator/curator_dashboard_panels.dart';
import '../widgets/curator/curator_dashboard_activity_panels.dart';
import '../widgets/curator/curator_dashboard_overview.dart';
import '../widgets/common/simple_markdown_text.dart';
import '../utils/curator_catalog.dart';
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
                CuratorDashboardOverview(
                  showMuseumMismatch: plan.activeMuseumId != curatorMuseumId,
                  museumLabel: auth.museumLabel,
                  exhibitedCount: exhibitedCount,
                  totalArtworks: _artworks.length,
                  totalQuestions: totalQuestions,
                  tourCount: _tours.length,
                  selectedTab: _tab,
                  onTabSelected: (tab) => setState(() => _tab = tab),
                ),
                Expanded(
                  child: switch (_tab) {
                    0 => _buildCatalogTab(),
                    1 => CuratorToursPanel(
                      tours: _tours,
                      onRefresh: _load,
                      onDelete: _deleteTour,
                    ),
                    _ => CuratorDoubtsPanel(
                      doubts: _doubts,
                      onRefresh: _load,
                      onSummarize: _showAiDoubtsSynthesis,
                    ),
                  },
                ),
              ],
            ),
    );
  }

  Widget _buildCatalogTab() {
    final enrichCount = CuratorCatalog.count(
      artworks: _artworks,
      filter: CuratorCatalog.enrich,
    );
    final unavailCount = CuratorCatalog.count(
      artworks: _artworks,
      filter: CuratorCatalog.unavailable,
    );
    final unmappedCount = CuratorCatalog.count(
      artworks: _artworks,
      filter: CuratorCatalog.unmapped,
    );
    final filtered = CuratorCatalog.filter(
      artworks: _artworks,
      filter: _catalogFilter,
      query: _catalogQuery,
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: Column(
        children: [
          CuratorCatalogFilters(
            searchController: _catalogSearchCtrl,
            query: _catalogQuery,
            selectedFilter: _catalogFilter,
            totalCount: _artworks.length,
            enrichmentCount: enrichCount,
            unavailableCount: unavailCount,
            unmappedCount: unmappedCount,
            onQueryChanged: (value) => setState(() => _catalogQuery = value),
            onFilterChanged: (value) =>
                setState(() => _catalogFilter = value),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('Nessuna opera trovata.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 96),
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final art = filtered[i];
                      final bare = CuratorCatalog.needsEnrichment(art);
                      return CuratorArtworkCatalogCard(
                        artwork: art,
                        needsEnrichment: bare,
                        isUpdating: _updatingStatuses.contains(art.id),
                        onTap: () => _openEditor(existing: art),
                        onStatusSelected: (value) {
                          if (value == 'edit') {
                            _openEditor(existing: art);
                          } else {
                            _quickChangeStatus(art, value);
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }


}

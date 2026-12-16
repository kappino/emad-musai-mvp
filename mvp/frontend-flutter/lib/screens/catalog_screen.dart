/// Modulo: undefined
///
/// La schermata coordina stato applicativo, caricamento e navigazione; i componenti figli
/// ricevono dati già preparati e comunicano gli eventi tramite callback.


import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/tour_planner.dart';
import '../theme/museum_theme.dart';
import '../utils/catalog_filter.dart';
import '../widgets/catalog/catalog_cards.dart';
import '../widgets/catalog/catalog_controls.dart';
import '../widgets/catalog/catalog_home_sections.dart';
import '../widgets/catalog/catalog_sheets.dart';
import '../widgets/catalog/custom_voice_tour_sheet.dart';
import '../widgets/tour_player/tour_summary_sheet.dart';
import 'artwork_detail_screen.dart';
import 'tour_player_screen.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  List<Artwork> get _allArtworks =>
      context.read<VisitPlanProvider>().allArtworks;
  List<CuratedTour> _tours = [];
  final Set<int> _stackedTourIds = <int>{};
  bool _loading = true;
  String? _error;
  int? _floorFilter;
  bool _browsingCollection = false;
  String _query = '';
  String _loadedMuseumId = 'mann';
  int _loadRevision = 0;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final plan = context.read<VisitPlanProvider>();
    final museumId = plan.activeMuseumId;
    final revision = ++_loadRevision;
    _loadedMuseumId = museumId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<MuseumRepository>();
      await plan.refreshCatalog(repo);
      final tours = await repo.getTours(museumId: museumId);
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _tours = tours;
        _stackedTourIds.clear();
        _floorFilter = null;
        _browsingCollection = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  bool get _isDashboardHome =>
      _query.trim().isEmpty && _floorFilter == null && !_browsingCollection;

  List<Artwork> get _highlights =>
      _allArtworks.where((a) => !a.room.contains('(Open Data)')).toList();

  List<Artwork> get _filtered => CatalogFilter.apply(
    artworks: _allArtworks,
    museumId: _loadedMuseumId,
    floor: _floorFilter,
    query: _query,
  );

  Future<void> _openDetail(Artwork art) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ArtworkDetailScreen(artwork: art)),
    );
    if (mounted) _load();
  }

  void _launchTourPlayer({
    required String title,
    required List<Artwork> stops,
    String initialTone = 'standard',
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TourPlayerScreen(
          tourTitle: title,
          stops: stops,
          initialTone: initialTone,
        ),
      ),
    );
  }

  Future<void> _startCircularTour(int? minutesBudget) async {
    final plan = context.read<VisitPlanProvider>();
    final result = TourPlanner.buildCircularTour(
      allArtworks: _allArtworks,
      minutesBudget: minutesBudget,
      mustIncludeIds: plan.focusIds,
    );
    if (result.stops.isEmpty) return;
    if (result.unavailableWarnings.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.unavailableWarnings.length} opera/e in prestito o restauro escluse dal giro.',
          ),
        ),
      );
    }
    final accent =
        plan.isUffizi ? MuseumTheme.uffiziAccent : MuseumTheme.mannAccent;
    final config = await showTourSummarySheet(
      context,
      title: result.title,
      stops: result.stops,
      accent: accent,
    );
    if (config == null || !mounted) return;

    plan.setFocusIds(
      config.stops.map((a) => a.id),
      preserveSourceOrder: true,
    );
    _launchTourPlayer(
      title: result.title,
      stops: config.stops,
      initialTone: config.tone,
    );
  }

  Future<void> _startStackedTours(Set<int> ids) async {
    final selectedTours = _tours.where((t) => ids.contains(t.id)).toList();
    if (selectedTours.isEmpty) return;

    // La sequenza dei percorsi curati è editoriale: non va convertita in Set
    // né riordinata per ID/coordinata. La deduplica conserva il primo incontro.
    final selectedIds = <int>{
      for (final tour in selectedTours) ...tour.artworkIds,
    };
    var orderedIds = <int>[];
    if (_loadedMuseumId == 'mann') {
      final officialTour = _tours.where(
        (tour) => tour.title == 'Benvenuto al MANN · Giro Completo',
      ).firstOrNull;
      if (officialTour == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sequenza ufficiale MANN non disponibile: impossibile avviare il percorso.'),
          ),
        );
        return;
      }
      orderedIds = officialTour.artworkIds
          .where(selectedIds.contains)
          .toList(growable: false);
    } else {
      final seenIds = <int>{};
      for (final tour in selectedTours) {
        for (final artworkId in tour.artworkIds) {
          if (seenIds.add(artworkId)) orderedIds.add(artworkId);
        }
      }
    }
    if (orderedIds.isEmpty) return;

    final result = TourPlanner.buildOrderedTour(
      allArtworks: _allArtworks,
      orderedArtworkIds: orderedIds,
      minutesBudget: null,
    );
    if (result.stops.isEmpty) return;
    final title = selectedTours.length == 1
        ? selectedTours.first.title
        : selectedTours.map((t) => t.title.split('·').first.trim()).join(' + ');
    final isUffizi = _loadedMuseumId == 'uffizi';
    final isOfficialMaster = !isUffizi &&
        selectedTours.any(
          (tour) => tour.title == 'Benvenuto al MANN · Giro Completo',
        );
    if (result.unavailableWarnings.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.unavailableWarnings.length} tappe ufficiali non sono visitabili o non hanno una posizione verificata; non sono state sostituite.',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    }
    final hasCompleteGuideDuration = isOfficialMaster &&
        orderedIds.length == 43 &&
        result.stops.length == 43;
    final accent = isUffizi ? MuseumTheme.uffiziAccent : MuseumTheme.mannAccent;
    final config = await showTourSummarySheet(
      context,
      title: title,
      stops: result.stops,
      accent: accent,
      durationNote: hasCompleteGuideDuration ? '≥126:28 di video' : null,
      durationDetail: hasCompleteGuideDuration
          ? '42 durate note; la durata del video 42 non è indicata. È solo tempo di riproduzione, senza soste e spostamenti.'
          : null,
    );
    if (config == null || !mounted) return;

    final isCompleteOfficialGuide =
        hasCompleteGuideDuration && config.stops.length == 43;
    context.read<VisitPlanProvider>().setFocusIds(
      config.stops.map((a) => a.id),
      officialGuide: isCompleteOfficialGuide,
      preserveSourceOrder: true,
    );
    _launchTourPlayer(
      title: title,
      stops: config.stops,
      initialTone: config.tone,
    );
  }

  void _openToursSheet() {
    showToursSelectionSheet(
      context: context,
      tours: _tours,
      selectedIds: _stackedTourIds,
      onToggle: (tourId) {
        setState(() {
          if (!_stackedTourIds.remove(tourId)) {
            _stackedTourIds.add(tourId);
          }
        });
      },
      onStartSelected: () => _startStackedTours(_stackedTourIds),
    );
  }

  Future<void> _openCustomVoiceTour() async {
    final plan = context.read<VisitPlanProvider>();
    final result = await showModalBottomSheet<CustomTourPlan>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: MuseumTheme.sheetShape,
      builder: (_) => CustomVoiceTourSheet(
        museumId: plan.activeMuseumId,
        isUffizi: plan.isUffizi,
      ),
    );
    if (!mounted || result == null || result.artworkIds.isEmpty) return;
    final byId = {for (final a in _allArtworks) a.id: a};
    final stops = [
      for (final id in result.artworkIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
    if (stops.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${result.title} · ${stops.length} tappe (~${result.estimatedMinutes} min)',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
    _launchTourPlayer(title: result.title, stops: stops);
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    if (_loadedMuseumId != plan.activeMuseumId && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final isUffizi = plan.isUffizi;
    final accent = MuseumTheme.accentFor(isUffizi);
    final visible = _filtered;
    final highlights = _highlights;
    final exhibitedCount = _allArtworks.where((a) => a.isExhibited).length;
    final unavailableCount = _allArtworks.length - exhibitedCount;
    final lvl0Count = _allArtworks.where((a) => a.floor == 0).length;
    final lvl1Count = _allArtworks.where((a) => a.floor == 1).length;
    final lvl2Count = _allArtworks.where((a) => a.floor == 2).length;
    final screenW = MediaQuery.sizeOf(context).width;
    final hPad = screenW > 1120 ? (screenW - 1080) / 2 : 16.0;
    final dashCols = screenW >= 820 ? 4 : 2;
    final gridCols = screenW >= 1000 ? 4 : (screenW >= 640 ? 3 : 2);

    return Scaffold(
      appBar: AppBar(
        leading: _browsingCollection || _floorFilter != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() {
                  _browsingCollection = false;
                  _floorFilter = null;
                }),
              )
            : null,
        title: PopupMenuButton<String>(
          initialValue: plan.activeMuseumId,
          onSelected: (id) {
            plan.setMuseum(id);
            _load();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'mann',
              child: Text('MANN · Museo Archeologico (Napoli)'),
            ),
            PopupMenuItem(
              value: 'uffizi',
              child: Text('Galleria degli Uffizi (Firenze)'),
            ),
          ],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(plan.activeMuseumLabel),
              const SizedBox(width: 4),
              const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
            ],
          ),
        ),
        actions: [
          if (plan.focusIds.isNotEmpty)
            TextButton(
              onPressed: () => plan.setTab(1),
              child: Text(
                'Percorso (${plan.focusIds.length})',
                style: TextStyle(color: accent, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            // Barra di ricerca: resta sempre accessibile per trovare rapidamente qualsiasi opera.
            SliverToBoxAdapter(
              child: CatalogSearchField(
                controller: _searchCtrl,
                query: _query,
                hintText:
                    'Cerca tra ${_allArtworks.length} opere, sale o artisti',
                horizontalPadding: hPad,
                onChanged: (value) => setState(() => _query = value),
              ),
            ),

            if (_loading)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Riprova'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            // --- Home museale editoriale: mette in evidenza i contenuti, senza un elenco interminabile. ---
            else if (_isDashboardHome) ...[
              // 1. Scelta del percorso: carosello fotografico a tutta larghezza in stile editoriale.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Scegli un percorso',
                            style: MuseumTheme.serifTitle(size: 21),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isUffizi
                                ? 'Audioguida e mappa · Galleria degli Uffizi'
                                : 'Audioguida e mappa · MANN Napoli',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: MuseumTheme.mutedInk,
                            ),
                          ),
                        ],
                      ),
                      if (unavailableCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '$unavailableCount non in sala',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: TourPostersCarousel(
                  isUffizi: _loadedMuseumId == 'uffizi',
                  tours: _tours,
                  allArtworks: _allArtworks,
                  highlights: highlights,
                  exhibitedCount: exhibitedCount,
                  horizontalPadding: hPad,
                  onStartCircular: _startCircularTour,
                  onStartTour: (id) => _startStackedTours({id}),
                ),
              ),

              // 1b. Percorso su misura a voce (Groq Whisper + AI Planner)
              SliverToBoxAdapter(
                child: VoiceTourBanner(
                  accent: accent,
                  horizontalPadding: hPad,
                  onTap: _openCustomVoiceTour,
                ),
              ),

              // 2. Accessi rapidi: percorsi, planimetria, collezione e storia.
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 20),
                sliver: SliverGrid.count(
                  crossAxisCount: dashCols,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: dashCols == 4 ? 1.65 : 1.48,
                  children: [
                    DashboardTile(
                      icon: Icons.alt_route_rounded,
                      accent: accent,
                      title: 'Percorsi',
                      subtitle: '${_tours.length} itinerari combinabili',
                      onTap: _openToursSheet,
                    ),
                    DashboardTile(
                      icon: Icons.map_outlined,
                      accent: accent,
                      title: 'Planimetria',
                      subtitle: isUffizi
                          ? 'Mappe 2° e 1° Piano'
                          : 'Mappe Livelli 0, 1, 2',
                      onTap: () => plan.setTab(1),
                    ),
                    DashboardTile(
                      icon: Icons.collections_outlined,
                      accent: accent,
                      title: 'Opere',
                      subtitle: '${_allArtworks.length} in collezione',
                      onTap: () => setState(() => _browsingCollection = true),
                    ),
                    DashboardTile(
                      icon: Icons.account_balance_outlined,
                      accent: accent,
                      title: 'Storia museo',
                      subtitle: isUffizi
                          ? 'Palazzo Vasariano'
                          : 'Palazzo degli Studi',
                      onTap: () => showMuseumHistorySheet(
                        context: context,
                        isUffizi: isUffizi,
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Capolavori in sala, presentati in un carosello orizzontale.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isUffizi
                            ? 'Capolavori degli Uffizi'
                            : 'Capolavori del MANN',
                        style: MuseumTheme.serifTitle(size: 17),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _browsingCollection = true),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Vedi tutte (${_allArtworks.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 84),
                  child: SizedBox(
                    height: 238,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      itemCount: highlights.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final art = highlights[index];
                        return SizedBox(
                          width: 168,
                          child: ArtworkCard(
                            artwork: art,
                            accent: accent,
                            selected: plan.isInFocus(art.id),
                            onToggleFocus: () => plan.toggleFocus(art.id),
                            onOpen: () => _openDetail(art),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ]
            // --- VISTA COLLEZIONE / RICERCA (solo quando richiesta) ---
            else ...[
              SliverToBoxAdapter(
                child: CatalogFloorFilterStrip(
                  horizontalPadding: hPad,
                  selectedFloor: _floorFilter,
                  options: [
                    (floor: null, label: 'Tutte (${_allArtworks.length})'),
                    if (!isUffizi)
                      (
                        floor: -1,
                        label:
                            'Livello -1 (${_allArtworks.where((a) => a.floor == -1).length})',
                      ),
                    if (!isUffizi)
                      (floor: 0, label: 'Livello 0 ($lvl0Count)'),
                    (
                      floor: isUffizi ? 2 : 1,
                      label: isUffizi
                          ? '2° Piano ($lvl2Count)'
                          : 'Livello 1 ($lvl1Count)',
                    ),
                    (
                      floor: isUffizi ? 1 : 2,
                      label: isUffizi
                          ? '1° Piano ($lvl1Count)'
                          : 'Livello 2 ($lvl2Count)',
                    ),
                  ],
                  onSelected: (floor) =>
                      setState(() => _floorFilter = floor),
                ),
              ),
              if (visible.isEmpty)
                const SliverFillRemaining(
                  child: Center(child: Text('Nessuna opera trovata.')),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 88),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: gridCols,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.74,
                    ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final art = visible[index];
                      return ArtworkCard(
                        artwork: art,
                        accent: accent,
                        selected: plan.isInFocus(art.id),
                        onToggleFocus: () => plan.toggleFocus(art.id),
                        onOpen: () => _openDetail(art),
                      );
                    }, childCount: visible.length),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}


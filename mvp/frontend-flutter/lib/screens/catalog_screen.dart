import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/tour_planner.dart';
import '../services/voice_input_service.dart';
import '../theme/museum_theme.dart';
import '../widgets/catalog_cards.dart';
import '../widgets/custom_voice_tour_sheet.dart';
import '../widgets/tour_summary_sheet.dart';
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

  List<Artwork> get _filtered {
    final q = _query.trim().toLowerCase();
    return _allArtworks.where((a) {
      if (_floorFilter != null && a.floor != _floorFilter) return false;
      if (q.isEmpty) return true;
      return a.title.toLowerCase().contains(q) ||
          a.artist.toLowerCase().contains(q) ||
          a.room.toLowerCase().contains(q) ||
          a.code.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openDetail(Artwork art) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ArtworkDetailScreen(artwork: art)),
    );
    if (mounted) _load();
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
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TourPlayerScreen(
          tourTitle: result.title,
          stops: config.stops,
          initialTone: config.tone,
        ),
      ),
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
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TourPlayerScreen(
          tourTitle: title,
          stops: config.stops,
          initialTone: config.tone,
        ),
      ),
    );
  }

  void _openToursSheet(bool isUffizi) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: MuseumTheme.sheetShape,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MuseumTheme.sheetHandle(),
              const SizedBox(height: 14),
              Text(
                'Percorsi tematici (combinabili)',
                style: MuseumTheme.serifTitle(size: 18),
              ),
              const SizedBox(height: 4),
              const Text(
                'Seleziona uno o più percorsi: li uniremo automaticamente in un unico giro ordinato.',
                style: TextStyle(fontSize: 12.5, color: MuseumTheme.mutedInk),
              ),
              const SizedBox(height: 14),
              for (final tour in _tours)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: CheckboxListTile(
                    value: _stackedTourIds.contains(tour.id),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: MuseumTheme.border),
                    ),
                    title: Text(
                      tour.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      tour.title == 'Benvenuto al MANN · Giro Completo'
                          ? '${tour.category} · ${tour.artworkIds.length} tappe · ≥126 min di video (spostamenti esclusi)'
                          : '${tour.category} · ${tour.artworkIds.length} opere · ~${tour.estimatedMinutes} min',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onChanged: (_) {
                      setState(() {
                        if (!_stackedTourIds.remove(tour.id)) {
                          _stackedTourIds.add(tour.id);
                        }
                      });
                      setModal(() {});
                    },
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _stackedTourIds.isEmpty
                      ? null
                      : () {
                          Navigator.pop(ctx);
                          _startStackedTours(_stackedTourIds);
                        },
                  child: Text(
                    _stackedTourIds.isEmpty
                        ? 'Seleziona almeno un percorso'
                        : _stackedTourIds.length == 1
                        ? 'Avvia percorso selezionato'
                        : 'Unisci e avvia ${_stackedTourIds.length} percorsi',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TourPlayerScreen(tourTitle: result.title, stops: stops),
      ),
    );
  }

  void _openHistorySheet(bool isUffizi) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: MuseumTheme.sheetShape,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MuseumTheme.sheetHandle(),
            const SizedBox(height: 16),
            Text(
              isUffizi
                  ? 'Galleria degli Uffizi · Storia'
                  : 'MANN Napoli · Storia del Palazzo',
              style: MuseumTheme.serifTitle(size: 19),
            ),
            const SizedBox(height: 10),
            Text(
              isUffizi
                  ? 'Progettata da Giorgio Vasari nel 1560 per volere di Cosimo I de\' Medici come sede degli uffici amministrativi ("Uffizi") del Granducato di Toscana, la Galleria si sviluppa sul celebre impianto a "U" affacciato sull\'Arno.\n\nNel 1581 Francesco I destinò il secondo piano alle collezioni medicee e fece realizzare da Bernardo Buontalenti la Tribuna. Oggi custodisce la più importante raccolta al mondo di pittura rinascimentale italiana: da Giotto e Botticelli a Leonardo, Michelangelo, Raffaello, Tiziano e Caravaggio.'
                  : 'Ospitato nello storico Palazzo degli Studi di Piazza Museo 19 (edificato a fine Cinquecento come caserma di cavalleria e poi sede dell\'Università di Napoli), il MANN nacque nel 1777 per volontà di Ferdinando IV di Borbone.\n\nRiunisce due nuclei irripetibili: la monumentale Collezione Farnese proveniente da Roma (Ercole, Toro e Atlante Farnese) e i tesori rinvenuti negli scavi vesuviani di Pompei, Ercolano e Stabia, oltre alla storica Collezione Egizia e al Salone della Meridiana.',
              style: const TextStyle(
                fontSize: 14,
                height: 1.55,
                color: Color(0xFF292524),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: MuseumTheme.canvasFor(isUffizi),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: MuseumTheme.border),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    size: 18,
                    color: MuseumTheme.accentFor(isUffizi),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isUffizi
                          ? 'Piazzale degli Uffizi 6, Firenze · 2° e 1° Piano'
                          : 'Piazza Museo 19, Napoli · Livelli 0, 1 e 2',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
            // Search Bar (sempre accessibile per trovare subito qualsiasi opera)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 12),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    hintText:
                        'Cerca tra ${_allArtworks.length} opere, sale o artisti',
                    hintStyle: const TextStyle(color: Color(0xFF8C8C87)),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 20,
                      color: Color(0xFF6E6E6A),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                  ),
                ),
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
            // --- MUSA-INSPIRED EDITORIAL MUSEUM HOME (ZERO LISTONE!) ---
            else if (_isDashboardHome) ...[
              // 1. Scegli un percorso (poster deck fotografico full-bleed stile musa.guide)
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
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: SizedBox(
                    height: 300,
                    child: Builder(
                      builder: (context) {
                        final posters = <TourPosterData>[];
                        final isUffizi = _loadedMuseumId == 'uffizi';
                        if (isUffizi && highlights.isNotEmpty) {
                          posters.add(
                            TourPosterData(
                              title: 'Percorso 1 ora',
                              meta: '10 tappe · Giro circolare consigliato',
                              badge: 'CONSIGLIATO',
                              cover: highlights.first,
                              onTap: () => _startCircularTour(60),
                            ),
                          );
                        }
                        for (int i = 0; i < _tours.length; i++) {
                          final t = _tours[i];
                          final cover = _allArtworks.firstWhere(
                            (a) => t.artworkIds.contains(a.id),
                            orElse: () => highlights.isNotEmpty
                                ? highlights[(i + 1) % highlights.length]
                                : _allArtworks.first,
                          );
                          posters.add(
                            TourPosterData(
                              title: t.title,
                              meta: t.title == 'Benvenuto al MANN · Giro Completo'
                                  ? '${t.artworkIds.length} tappe · ≥126 min di video'
                                  : '${t.artworkIds.length} tappe · ~${t.estimatedMinutes} min',
                              badge: t.category.toUpperCase(),
                              cover: cover,
                              onTap: () => _startStackedTours({t.id}),
                            ),
                          );
                        }
                        if (isUffizi && highlights.length > 1) {
                          posters.add(
                            TourPosterData(
                              title: 'Visita Completa',
                              meta:
                                  '$exhibitedCount opere in sala · Tutto il museo',
                              badge: 'FULL TOUR',
                              cover: highlights[1],
                              onTap: () => _startCircularTour(null),
                            ),
                          );
                        }
                        return ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(horizontal: hPad),
                          itemCount: posters.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, idx) =>
                              TourPosterCard(data: posters[idx]),
                        );
                      },
                    ),
                  ),
                ),
              ),

              // 1b. Percorso su misura a voce (Groq Whisper + AI Planner)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _openCustomVoiceTour,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.10),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: MicGlyphIcon(
                                listening: false,
                                size: 18,
                                color: accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Percorso su misura a voce',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: MuseumTheme.ink,
                                  ),
                                ),
                                SizedBox(height: 1),
                                Text(
                                  'Dimmi tempo, interessi o se sei con bambini',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: MuseumTheme.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // 2. Dashboard: Percorsi · Planimetria · Collezione · Storia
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
                      onTap: () => _openToursSheet(isUffizi),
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
                      onTap: () => _openHistorySheet(isUffizi),
                    ),
                  ],
                ),
              ),

              // 3. Capolavori in sala (carosello orizzontale pulito)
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
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 12),
                  child: Row(
                    children: [
                      FilterTab(
                        label: 'Tutte (${_allArtworks.length})',
                        selected: _floorFilter == null,
                        onTap: () => setState(() => _floorFilter = null),
                      ),
                      if (!isUffizi) ...[
                        const SizedBox(width: 8),
                        FilterTab(
                          label:
                              'Livello -1 (${_allArtworks.where((a) => a.floor == -1).length})',
                          selected: _floorFilter == -1,
                          onTap: () => setState(() => _floorFilter = -1),
                        ),
                        const SizedBox(width: 8),
                        FilterTab(
                          label: 'Livello 0 ($lvl0Count)',
                          selected: _floorFilter == 0,
                          onTap: () => setState(() => _floorFilter = 0),
                        ),
                      ],
                      const SizedBox(width: 8),
                      FilterTab(
                        label: isUffizi
                            ? '2° Piano ($lvl2Count)'
                            : 'Livello 1 ($lvl1Count)',
                        selected: _floorFilter == (isUffizi ? 2 : 1),
                        onTap: () =>
                            setState(() => _floorFilter = isUffizi ? 2 : 1),
                      ),
                      const SizedBox(width: 8),
                      FilterTab(
                        label: isUffizi
                            ? '1° Piano ($lvl1Count)'
                            : 'Livello 2 ($lvl2Count)',
                        selected: _floorFilter == (isUffizi ? 1 : 2),
                        onTap: () =>
                            setState(() => _floorFilter = isUffizi ? 1 : 2),
                      ),
                    ],
                  ),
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


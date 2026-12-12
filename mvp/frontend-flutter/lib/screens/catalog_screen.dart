import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../providers/visit_plan_provider.dart';
import '../repositories/museum_repository.dart';
import '../services/tour_planner.dart';
import '../theme/museum_theme.dart';
import '../widgets/artwork_photo.dart';
import '../widgets/status_badge.dart';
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

  void _startCircularTour(int? minutesBudget) {
    final plan = context.read<VisitPlanProvider>();
    final result = TourPlanner.buildCircularTour(
      allArtworks: _allArtworks,
      minutesBudget: minutesBudget,
      mustIncludeIds: plan.focusIds,
    );
    if (result.stops.isEmpty) return;
    plan.setFocusIds(result.stops.take(20).map((a) => a.id));
    if (result.unavailableWarnings.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.unavailableWarnings.length} opera/e in prestito o restauro escluse dal giro.',
          ),
        ),
      );
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            TourPlayerScreen(tourTitle: result.title, stops: result.stops),
      ),
    );
  }

  void _startStackedTours(Set<int> ids) {
    final selectedTours = _tours.where((t) => ids.contains(t.id)).toList();
    if (selectedTours.isEmpty) return;

    final mergedIds = <int>{};
    for (final t in selectedTours) {
      mergedIds.addAll(t.artworkIds);
    }
    final chosen = _allArtworks.where((a) => mergedIds.contains(a.id)).toList();
    if (chosen.isEmpty) return;

    final result = TourPlanner.buildCircularTour(
      allArtworks: chosen,
      minutesBudget: null,
      mustIncludeIds: mergedIds,
    );
    final title = selectedTours.length == 1
        ? selectedTours.first.title
        : selectedTours.map((t) => t.title.split('·').first.trim()).join(' + ');

    context.read<VisitPlanProvider>().setFocusIds(
      result.stops.map((a) => a.id),
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TourPlayerScreen(tourTitle: title, stops: result.stops),
      ),
    );
  }

  void _openToursSheet(bool isUffizi) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                      '${tour.category} · ${tour.artworkIds.length} opere · ~${tour.estimatedMinutes} min',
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
                        ? 'Avvia percorso selezionato →'
                        : 'Unisci e avvia ${_stackedTourIds.length} percorsi →',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openHistorySheet(bool isUffizi) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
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
                        final posters = <_TourPosterData>[];
                        if (highlights.isNotEmpty) {
                          posters.add(
                            _TourPosterData(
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
                            _TourPosterData(
                              title: t.title,
                              meta:
                                  '${t.artworkIds.length} tappe · ~${t.estimatedMinutes} min',
                              badge: t.category.toUpperCase(),
                              cover: cover,
                              onTap: () => _startStackedTours({t.id}),
                            ),
                          );
                        }
                        if (highlights.length > 1) {
                          posters.add(
                            _TourPosterData(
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
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: posters.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, idx) =>
                              _TourPosterCard(data: posters[idx]),
                        );
                      },
                    ),
                  ),
                ),
              ),

              // 1b. Pillole rapide durata (30 min · 1 ora · 2 ore · Combina)
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Row(
                    children: [
                      _QuickDurationPill(
                        label: 'Rapido · 30 min',
                        onTap: () => _startCircularTour(30),
                      ),
                      const SizedBox(width: 8),
                      _QuickDurationPill(
                        label: 'Classico · 1 ora',
                        onTap: () => _startCircularTour(60),
                      ),
                      const SizedBox(width: 8),
                      _QuickDurationPill(
                        label: 'Approfondito · 2 ore',
                        onTap: () => _startCircularTour(120),
                      ),
                      const SizedBox(width: 8),
                      _QuickDurationPill(
                        label: 'Combina percorsi',
                        icon: Icons.layers_outlined,
                        onTap: () => _openToursSheet(isUffizi),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. Dashboard 2x2: Percorsi · Planimetria · Collezione · Storia
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                sliver: SliverGrid.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.48,
                  children: [
                    _DashboardTile(
                      icon: Icons.alt_route_rounded,
                      accent: accent,
                      title: 'Percorsi',
                      subtitle: '${_tours.length} itinerari combinabili',
                      onTap: () => _openToursSheet(isUffizi),
                    ),
                    _DashboardTile(
                      icon: Icons.map_outlined,
                      accent: accent,
                      title: 'Planimetria',
                      subtitle: isUffizi
                          ? 'Mappe 2° e 1° Piano'
                          : 'Mappe Livelli 0, 1, 2',
                      onTap: () => plan.setTab(1),
                    ),
                    _DashboardTile(
                      icon: Icons.collections_outlined,
                      accent: accent,
                      title: 'Opere',
                      subtitle: '${_allArtworks.length} in collezione',
                      onTap: () => setState(() => _browsingCollection = true),
                    ),
                    _DashboardTile(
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: highlights.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final art = highlights[index];
                        return SizedBox(
                          width: 168,
                          child: _ArtworkCard(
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      _FilterTab(
                        label: 'Tutte (${_allArtworks.length})',
                        selected: _floorFilter == null,
                        onTap: () => setState(() => _floorFilter = null),
                      ),
                      if (!isUffizi) ...[
                        const SizedBox(width: 8),
                        _FilterTab(
                          label: 'Livello 0 ($lvl0Count)',
                          selected: _floorFilter == 0,
                          onTap: () => setState(() => _floorFilter = 0),
                        ),
                      ],
                      const SizedBox(width: 8),
                      _FilterTab(
                        label: isUffizi
                            ? '2° Piano ($lvl2Count)'
                            : 'Livello 1 ($lvl1Count)',
                        selected: _floorFilter == (isUffizi ? 2 : 1),
                        onTap: () =>
                            setState(() => _floorFilter = isUffizi ? 2 : 1),
                      ),
                      const SizedBox(width: 8),
                      _FilterTab(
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.72,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final art = visible[index];
                      return _ArtworkCard(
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

class _TourPosterData {
  final String title;
  final String meta;
  final String badge;
  final Artwork cover;
  final VoidCallback onTap;

  const _TourPosterData({
    required this.title,
    required this.meta,
    required this.badge,
    required this.cover,
    required this.onTap,
  });
}

class _TourPosterCard extends StatelessWidget {
  final _TourPosterData data;

  const _TourPosterCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: data.onTap,
      child: Container(
        width: 224,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: MuseumTheme.ink,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ArtworkPhoto(artwork: data.cover),
            // Scrim scuro pulito stile musa.guide per leggibilità tipografica
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.42, 1.0],
                  colors: [
                    Colors.black.withValues(alpha: 0.22),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.86),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  data.badge,
                  style: const TextStyle(
                    fontSize: 9.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Georgia',
                      fontSize: 18.5,
                      height: 1.18,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    data.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.8,
                      color: Colors.white.withValues(alpha: 0.86),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text(
                        'Tocca per iniziare',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickDurationPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  const _QuickDurationPill({
    required this.label,
    this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: MuseumTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: MuseumTheme.ink),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.2,
                fontWeight: FontWeight.w600,
                color: MuseumTheme.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DashboardTile({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: MuseumTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, size: 22, color: accent),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: MuseumTheme.serifTitle(size: 15.5)),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? MuseumTheme.ink : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? MuseumTheme.ink : MuseumTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF3F3F3C),
          ),
        ),
      ),
    );
  }
}

class _ArtworkCard extends StatelessWidget {
  final Artwork artwork;
  final Color accent;
  final bool selected;
  final VoidCallback onToggleFocus;
  final VoidCallback onOpen;

  const _ArtworkCard({
    required this.artwork,
    required this.accent,
    required this.selected,
    required this.onToggleFocus,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : MuseumTheme.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 65,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: 'artwork_${artwork.code}',
                    child: ArtworkPhoto(artwork: artwork),
                  ),
                  if (!artwork.isExhibited)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: StatusBadge(status: artwork.status, compact: true),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Material(
                      color: selected
                          ? accent
                          : Colors.black.withValues(alpha: 0.50),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onToggleFocus,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            selected ? Icons.check : Icons.add,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 35,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      artwork.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.2,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: MuseumTheme.ink,
                      ),
                    ),
                    Text(
                      artwork.hasMappedLocation
                          ? '${artwork.floorLabel} · ${artwork.room.split('·').first.trim()}'
                          : 'Posizione da verificare',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.2,
                        color: MuseumTheme.mutedInk,
                      ),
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

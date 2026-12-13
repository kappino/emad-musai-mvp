import 'dart:async';
import 'dart:math' as math;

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

class _StartLandmark {
  final String id;
  final String label;
  final int floor;
  final double x;
  final double y;

  const _StartLandmark(this.id, this.label, this.floor, this.x, this.y);
}

const List<_StartLandmark> _mannLandmarks = [
  _StartLandmark('entrance', 'Ingresso (Livello 0)', 0, 0.145, 0.91),
  _StartLandmark('atrio', 'Atrio Centrale (Livello 0)', 0, 0.495, 0.64),
  _StartLandmark('stairs_1', 'Scalone (Livello 1 · Mosaici)', 1, 0.48, 0.62),
  _StartLandmark(
    'meridiana',
    'Salone della Meridiana (Livello 2)',
    2,
    0.50,
    0.50,
  ),
];

const List<_StartLandmark> _uffiziLandmarks = [
  _StartLandmark(
    'uff_start',
    'Scalone Granducale · Inizio (2° Piano)',
    2,
    0.272,
    0.140,
  ),
  _StartLandmark(
    'uff_arno',
    'Corridoio di Mezzogiorno (2° Piano)',
    2,
    0.940,
    0.440,
  ),
  _StartLandmark(
    'uff_buon',
    'Scalone Buontalenti · Arrivo (1° Piano)',
    1,
    0.605,
    0.790,
  ),
  _StartLandmark('uff_lanzi', 'Scalone dei Lanzi (1° Piano)', 1, 0.138, 0.790),
];

/// Planimetria ufficiale del MANN (estratta dal PDF ufficiale del museo:
/// Livello 0, Livello 1 Mosaici, Livello 2 Meridiana/Affreschi/Papiri).
class RouteMapScreen extends StatefulWidget {
  final bool isActive;

  const RouteMapScreen({super.key, this.isActive = true});

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen>
    with WidgetsBindingObserver {
  int _activeFloor = 0;
  String _startId = 'entrance';
  int? _selectedArtworkId;
  bool _showAllPins = true;
  bool _fullscreenMap = false;
  double _mapViewportW = 0;
  double _mapViewportH = 0;
  double _mapContentW = 0;
  double _mapContentH = 0;
  double _mapOffsetX = 0;
  double _mapOffsetY = 0;
  Artwork? _pendingFocusArtwork;
  String _findQuery = '';
  final TextEditingController _findCtrl = TextEditingController();
  final TransformationController _zoomCtrl = TransformationController();
  Timer? _refreshTimer;
  bool _refreshing = false;
  bool _refreshFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleRefresh();
  }

  @override
  void didUpdateWidget(covariant RouteMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) _scheduleRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _scheduleRefresh();

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!widget.isActive ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) unawaited(_refreshAvailability());
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(_refreshAvailability());
    });
  }

  Future<void> _refreshAvailability() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    var failed = false;
    try {
      await context.read<VisitPlanProvider>().refreshCatalog(
        context.read<MuseumRepository>(),
      );
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _refreshFailed = failed;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _findCtrl.dispose();
    _zoomCtrl.dispose();
    super.dispose();
  }

  List<_StartLandmark> _landmarksFor(bool isUffizi) =>
      isUffizi ? _uffiziLandmarks : _mannLandmarks;

  _StartLandmark _currentStartFor(bool isUffizi) {
    final list = _landmarksFor(isUffizi);
    return list.firstWhere((l) => l.id == _startId, orElse: () => list.first);
  }

  String _floorAssetFor(bool isUffizi) {
    if (isUffizi) {
      return _activeFloor == 1
          ? 'assets/images/maps/uffizi_level_1.png'
          : 'assets/images/maps/uffizi_level_2.png';
    }
    return switch (_activeFloor) {
      1 => 'assets/images/maps/mann_level_1.png',
      2 => 'assets/images/maps/mann_level_2.png',
      _ => 'assets/images/maps/mann_level_0.png',
    };
  }

  double _floorAspectRatioFor(bool isUffizi) {
    if (isUffizi) {
      return 1713 / 1132; // Planimetria ufficiale Uffizi Ottobre 2026
    }
    return switch (_activeFloor) {
      1 => 964 / 244, // Livello 1 Mosaici (strip)
      2 => 1219 / 656, // Livello 2
      _ => 1219 / 978, // Livello 0
    };
  }

  void _zoomBy(double factor) {
    final current = _zoomCtrl.value.getMaxScaleOnAxis();
    final target = (current * factor).clamp(1.0, 6.0);
    if (target <= 1.02) {
      _zoomCtrl.value = Matrix4.identity();
      return;
    }
    if (_mapViewportW > 0 && _mapViewportH > 0) {
      // Zoom centrato sul centro corrente della vista (non sull'angolo in alto a sinistra)
      final currentTx = _zoomCtrl.value.storage[12];
      final currentTy = _zoomCtrl.value.storage[13];
      final focalX = (_mapViewportW / 2 - currentTx) / current;
      final focalY = (_mapViewportH / 2 - currentTy) / current;
      final newTx = _mapViewportW / 2 - focalX * target;
      final newTy = _mapViewportH / 2 - focalY * target;
      _zoomCtrl.value = Matrix4.identity()
        ..translateByDouble(newTx, newTy, 0.0, 1.0)
        ..scaleByDouble(target, target, 1.0, 1.0);
    } else {
      _zoomCtrl.value = Matrix4.diagonal3Values(target, target, 1.0);
    }
  }

  void _centerOnArtwork(Artwork art, {double scale = 2.6}) {
    if (_mapViewportW <= 0 ||
        _mapViewportH <= 0 ||
        _mapContentW <= 0 ||
        _mapContentH <= 0) {
      _pendingFocusArtwork = art;
      return;
    }
    _pendingFocusArtwork = null;
    final targetX = _mapOffsetX + art.mapX * _mapContentW;
    final targetY = _mapOffsetY + art.mapY * _mapContentH;
    final tx = (_mapViewportW / 2) - (targetX * scale);
    final ty = (_mapViewportH / 2) - (targetY * scale);
    _zoomCtrl.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  void _openClusterSheet(
    List<Artwork> items,
    VisitPlanProvider plan,
    Map<int, RouteStop> stopByArtId,
  ) {
    if (items.length == 1) {
      _openArtworkSheet(
        items.first,
        plan,
        step: stopByArtId[items.first.id]?.step,
      );
      return;
    }
    setState(() => _selectedArtworkId = items.first.id);
    final roomTitle = items.first.room.replaceAll(' (Open Data)', '');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.52,
        maxChildSize: 0.85,
        minChildSize: 0.35,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD6D6D2),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          roomTitle,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF141414),
                          ),
                        ),
                        Text(
                          '${items.first.floorLabel} · ${items.length} opere in questa sala',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6E6E6A),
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
              child: ListView.separated(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(14),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final art = items[i];
                  final inFocus = plan.isInFocus(art.id);
                  return Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7F5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE4E4E0)),
                    ),
                    child: Row(
                      children: [
                        ArtworkPhoto(
                          artwork: art,
                          width: 52,
                          height: 62,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ArtworkDetailScreen(artwork: art),
                                ),
                              );
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  art.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${art.artist} · ${art.period}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF6E6E6A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: inFocus
                              ? 'Rimuovi dal percorso'
                              : 'Aggiungi al percorso',
                          icon: Icon(
                            inFocus
                                ? Icons.check_circle
                                : Icons.add_circle_outline,
                            color: inFocus
                                ? const Color(0xFF8C2D19)
                                : const Color(0xFF52524E),
                          ),
                          onPressed: () {
                            plan.toggleFocus(art.id);
                            Navigator.pop(ctx);
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<List<Artwork>> _clusterArtworks(List<Artwork> items) {
    final clusters = <List<Artwork>>[];
    for (final art in items) {
      List<Artwork>? target;
      for (final c in clusters) {
        final dx = c.first.mapX - art.mapX;
        final dy = c.first.mapY - art.mapY;
        if (dx * dx + dy * dy < 0.0012) {
          target = c;
          break;
        }
      }
      if (target != null) {
        target.add(art);
      } else {
        clusters.add([art]);
      }
    }
    return clusters;
  }

  void _openArtworkSheet(Artwork art, VisitPlanProvider plan, {int? step}) {
    setState(() => _selectedArtworkId = art.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final inFocus = plan.isInFocus(art.id);
        final visited = plan.isVisited(art.id);
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD6D6D2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArtworkPhoto(
                    artwork: art,
                    width: 76,
                    height: 92,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (step != null && step > 0)
                              Container(
                                margin: const EdgeInsets.only(right: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF8C2D19),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'Tappa $step',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            StatusBadge(status: art.status, compact: true),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          art.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF141414),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${art.floorLabel} · ${art.room}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6E6E6A),
                          ),
                        ),
                        if (!art.isExhibited && art.statusNote.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            art.statusNote,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        plan.toggleFocus(art.id);
                        Navigator.pop(ctx);
                      },
                      child: Text(inFocus ? 'Rimuovi' : '+ Percorso'),
                    ),
                  ),
                  if (art.isExhibited) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          plan.toggleVisited(art.id);
                          Navigator.pop(ctx);
                        },
                        child: Text(visited ? 'Vista ✓' : 'Segna vista'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ArtworkDetailScreen(artwork: art),
                      ),
                    );
                  },
                  child: const Text('Apri scheda opera'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = context.watch<VisitPlanProvider>();
    final isUffizi = plan.isUffizi;
    final all = plan.allArtworks;
    final syncedAt = plan.catalogSyncedAt;
    final lastSync = syncedAt == null
        ? null
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(syncedAt),
            alwaysUse24HourFormat: true,
          );
    final availabilityLabel = _refreshFailed
        ? lastSync == null
              ? 'Disponibilità non verificata'
              : 'Aggiornamento non riuscito · dati delle $lastSync'
        : lastSync == null
        ? 'Verifica disponibilità'
        : 'Disponibilità verificata alle $lastSync';
    final landmarks = _landmarksFor(isUffizi);
    final currentStart = _currentStartFor(isUffizi);

    // Assicura un piano valido quando si cambia tra MANN (0/1/2) e Uffizi (2/1)
    if (isUffizi && _activeFloor == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _activeFloor = 2;
            _startId = _uffiziLandmarks.first.id;
          });
        }
      });
    } else if (!isUffizi && _startId.startsWith('uff_')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _activeFloor = 0;
            _startId = _mannLandmarks.first.id;
          });
        }
      });
    }

    if (plan.highlightedArtworkId != null) {
      final target = all
          .where((a) => a.id == plan.highlightedArtworkId)
          .firstOrNull;
      if (target != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _activeFloor = target.floor;
            _selectedArtworkId = target.id;
            _showAllPins = true;
          });
          plan.clearHighlight();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _centerOnArtwork(target);
          });
        });
      }
    }

    final focusArtworks =
        all.where((a) => plan.focusIds.contains(a.id)).toList()..sort((a, b) {
          final f = isUffizi
              ? b.floor.compareTo(a.floor)
              : a.floor.compareTo(b.floor);
          return f != 0 ? f : a.roomOrder.compareTo(b.roomOrder);
        });

    final stops = <RouteStop>[];
    var step = 0;
    for (final art in focusArtworks) {
      final canVisit = art.isExhibited && art.hasMappedLocation;
      if (canVisit) step++;
      stops.add(
        RouteStop(
          step: canVisit ? step : 0,
          artwork: art,
          available: canVisit,
          warning: art.isExhibited
              ? (canVisit ? '' : 'Posizione in planimetria da verificare.')
              : art.statusNote.isEmpty
              ? art.statusLabel
              : '${art.statusLabel} · ${art.statusNote}',
        ),
      );
    }

    final availableStops = stops.where((s) => s.available).toList();
    final needsAttention =
        focusArtworks
            .where((art) => !art.isExhibited && !plan.isVisited(art.id))
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final excludedIds = {...plan.focusIds, ...plan.visitedIds};
    Artwork? missingArtwork;
    Artwork? replacement;
    for (final artwork in needsAttention) {
      missingArtwork = artwork;
      replacement = TourPlanner.suggestReplacement(
        artwork,
        all,
        excludedIds: excludedIds,
      );
      if (replacement != null) break;
    }
    final suggested = replacement;
    final visitedCount = availableStops
        .where((s) => plan.isVisited(s.artwork.id))
        .length;
    final estMinutes = availableStops.isEmpty
        ? 0
        : math.max(10, availableStops.length * 7);

    final allOnFloor = all
        .where((a) => a.floor == _activeFloor && a.hasMappedLocation)
        .toList();
    final floorArtworks =
        allOnFloor.where((a) {
            if (_showAllPins) return true;
            return plan.isInFocus(a.id) || _selectedArtworkId == a.id;
          }).toList()
          // Disegna prima i puntini secondari e sopra i pin principali / selezionati
          ..sort((a, b) {
            int z(Artwork x) {
              if (_selectedArtworkId == x.id) return 3;
              if (plan.isInFocus(x.id)) return 2;
              return 0;
            }

            return z(a).compareTo(z(b));
          });
    final floorStops = stops
        .where((s) => s.artwork.floor == _activeFloor)
        .toList();
    final stopByArtId = {for (final s in floorStops) s.artwork.id: s};

    final q = _findQuery.trim().toLowerCase();
    final searchMatches = q.isEmpty
        ? <Artwork>[]
        : all
              .where(
                (a) =>
                    a.hasMappedLocation &&
                    (a.title.toLowerCase().contains(q) ||
                        a.room.toLowerCase().contains(q)),
              )
              .take(4)
              .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(isUffizi ? 'Planimetria Uffizi' : 'Planimetria MANN'),
        actions: [
          if (plan.focusIds.isNotEmpty)
            TextButton(
              onPressed: plan.clearFocus,
              child: const Text(
                'Svuota',
                style: TextStyle(color: Color(0xFF6E6E6A)),
              ),
            ),
        ],
      ),
      body: all.isEmpty
          ? Center(
              child: syncedAt == null && !_refreshFailed
                  ? const CircularProgressIndicator()
                  : TextButton.icon(
                      onPressed: _refreshing ? null : _refreshAvailability,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        _refreshFailed
                            ? 'Catalogo non raggiungibile. Riprova'
                            : 'Catalogo vuoto. Aggiorna',
                      ),
                    ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                Row(
                  children: [
                    Icon(
                      _refreshFailed
                          ? Icons.cloud_off_outlined
                          : Icons.schedule,
                      size: 16,
                      color: MuseumTheme.mutedInk,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        availabilityLabel,
                        style: const TextStyle(
                          color: MuseumTheme.mutedInk,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _refreshing ? null : _refreshAvailability,
                      tooltip: 'Aggiorna disponibilità',
                      icon: _refreshing
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                if (missingArtwork case final missing?) ...[
                  _UnavailableStopCard(
                    artwork: missing,
                    replacement: suggested,
                    onReplace: suggested == null
                        ? null
                        : () {
                            if (plan.replaceUnavailableStop(
                              missing.id,
                              suggested.id,
                            )) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${suggested.title} aggiunta al percorso.',
                                  ),
                                ),
                              );
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                ],
                // Quick room/artwork finder
                TextField(
                  controller: _findCtrl,
                  onChanged: (v) => setState(() => _findQuery = v),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Trova opera o sala (es. Caracalla, Sala 11, 78)',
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
                    suffixIcon: _findQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _findCtrl.clear();
                              setState(() => _findQuery = '');
                            },
                          )
                        : null,
                  ),
                ),

                if (searchMatches.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE4E4E0)),
                    ),
                    child: Column(
                      children: [
                        for (final m in searchMatches)
                          ListTile(
                            dense: true,
                            leading: ArtworkPhoto(
                              artwork: m,
                              width: 34,
                              height: 34,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            title: Text(
                              m.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Text(
                              '${m.floorLabel} · ${m.room}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onTap: () {
                              _findCtrl.clear();
                              setState(() {
                                _findQuery = '';
                                _activeFloor = m.floor;
                                _selectedArtworkId = m.id;
                                _showAllPins = true;
                              });
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _centerOnArtwork(m);
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // Level selector (MANN 0/1/2 vs Uffizi 2°/1° Piano)
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: isUffizi
                      ? const [
                          ButtonSegment(
                            value: 2,
                            label: Text(
                              '2° Piano · Rinascimento',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text(
                              '1° Piano · Caravaggio',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ]
                      : const [
                          ButtonSegment(
                            value: 0,
                            label: Text(
                              'Livello 0',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text(
                              'Liv. 1 · Mosaici',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          ButtonSegment(
                            value: 2,
                            label: Text(
                              'Livello 2',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                  selected: {isUffizi && _activeFloor == 0 ? 2 : _activeFloor},
                  onSelectionChanged: (s) {
                    _zoomCtrl.value = Matrix4.identity();
                    setState(() => _activeFloor = s.first);
                  },
                ),

                const SizedBox(height: 8),

                // "Sono qui" dropdown
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE4E4E0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.my_location,
                        size: 16,
                        color: Color(0xFF1F5C4E),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Partenza:',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF6E6E6A),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isDense: true,
                            isExpanded: true,
                            value: currentStart.id,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF141414),
                            ),
                            items: [
                              for (final lm in landmarks)
                                DropdownMenuItem(
                                  value: lm.id,
                                  child: Text(lm.label),
                                ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              final lm = landmarks.firstWhere((e) => e.id == v);
                              setState(() {
                                _startId = v;
                                _activeFloor = lm.floor;
                              });
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Official PDF Floorplan inside InteractiveViewer (ampia, zoomabile fino a 6x + fullscreen)
                Builder(
                  builder: (context) {
                    final screenH = MediaQuery.sizeOf(context).height;
                    final mapBoxH = _fullscreenMap
                        ? (screenH - 210).clamp(360.0, 760.0)
                        : (screenH * 0.46).clamp(280.0, 460.0);
                    final focusedArt = _selectedArtworkId == null
                        ? null
                        : floorArtworks
                              .where((a) => a.id == _selectedArtworkId)
                              .firstOrNull;
                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE4E4E0)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          SizedBox(
                            height: mapBoxH,
                            width: double.infinity,
                            child: Stack(
                              children: [
                                LayoutBuilder(
                                  builder: (context, box) {
                                    final aspect = _floorAspectRatioFor(
                                      isUffizi,
                                    );
                                    double contentW = box.maxWidth;
                                    double contentH = contentW / aspect;
                                    if (contentH > box.maxHeight) {
                                      contentH = box.maxHeight;
                                      contentW = contentH * aspect;
                                    }
                                    _mapViewportW = box.maxWidth;
                                    _mapViewportH = box.maxHeight;
                                    _mapContentW = contentW;
                                    _mapContentH = contentH;
                                    final offsetX =
                                        (box.maxWidth - contentW) / 2;
                                    final offsetY =
                                        (box.maxHeight - contentH) / 2;
                                    _mapOffsetX = offsetX;
                                    _mapOffsetY = offsetY;
                                    if (_pendingFocusArtwork != null &&
                                        _pendingFocusArtwork!.floor ==
                                            _activeFloor) {
                                      final pending = _pendingFocusArtwork!;
                                      _pendingFocusArtwork = null;
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (mounted) {
                                              _centerOnArtwork(pending);
                                            }
                                          });
                                    }
                                    return InteractiveViewer(
                                      transformationController: _zoomCtrl,
                                      minScale: 1.0,
                                      maxScale: 6.0,
                                      boundaryMargin: const EdgeInsets.all(80),
                                      child: SizedBox(
                                        width: box.maxWidth,
                                        height: box.maxHeight,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Positioned(
                                              left: offsetX,
                                              top: offsetY,
                                              width: contentW,
                                              height: contentH,
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  Positioned.fill(
                                                    child: Image.asset(
                                                      _floorAssetFor(isUffizi),
                                                      fit: BoxFit.fill,
                                                    ),
                                                  ),
                                                  Positioned.fill(
                                                    child: IgnorePointer(
                                                      child: CustomPaint(
                                                        painter:
                                                            _RouteOverlayPainter(
                                                              floor:
                                                                  _activeFloor,
                                                              routeStops:
                                                                  floorStops,
                                                              startLandmark:
                                                                  currentStart,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                  for (final cluster
                                                      in _clusterArtworks(
                                                        floorArtworks,
                                                      ))
                                                    _buildClusterPin(
                                                      cluster: cluster,
                                                      stopByArtId: stopByArtId,
                                                      plan: plan,
                                                      w: contentW,
                                                      h: contentH,
                                                      onTap: () =>
                                                          _openClusterSheet(
                                                            cluster,
                                                            plan,
                                                            stopByArtId,
                                                          ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (focusedArt != null)
                                  Positioned(
                                    top: 8,
                                    left: 8,
                                    right: 52,
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        6,
                                        6,
                                        6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF141414)
                                            .withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.my_location_rounded,
                                            size: 15,
                                            color: Color(0xFFFACC15),
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  focusedArt.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12.2,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  focusedArt.room.replaceAll(
                                                    ' (Open Data)',
                                                    '',
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.78,
                                                        ),
                                                    fontSize: 10.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: () => _openArtworkSheet(
                                              focusedArt,
                                              plan,
                                              step: stopByArtId[focusedArt.id]
                                                  ?.step,
                                            ),
                                            style: TextButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFFFACC15,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            child: const Text(
                                              'Scheda',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Ricentra',
                                            icon: const Icon(
                                              Icons.center_focus_strong_rounded,
                                              size: 16,
                                              color: Colors.white,
                                            ),
                                            padding: const EdgeInsets.all(4),
                                            constraints: const BoxConstraints(),
                                            onPressed: () =>
                                                _centerOnArtwork(focusedArt),
                                          ),
                                          IconButton(
                                            tooltip: 'Chiudi',
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                              color: Colors.white70,
                                            ),
                                            padding: const EdgeInsets.all(4),
                                            constraints: const BoxConstraints(),
                                            onPressed: () => setState(
                                              () => _selectedArtworkId = null,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  right: 8,
                                  bottom: 8,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.95,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: const Color(0xFFE4E4E0),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _ZoomBtn(
                                          icon: _fullscreenMap
                                              ? Icons.close_fullscreen_rounded
                                              : Icons.open_in_full_rounded,
                                          onTap: () => setState(
                                            () => _fullscreenMap =
                                                !_fullscreenMap,
                                          ),
                                        ),
                                        const Divider(height: 1),
                                        _ZoomBtn(
                                          icon: Icons.add,
                                          onTap: () => _zoomBy(1.5),
                                        ),
                                        const Divider(height: 1),
                                        _ZoomBtn(
                                          icon: Icons.remove,
                                          onTap: () => _zoomBy(0.67),
                                        ),
                                        const Divider(height: 1),
                                        _ZoomBtn(
                                          icon: Icons.fit_screen_outlined,
                                          onTap: () => _zoomCtrl.value =
                                              Matrix4.identity(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF7F7F5),
                              border: Border(
                                top: BorderSide(color: Color(0xFFE4E4E0)),
                              ),
                            ),
                            child: Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const _LegendDot(
                                  color: Color(0xFF1F5C4E),
                                  label: 'Partenza / Vista',
                                ),
                                const _LegendDot(
                                  color: Color(0xFF8C2D19),
                                  label: 'Tappa Focus',
                                ),
                                const _LegendDot(
                                  color: Color(0xFFD97706),
                                  label: 'Prestito / Restauro',
                                ),
                                const _LegendDot(
                                  color: Color(0xFF141414),
                                  label: 'Opera',
                                ),
                                GestureDetector(
                                  onTap: () => setState(
                                    () => _showAllPins = !_showAllPins,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _showAllPins
                                          ? const Color(0xFF141414)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFFD6D3CB),
                                      ),
                                    ),
                                    child: Text(
                                      _showAllPins
                                          ? 'Tutte (${allOnFloor.length})'
                                          : 'Solo tappe',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: _showAllPins
                                            ? Colors.white
                                            : const Color(0xFF141414),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (floorStops.any((stop) => stop.available))
                            const Padding(
                              padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                              child: Text(
                                'Il tratteggio indica l’ordine delle tappe.',
                                style: TextStyle(
                                  color: MuseumTheme.mutedInk,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),

                // Barra orizzontale esplorabile di tutte le opere sul piano attivo
                if (allOnFloor.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Opere su questo piano (${allOnFloor.length})',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF141414),
                        ),
                      ),
                      const Text(
                        'Tocca per localizzare',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6E6E6A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 82,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: allOnFloor.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final item = allOnFloor[idx];
                        final isSel = _selectedArtworkId == item.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _openArtworkSheet(
                            item,
                            plan,
                            step: stopByArtId[item.id]?.step,
                          ),
                          child: Container(
                            width: 205,
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF8C2D19)
                                    : const Color(0xFFE4E4E0),
                                width: isSel ? 1.8 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                ArtworkPhoto(
                                  artwork: item,
                                  width: 54,
                                  height: 66,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.2,
                                          height: 1.18,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF141414),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        item.room.split('·').first.trim(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.8,
                                          color: Color(0xFF6E6E6A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                if (stops.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE4E4E0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Nessuna opera nel percorso',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Tocca un pin sulla planimetria oppure carica il percorso breve con i 5 capolavori principali.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6E6E6A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: plan.applyMasterpiecesPreset,
                            child: const Text(
                              'Carica percorso breve (5 opere)',
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE4E4E0)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Viste $visitedCount su ${availableStops.length}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              '~$estMinutes min',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: Color(0xFF6E6E6A),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: availableStops.isEmpty
                                ? 0
                                : visitedCount / availableStops.length,
                            minHeight: 5,
                            backgroundColor: const Color(0xFFEAEAE6),
                            color: const Color(0xFF1F5C4E),
                          ),
                        ),
                        if (stops.length > availableStops.length) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${stops.length - availableStops.length} tappe escluse dalla guida.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF92400E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: availableStops.isEmpty
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => TourPlayerScreen(
                                        tourTitle: 'Percorso Focus',
                                        stops: availableStops
                                            .map((s) => s.artwork)
                                            .toList(),
                                      ),
                                    ),
                                  ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 19,
                            ),
                            label: const Text('Avvia guida passo-passo'),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  for (final stop in stops)
                    _StopRow(
                      stop: stop,
                      visited: plan.isVisited(stop.artwork.id),
                      onLocate: !stop.artwork.hasMappedLocation
                          ? null
                          : () {
                              setState(() {
                                _activeFloor = stop.artwork.floor;
                                _selectedArtworkId = stop.artwork.id;
                              });
                            },
                      onToggleVisited: stop.available
                          ? () => plan.toggleVisited(stop.artwork.id)
                          : null,
                      onOpenDetail: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ArtworkDetailScreen(artwork: stop.artwork),
                        ),
                      ),
                    ),
                ],
              ],
            ),
    );
  }

  Widget _buildClusterPin({
    required List<Artwork> cluster,
    required Map<int, RouteStop> stopByArtId,
    required VisitPlanProvider plan,
    required double w,
    required double h,
    required VoidCallback onTap,
  }) {
    final anchor = cluster.first;
    final focusStop = cluster
        .map((a) => stopByArtId[a.id])
        .whereType<RouteStop>()
        .firstOrNull;
    final anyWarning = cluster.any((a) => !a.isExhibited);
    final allVisited =
        cluster.isNotEmpty && cluster.every((a) => plan.isVisited(a.id));
    final highlighted = cluster.any((a) => a.id == _selectedArtworkId);
    final isMulti = cluster.length > 1;

    final visualSize = (focusStop != null || highlighted)
        ? 18.0
        : (isMulti ? 16.0 : 12.0);
    final hitSize = highlighted ? 34.0 : 28.0;

    final bgColor = allVisited
        ? const Color(0xFF1F5C4E)
        : anyWarning
        ? const Color(0xFFD97706)
        : focusStop != null
        ? const Color(0xFF8C2D19)
        : isMulti
        ? const Color(0xFF292524)
        : const Color(0xFF141414);

    final label = allVisited
        ? '✓'
        : anyWarning
        ? '!'
        : focusStop != null
        ? '${focusStop.step}'
        : isMulti
        ? '${cluster.length}'
        : '';

    return Positioned(
      left: anchor.mapX * w - hitSize / 2,
      top: anchor.mapY * h - hitSize / 2,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: hitSize,
          height: hitSize,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (highlighted)
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFACC15).withValues(alpha: 0.34),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFFACC15),
                        width: 1.8,
                      ),
                    ),
                  ),
                Container(
                  width: visualSize,
                  height: visualSize,
                  decoration: BoxDecoration(
                    color: bgColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: highlighted
                          ? const Color(0xFFFACC15)
                          : Colors.white,
                      width: highlighted ? 2.2 : 1.3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.24),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.0,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ZoomBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 17, color: const Color(0xFF141414)),
      ),
    );
  }
}

class _UnavailableStopCard extends StatelessWidget {
  final Artwork artwork;
  final Artwork? replacement;
  final VoidCallback? onReplace;

  const _UnavailableStopCard({
    required this.artwork,
    required this.replacement,
    required this.onReplace,
  });

  @override
  Widget build(BuildContext context) {
    final suggested = replacement;
    final palette = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.primaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${artwork.title} · ${artwork.statusLabel}',
              style: MuseumTheme.serifTitle(
                size: 19,
                color: palette.onPrimaryContainer,
              ),
            ),
            if (suggested == null || artwork.statusNote.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                artwork.statusNote.isNotEmpty
                    ? artwork.statusNote
                    : 'Nessuna alternativa mappata sullo stesso piano.',
                style: TextStyle(color: palette.onPrimaryContainer),
              ),
            ],
            if (suggested != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  ArtworkPhoto(
                    artwork: suggested,
                    width: 52,
                    height: 52,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          suggested.room == artwork.room
                              ? 'Alternativa nella stessa sala'
                              : 'Alternativa sullo stesso piano',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          suggested.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: palette.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          suggested.room,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onReplace,
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('Sostituisci tappa'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  final RouteStop stop;
  final bool visited;
  final VoidCallback? onLocate;
  final VoidCallback? onToggleVisited;
  final VoidCallback onOpenDetail;

  const _StopRow({
    required this.stop,
    required this.visited,
    required this.onLocate,
    required this.onToggleVisited,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: !stop.available
                ? const Color(0xFFF59E0B)
                : const Color(0xFFE4E4E0),
          ),
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: onLocate,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: visited
                      ? const Color(0xFF1F5C4E)
                      : stop.available
                      ? const Color(0xFF8C2D19)
                      : const Color(0xFFD97706),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  visited ? '✓' : (stop.available ? '${stop.step}' : '!'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: onOpenDetail,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stop.artwork.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        decoration: visited ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stop.available
                          ? '${stop.artwork.floorLabel} · ${stop.artwork.room}'
                          : stop.warning,
                      style: TextStyle(
                        fontSize: 12,
                        color: stop.available
                            ? const Color(0xFF6E6E6A)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (onToggleVisited != null)
              IconButton(
                tooltip: visited ? 'Segna non vista' : 'Segna vista',
                icon: Icon(
                  visited ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 21,
                  color: visited
                      ? const Color(0xFF1F5C4E)
                      : const Color(0xFFA8A8A2),
                ),
                onPressed: onToggleVisited,
              ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: Color(0xFF52524E)),
        ),
      ],
    );
  }
}

class _RouteOverlayPainter extends CustomPainter {
  final int floor;
  final List<RouteStop> routeStops;
  final _StartLandmark startLandmark;

  _RouteOverlayPainter({
    required this.floor,
    required this.routeStops,
    required this.startLandmark,
  });

  void _drawDashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1) return;
    const dash = 6.0;
    const gap = 4.0;
    double cur = 0;
    while (cur < dist) {
      final t0 = cur / dist;
      final t1 = math.min(cur + dash, dist) / dist;
      canvas.drawLine(
        Offset(a.dx + dx * t0, a.dy + dy * t0),
        Offset(a.dx + dx * t1, a.dy + dy * t1),
        paint,
      );
      cur += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final startPoint = startLandmark.floor == floor
        ? Offset(startLandmark.x * w, startLandmark.y * h)
        : switch (floor) {
            1 => Offset(0.48 * w, 0.62 * h),
            2 => Offset(0.50 * w, 0.22 * h),
            _ => Offset(0.145 * w, 0.91 * h),
          };

    // Start location marker
    canvas.drawCircle(
      startPoint,
      8.5,
      Paint()..color = const Color(0xFF1F5C4E).withValues(alpha: 0.22),
    );
    canvas.drawCircle(startPoint, 5, Paint()..color = const Color(0xFF1F5C4E));
    canvas.drawCircle(
      startPoint,
      5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final availableStops = routeStops.where((s) => s.available).toList();
    if (availableStops.isEmpty) return;

    final routePaint = Paint()
      ..color = const Color(0xFF8C2D19)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    Offset prev = startPoint;
    for (final stop in availableStops) {
      final next = Offset(stop.artwork.mapX * w, stop.artwork.mapY * h);
      _drawDashed(canvas, prev, next, routePaint);
      prev = next;
    }
  }

  @override
  bool shouldRepaint(covariant _RouteOverlayPainter oldDelegate) {
    return oldDelegate.floor != floor ||
        oldDelegate.routeStops != routeStops ||
        oldDelegate.startLandmark.id != startLandmark.id;
  }
}

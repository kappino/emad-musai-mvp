import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artwork.dart';
import '../repositories/museum_repository.dart';
import '../widgets/status_badge.dart';
import 'artwork_detail_screen.dart';

class RouteMapScreen extends StatefulWidget {
  final List<int> artworkIds;

  const RouteMapScreen({super.key, required this.artworkIds});

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> {
  FocusRoute? _route;
  int _selectedFloor = 0;
  bool _loading = true;
  String? _error;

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
      final route = await repo.buildRoute(widget.artworkIds);
      if (!mounted) return;
      final firstFloor = route.stops.isNotEmpty
          ? route.stops.first.artwork.floor
          : 0;
      setState(() {
        _route = route;
        _selectedFloor = firstFloor;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Percorso & Mappa MANN')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _buildContent(_route!),
    );
  }

  Widget _buildContent(FocusRoute route) {
    final floorStops = route.stops
        .where((s) => s.artwork.floor == _selectedFloor)
        .toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Riepilogo percorso
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _stat(
                  'Opere esposte',
                  '${route.availableCount}/${route.totalSelected}',
                ),
                _stat('Non esposte', '${route.unavailableCount}'),
                _stat('Durata stimata', '~${route.estimatedMinutes} min'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              label: Text('Piano Terra'),
              icon: Icon(Icons.layers),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Primo Piano'),
              icon: Icon(Icons.stairs),
            ),
          ],
          selected: {_selectedFloor},
          onSelectionChanged: (s) => setState(() => _selectedFloor = s.first),
        ),
        const SizedBox(height: 12),
        // Planimetria schematica interattiva
        Card(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 230,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                return Stack(
                  children: [
                    CustomPaint(
                      size: Size(w, h),
                      painter: _MuseumFloorPainter(
                        floor: _selectedFloor,
                        stops: floorStops,
                      ),
                    ),
                    for (final stop in floorStops)
                      Positioned(
                        left: (stop.artwork.mapX * w - 18).clamp(8, w - 40),
                        top: (stop.artwork.mapY * h - 18).clamp(8, h - 40),
                        child: GestureDetector(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ArtworkDetailScreen(artwork: stop.artwork),
                            ),
                          ),
                          child: Tooltip(
                            message:
                                '${stop.artwork.title} (${stop.artwork.room})',
                            child: CircleAvatar(
                              radius: 17,
                              backgroundColor: stop.available
                                  ? const Color(0xFF0F766E)
                                  : const Color(0xFFD97706),
                              foregroundColor: Colors.white,
                              child: Text(
                                stop.available ? '${stop.step}' : '!',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Tappe ordinate per piano e sala',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final stop in route.stops)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: stop.available ? null : const Color(0xFFFFFBEB),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: stop.available
                    ? const Color(0xFF0F766E)
                    : const Color(0xFFD97706),
                foregroundColor: Colors.white,
                child: Text(stop.available ? '${stop.step}' : '!'),
              ),
              title: Text(
                stop.artwork.title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${stop.artwork.floorLabel} · ${stop.artwork.room}'),
                  const SizedBox(height: 4),
                  StatusBadge(artwork: stop.artwork),
                  if (stop.warning.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      stop.warning,
                      style: const TextStyle(
                        color: Color(0xFF92400E),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ArtworkDetailScreen(artwork: stop.artwork),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _stat(String label, String value) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      Text(label, style: const TextStyle(fontSize: 11.5)),
    ],
  );
}

class _MuseumFloorPainter extends CustomPainter {
  final int floor;
  final List<RouteStop> stops;

  _MuseumFloorPainter({required this.floor, required this.stops});

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFFF3F4F6);
    canvas.drawRect(Offset.zero & size, bg);

    // Ali schematiche del palazzo del MANN (pianta ad U con cortili)
    final roomPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final wallPaint = Paint()
      ..color = const Color(0xFF9CA3AF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    final wings = [
      Rect.fromLTWH(
        size.width * 0.06,
        size.height * 0.12,
        size.width * 0.88,
        size.height * 0.28,
      ),
      Rect.fromLTWH(
        size.width * 0.06,
        size.height * 0.40,
        size.width * 0.28,
        size.height * 0.48,
      ),
      Rect.fromLTWH(
        size.width * 0.66,
        size.height * 0.40,
        size.width * 0.28,
        size.height * 0.48,
      ),
      Rect.fromLTWH(
        size.width * 0.34,
        size.height * 0.60,
        size.width * 0.32,
        size.height * 0.28,
      ),
    ];
    for (final r in wings) {
      canvas.drawRect(r, roomPaint);
      canvas.drawRect(r, wallPaint);
    }

    // Linea percorso tra le tappe esposte sullo stesso piano
    final availableStops = stops.where((s) => s.available).toList();
    if (availableStops.length >= 2) {
      final pathPaint = Paint()
        ..color = const Color(0xFF0F766E)
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (var i = 0; i < availableStops.length; i++) {
        final pt = Offset(
          availableStops[i].artwork.mapX * size.width,
          availableStops[i].artwork.mapY * size.height,
        );
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(path, pathPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MuseumFloorPainter old) =>
      old.floor != floor || old.stops.length != stops.length;
}

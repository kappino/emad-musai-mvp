/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../models/map_landmarks.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';

/// Singola azione di zoom. Controller della trasformazione e limiti di ingrandimento restano in RouteMapScreen.
class MapZoomButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const MapZoomButton({super.key, required this.icon, required this.onTap});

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

/// Spiega perché una tappa non è disponibile e, quando previsto, propone un'alternativa.
class UnavailableStopCard extends StatelessWidget {
  final Artwork artwork;
  final Artwork? replacement;
  final VoidCallback? onReplace;

  const UnavailableStopCard({
    super.key,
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
              if (onReplace != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onReplace,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Sostituisci tappa'),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 6),
                Text(
                  'Suggerimento facoltativo: questa opera non sostituisce la tappa ufficiale.',
                  style: TextStyle(
                    fontSize: 11,
                    color: palette.onPrimaryContainer,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Rappresentazione testuale di una tappa; è il genitore a stabilire quando risulta visitata.
class RouteStopRow extends StatelessWidget {
  final RouteStop stop;
  final bool visited;
  final VoidCallback? onLocate;
  final VoidCallback? onToggleVisited;
  final VoidCallback onOpenDetail;

  const RouteStopRow({
    super.key,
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
                          ? 'Tappa ${stop.step} · ${stop.artwork.floorLabel} · ${stop.artwork.room}'
                          : 'Tappa ${stop.step} · ${stop.warning}',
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

/// Elemento compatto della legenda, con gli stessi colori utilizzati dagli indicatori sulla mappa.
class MapLegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const MapLegendDot({super.key, required this.color, required this.label});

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

/// Disegna il tracciato sopra la planimetria utilizzando coordinate normalizzate.
class RouteOverlayPainter extends CustomPainter {
  final int floor;
  final List<RouteStop> routeStops;
  final StartLandmark startLandmark;
  final Offset? exitTransition;
  final Offset? entryTransition;

  RouteOverlayPainter({
    required this.floor,
    required this.routeStops,
    required this.startLandmark,
    this.exitTransition,
    this.entryTransition,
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

    final startPoint = entryTransition != null
        ? Offset(entryTransition!.dx * w, entryTransition!.dy * h)
        : startLandmark.floor == floor
        ? Offset(startLandmark.x * w, startLandmark.y * h)
        : switch (floor) {
            1 => Offset(0.48 * w, 0.62 * h),
            2 => Offset(0.50 * w, 0.28 * h),
            _ => Offset(0.145 * w, 0.91 * h),
          };

    if (entryTransition == null) {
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
    }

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

    if (exitTransition != null) {
      final exitPt = Offset(exitTransition!.dx * w, exitTransition!.dy * h);
      final transitionPaint = Paint()
        ..color = const Color(0xFF1D4ED8)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      _drawDashed(canvas, prev, exitPt, transitionPaint);
    }
  }

  @override
  bool shouldRepaint(covariant RouteOverlayPainter oldDelegate) {
    return oldDelegate.floor != floor ||
        oldDelegate.routeStops != routeStops ||
        oldDelegate.startLandmark.id != startLandmark.id ||
        oldDelegate.exitTransition != exitTransition ||
        oldDelegate.entryTransition != entryTransition;
  }
}

/// Evidenzia il collegamento tramite scale o ascensore quando il visitatore cambia piano.
class FloorTransitionPin extends StatelessWidget {
  final String label;
  final bool goingUp;
  final VoidCallback onTap;

  const FloorTransitionPin({
    super.key,
    required this.label,
    required this.goingUp,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: const Color(0xFF1D4ED8),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 4,
                  offset: Offset(0, 1.5),
                ),
              ],
            ),
            child: const Icon(
              Icons.stairs_rounded,
              size: 13.5,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: const Color(0xFF1D4ED8),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Colors.white, width: 1),
            ),
            child: Text(
              '${goingUp ? '↑' : '↓'} $label',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8.5,
                fontWeight: FontWeight.w800,
                height: 1.05,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

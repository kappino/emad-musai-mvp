// Map markers that summarize the availability and visit state of nearby artworks.
import 'package:flutter/material.dart';

import '../../models/artwork.dart';

/// Marker for a group of artworks sharing nearby map coordinates.
/// A cluster is a visual aggregation only: individual artwork IDs and route
/// state remain intact, allowing the parent to open the correct room detail.
///
/// The parent retains route and selection state. This widget translates that
/// state into a compact marker and forwards taps to the owning screen.
class RouteArtworkClusterPin extends StatelessWidget {
  final List<Artwork> cluster;
  final Map<int, RouteStop> stopByArtId;
  final bool Function(int artworkId) isVisited;
  final int? selectedArtworkId;
  final double width;
  final double height;
  final VoidCallback onTap;

  const RouteArtworkClusterPin({
    super.key,
    required this.cluster,
    required this.stopByArtId,
    required this.isVisited,
    required this.selectedArtworkId,
    required this.width,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {

    final anchor = cluster.first;
    final focusStop = cluster
        .map((a) => stopByArtId[a.id])
        .whereType<RouteStop>()
        .firstOrNull;
    final anyWarning = cluster.any((a) => !a.isExhibited);
    final allVisited =
        cluster.isNotEmpty && cluster.every((a) => isVisited(a.id));
    final highlighted = cluster.any((a) => a.id == selectedArtworkId);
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
      left: anchor.mapX * width - hitSize / 2,
      top: anchor.mapY * height - hitSize / 2,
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

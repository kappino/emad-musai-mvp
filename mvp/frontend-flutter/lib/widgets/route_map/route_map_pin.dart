/// Modulo: undefined
///
/// I widget non eseguono operazioni di dominio autonome: ricevono dati e stato già risolti,
/// quindi notificano le interazioni al componente che governa la visita o la planimetria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';

/// Indicatore per un gruppo di opere che condividono coordinate cartografiche ravvicinate.
/// Il raggruppamento è soltanto visivo: gli identificativi delle singole opere e lo stato del percorso
/// restano invariati, così il genitore può aprire il dettaglio corretto della sala.
///
/// Il genitore conserva lo stato del percorso e della selezione. Questo widget traduce tali dati
/// in un indicatore compatto e inoltra i tocchi alla schermata proprietaria.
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

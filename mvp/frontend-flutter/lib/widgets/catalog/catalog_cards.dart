/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';
import '../common/artwork_photo.dart';
import '../common/status_badge.dart';

/// Contratto dati immutabile utilizzato da [TourPosterCard].
/// Separare i contenuti dal layout permette di riordinare il carosello senza modificare i dati.
class TourPosterData {
  final String title;
  final String meta;
  final String badge;
  final Artwork cover;
  final VoidCallback onTap;

  const TourPosterData({
    required this.title,
    required this.meta,
    required this.badge,
    required this.cover,
    required this.onTap,
  });
}

/// Scheda editoriale di grandi dimensioni per avviare una visita curata o generata.
class TourPosterCard extends StatelessWidget {
  final TourPosterData data;

  const TourPosterCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: data.onTap,
      child: Container(
        width: 224,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: MuseumTheme.ink,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ArtworkPhoto(artwork: data.cover),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.48, 1.0],
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.82),
                  ],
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
                      fontSize: 18,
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
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.84),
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
}

/// Accesso rapido compatto della home. L'azione è fornita dal componente proprietario, senza navigazione interna.
class DashboardTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const DashboardTile({
    super.key,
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

/// Scheda riutilizzabile con stile di selezione, ma senza uno stato di selezione interno.
class FilterTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const FilterTab({
    super.key,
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

/// Scheda di un'opera del catalogo; selezione e apertura del dettaglio sono delegate a callback.
class ArtworkCard extends StatelessWidget {
  final Artwork artwork;
  final Color accent;
  final bool selected;
  final VoidCallback onToggleFocus;
  final VoidCallback onOpen;

  const ArtworkCard({
    super.key,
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

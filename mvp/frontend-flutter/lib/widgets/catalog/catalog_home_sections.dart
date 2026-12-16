/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';
import '../common/artwork_photo.dart';
import '../../services/voice_input_service.dart';
import '../../theme/museum_theme.dart';
import 'catalog_cards.dart';

/// Punto di accesso alla creazione vocale del percorso; registrazione e pianificazione restano esterne a questo widget.
class VoiceTourBanner extends StatelessWidget {
  final Color accent;
  final double horizontalPadding;
  final VoidCallback onTap;

  const VoiceTourBanner({
    super.key,
    required this.accent,
    required this.horizontalPadding,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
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
              Icon(Icons.arrow_forward_rounded, size: 18, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// Costruisce i poster dei percorsi per il museo usando i dati di catalogo già caricati.
/// La schermata genitore fornisce le callback, così il componente non gestisce direttamente la navigazione.
class TourPostersCarousel extends StatelessWidget {
  final bool isUffizi;
  final List<CuratedTour> tours;
  final List<Artwork> allArtworks;
  final List<Artwork> highlights;
  final int exhibitedCount;
  final double horizontalPadding;
  final void Function(int? minutesBudget) onStartCircular;
  final void Function(int tourId) onStartTour;

  const TourPostersCarousel({
    super.key,
    required this.isUffizi,
    required this.tours,
    required this.allArtworks,
    required this.highlights,
    required this.exhibitedCount,
    required this.horizontalPadding,
    required this.onStartCircular,
    required this.onStartTour,
  });

  @override
  Widget build(BuildContext context) {
    final posters = <TourPosterData>[];
    if (isUffizi && highlights.isNotEmpty) {
      posters.add(
        TourPosterData(
          title: 'Percorso 1 ora',
          meta: '10 tappe · Giro circolare consigliato',
          badge: 'CONSIGLIATO',
          cover: highlights.first,
          onTap: () => onStartCircular(60),
        ),
      );
    }
    final usedCoverIds = <int>{};
    for (int i = 0; i < tours.length; i++) {
      final t = tours[i];
      final tourArtworks = allArtworks.where((a) => t.artworkIds.contains(a.id)).toList();
      final nonIntroTourArtworks = tourArtworks.where((a) => a.code != 'MANN-AG-01').toList();
      final candidates = nonIntroTourArtworks.isNotEmpty ? nonIntroTourArtworks : tourArtworks;
      final forcedErcole = t.title == 'Benvenuto al MANN · Giro Completo'
          ? allArtworks.where((a) => a.code == 'MANN-6001').firstOrNull
          : null;
      final cover = forcedErcole ?? candidates.firstWhere(
        (a) => ArtworkPhoto.hasBundledAsset(a.code) && !usedCoverIds.contains(a.id),
        orElse: () => candidates.firstWhere(
          (a) => ArtworkPhoto.hasBundledAsset(a.code),
          orElse: () => candidates.firstWhere(
            (a) => a.imageUrl.isNotEmpty && !usedCoverIds.contains(a.id),
            orElse: () => candidates.isNotEmpty
                ? candidates.first
                : (highlights.isNotEmpty
                      ? highlights[(i + 1) % highlights.length]
                      : allArtworks.first),
          ),
        ),
      );
      usedCoverIds.add(cover.id);
      posters.add(
        TourPosterData(
          title: t.title,
          meta: t.title == 'Benvenuto al MANN · Giro Completo'
              ? '${t.artworkIds.length} tappe · ≥126 min di video'
              : '${t.artworkIds.length} tappe · ~${t.estimatedMinutes} min',
          badge: t.category.toUpperCase(),
          cover: cover,
          onTap: () => onStartTour(t.id),
        ),
      );
    }
    if (isUffizi && highlights.length > 1) {
      posters.add(
        TourPosterData(
          title: 'Visita Completa',
          meta: '$exhibitedCount opere in sala · Tutto il museo',
          badge: 'FULL TOUR',
          cover: highlights[1],
          onTap: () => onStartCircular(null),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SizedBox(
        height: 300,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          itemCount: posters.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, idx) => TourPosterCard(data: posters[idx]),
        ),
      ),
    );
  }
}

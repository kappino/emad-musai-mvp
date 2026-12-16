/// Modulo: undefined
///
/// I widget descrivono e presentano lo stato ricevuto; le modifiche vengono comunicate
/// al componente proprietario tramite callback, evitando fonti di stato parallele.


import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../config/app_config.dart';
import '../../models/artwork.dart';

/// Mostra un'immagine dell'opera applicando una sequenza di ripiego prevedibile:
/// prima la risorsa inclusa nell'app, poi l'URL remoto e infine un segnaposto neutro.
/// Centralizzare questa regola rende coerente il comportamento delle immagini in
/// schede del catalogo, mappe, strumenti del curatore e riproduttore della guida.
class ArtworkPhoto extends StatelessWidget {
  static const Set<String> bundledCodes = {
    'MANN-10020',
    'MANN-27611',
    'MANN-5626',
    'MANN-6001',
    'MANN-6002',
    'MANN-6009',
    'MANN-6011',
    'MANN-6020',
    'MANN-6033',
    'MANN-6374',
    'MANN-9084',
    'MANN-9991',
    'MANN-AG-01',
    'UFF-1351',
    'UFF-1437',
    'UFF-1447',
    'UFF-1456',
    'UFF-1594',
    'UFF-1618',
    'UFF-5312',
    'UFF-8344',
    'UFF-8360',
    'UFF-878',
  };

  static bool hasBundledAsset(String code) => bundledCodes.contains(code);

  final Artwork artwork;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const ArtworkPhoto({
    super.key,
    required this.artwork,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final child = hasBundledAsset(artwork.code)
        ? Image.asset(
            'assets/images/artworks/${artwork.code}.jpg',
            width: width,
            height: height,
            fit: fit,
            errorBuilder: (_, _, _) => _networkOrFallback(),
          )
        : _networkOrFallback();

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }

  Widget _networkOrFallback() {
    if (artwork.imageUrl.isEmpty) return _fallback();
    final base = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final proxyUrl = base.isEmpty
        ? '/api/artworks/${artwork.id}/image'
        : '$base/api/artworks/${artwork.id}/image';
    final safeUrl = kIsWeb
        ? proxyUrl
        : (artwork.imageUrl.startsWith('http://')
              ? artwork.imageUrl.replaceFirst('http://', 'https://')
              : artwork.imageUrl);
    return Image.network(
      safeUrl,
      width: width,
      height: height,
      fit: fit,
      headers: kIsWeb
          ? null
          : const {
              'User-Agent':
                  'MusAI-MANN/1.0 (https://github.com/kappino/emad-musai-mvp)',
            },
      errorBuilder: (_, _, _) => _fallback(),
    );
  }

  Widget _fallback() {
    final isCompact = (width != null && width! < 56) ||
        (height != null && height! < 56);

    return Container(
      width: width,
      height: height,
      color: const Color(0xFFEAE3D7),
      alignment: Alignment.center,
      child: isCompact
          ? const Icon(
              Icons.museum_outlined,
              size: 18,
              color: Color(0xFF8C7A65),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.museum_outlined,
                  size: 32,
                  color: Color(0xFF8C7A65),
                ),
                const SizedBox(height: 4),
                Text(
                  artwork.code,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7A6A58),
                  ),
                ),
              ],
            ),
    );
  }
}

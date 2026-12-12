import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/artwork.dart';

/// Mostra la foto reale dell'opera del MANN (bundle locale istantaneo + fallback
/// di rete con User-Agent per eventuali nuove opere aggiunte dal curatore).
class ArtworkPhoto extends StatelessWidget {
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

  static const Set<String> _bundledCodes = {
    'MANN-6001',
    'MANN-6374',
    'MANN-6033',
    'MANN-6020',
    'MANN-6009',
    'MANN-6011',
    'MANN-6002',
    'MANN-9991',
    'MANN-10020',
    'MANN-9084',
    'MANN-5626',
    'MANN-27611',
    'UFF-8344',
    'UFF-878',
    'UFF-8360',
    'UFF-1618',
    'UFF-1594',
    'UFF-1456',
    'UFF-1447',
    'UFF-1437',
    'UFF-1351',
    'UFF-5312',
  };

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_bundledCodes.contains(artwork.code)) {
      child = Image.asset(
        'assets/images/artworks/${artwork.code}.jpg',
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else if (artwork.imageUrl.isNotEmpty) {
      child = Image.network(
        artwork.imageUrl,
        width: width,
        height: height,
        fit: fit,
        headers: kIsWeb
            ? null
            : const {
                'User-Agent': 'MusAI-MANN/1.0 (https://github.com/kappino/emad-musai-mvp)',
              },
        errorBuilder: (_, _, _) => _fallback(),
      );
    } else {
      child = _fallback();
    }

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }

  Widget _fallback() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFFEAE3D7),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.museum_outlined, size: 32, color: Color(0xFF8C7A65)),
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

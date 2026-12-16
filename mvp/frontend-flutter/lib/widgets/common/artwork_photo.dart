// Shared image presentation for artworks, including local-asset and remote fallbacks.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../config/app_config.dart';
import '../../models/artwork.dart';

/// Displays an artwork image using a predictable fallback chain:
/// bundled asset first, remote URL second, and a neutral placeholder last.
/// Keeping this policy in one widget makes image behaviour consistent across
/// catalogue cards, maps, curator tools and the tour player.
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

  @override
  Widget build(BuildContext context) {
    final child = Image.asset(
      'assets/images/artworks/${artwork.code}.jpg',
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => _networkOrFallback(),
    );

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

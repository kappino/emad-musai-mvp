/// Modulo: undefined
///
/// I componenti presentano dati già elaborati e inoltrano le interazioni tramite callback;
/// caricamento, autorizzazioni e regole applicative restano nella schermata proprietaria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';

/// Converte lo stato di disponibilità del dominio in un'etichetta compatta e riutilizzabile.
/// Utilizza questo widget invece di duplicare colori ed etichette nelle singole schermate.
class StatusBadge extends StatelessWidget {
  final Artwork? artwork;
  final String? status;
  final bool compact;

  const StatusBadge({
    super.key,
    this.artwork,
    this.status,
    this.compact = false,
  }) : assert(artwork != null || status != null);

  @override
  Widget build(BuildContext context) {
    final effectiveStatus = status ?? artwork!.status;
    final (
      Color bg,
      Color fg,
      IconData icon,
      String label,
    ) = switch (effectiveStatus) {
      'exhibited' => (
        const Color(0xFFD1FAE5),
        const Color(0xFF065F46),
        Icons.check_circle_outline,
        'Esposta',
      ),
      'on_loan' => (
        const Color(0xFFFEF3C7),
        const Color(0xFF92400E),
        Icons.flight_takeoff,
        'In prestito',
      ),
      _ => (
        const Color(0xFFFEE2E2),
        const Color(0xFF991B1B),
        Icons.build_outlined,
        'In restauro',
      ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: compact ? 0.94 : 1.0),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 11.5 : 13, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: compact ? 10 : 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

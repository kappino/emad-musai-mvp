import 'package:flutter/material.dart';

import '../models/artwork.dart';

class StatusBadge extends StatelessWidget {
  final Artwork artwork;

  const StatusBadge({super.key, required this.artwork});

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (artwork.status) {
      'exhibited' => (
        const Color(0xFFD1FAE5),
        const Color(0xFF065F46),
        Icons.check_circle_outline,
      ),
      'on_loan' => (
        const Color(0xFFFEF3C7),
        const Color(0xFF92400E),
        Icons.flight_takeoff,
      ),
      _ => (
        const Color(0xFFFEE2E2),
        const Color(0xFF991B1B),
        Icons.build_outlined,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            artwork.statusLabel,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

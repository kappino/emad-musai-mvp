/// Modulo: undefined
///
/// I componenti presentano dati già elaborati e inoltrano le interazioni tramite callback;
/// caricamento, autorizzazioni e regole applicative restano nella schermata proprietaria.


import 'package:flutter/material.dart';

import 'curator_dashboard_panels.dart';

/// Riepilogo della dashboard e selettore delle schede. La scheda attiva è gestita dal componente genitore.
/// In questo modo la composizione visiva resta riutilizzabile, mentre autorizzazioni e navigazione
/// tra schede rimangono in [CuratorDashboardScreen].
class CuratorDashboardOverview extends StatelessWidget {
  final bool showMuseumMismatch;
  final String museumLabel;
  final int exhibitedCount;
  final int totalArtworks;
  final int totalQuestions;
  final int tourCount;
  final int selectedTab;
  final ValueChanged<int> onTabSelected;

  const CuratorDashboardOverview({
    super.key,
    required this.showMuseumMismatch,
    required this.museumLabel,
    required this.exhibitedCount,
    required this.totalArtworks,
    required this.totalQuestions,
    required this.tourCount,
    required this.selectedTab,
    required this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        children: [
          if (showMuseumMismatch)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                'Account attivo per $museumLabel. Per gestire l\'altro museo effettua il logout e accedi con le relative credenziali.',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF78350F),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          CuratorDashboardKpiStrip(
            exhibitedCount: exhibitedCount,
            totalArtworks: totalArtworks,
            totalQuestions: totalQuestions,
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(
                  value: 0,
                  label: Text(
                    'Opere',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text(
                    'Percorsi ($tourCount)',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const ButtonSegment(
                  value: 2,
                  label: Text(
                    'Dubbi',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              selected: {selectedTab},
              onSelectionChanged: (selection) =>
                  onTabSelected(selection.first),
            ),
          ),
        ],
      ),
    );
  }
}

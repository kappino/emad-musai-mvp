/// Modulo: undefined
///
/// I componenti presentano dati già elaborati e inoltrano le interazioni tramite callback;
/// caricamento, autorizzazioni e regole applicative restano nella schermata proprietaria.


import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/artwork.dart';
import '../../theme/museum_theme.dart';

/// Bottom sheet Report Direzione Museale (KPI, lingue, registri, top opere, lacune schede + copia Markdown).
class CuratorReportSheet extends StatelessWidget {
  final CuratorReport report;
  final String museumLabel;

  const CuratorReportSheet({
    super.key,
    required this.report,
    required this.museumLabel,
  });

  // L'esportazione viene generata dallo stesso report immutabile mostrato a schermo,
  // così il Markdown copiato non può divergere dagli indicatori visualizzati.
  String _toMarkdown() {
    final b = StringBuffer()
      ..writeln('# Report Direzione — $museumLabel')
      ..writeln()
      ..writeln('- **Opere esposte:** ${report.exhibitedArtworks}/${report.totalArtworks} (${report.unavailableArtworks} in prestito/restauro)')
      ..writeln('- **Schede approfondite:** ${report.enrichedArtworks}/${report.totalArtworks}')
      ..writeln('- **Domande raccolte in sala:** ${report.totalQuestions}')
      ..writeln('- **Lacune schede rilevate:** ${report.totalGaps} (${report.gapRatePct}%)')
      ..writeln('- **Opere esposte senza domande:** ${report.unaskedExhibitedArtworks}');
    if (report.languagesBreakdown.isNotEmpty) {
      b.writeln(
        '- **Lingue visitatori:** ${report.languagesBreakdown.entries.map((e) => '${e.key.toUpperCase()} ${e.value}').join(' · ')}',
      );
    }
    if (report.topArtworks.isNotEmpty) {
      b.writeln('\n## Opere più interrogate');
      for (final a in report.topArtworks) {
        b.writeln('- **${a.title}** (${a.room}): ${a.questions} domande (${a.gaps} lacune)');
      }
    }
    if (report.topGaps.isNotEmpty) {
      b.writeln('\n## Lacune prioritarie da integrare');
      for (final g in report.topGaps) {
        b.writeln('- **${g.title}** [${g.lang.toUpperCase()}]: "${g.question}"');
      }
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isUffizi = report.museumId == 'uffizi';
    final accent = MuseumTheme.accentFor(isUffizi);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => Column(
        children: [
          const SizedBox(height: 10),
          MuseumTheme.sheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Report Direzione · $museumLabel',
                        style: MuseumTheme.serifTitle(size: 18),
                      ),
                      const Text(
                        'Analisi domande, lingue visitatori e lacune delle schede',
                        style: TextStyle(
                          fontSize: 12,
                          color: MuseumTheme.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _toMarkdown()));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Report copiato in Markdown negli appunti.',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copia'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                Row(
                  children: [
                    _MiniStat(
                      value: '${report.totalQuestions}',
                      label: 'Domande',
                      color: MuseumTheme.ink,
                    ),
                    const SizedBox(width: 8),
                    _MiniStat(
                      value: '${report.totalGaps}',
                      label: 'Lacune (${report.gapRatePct}%)',
                      color: const Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    _MiniStat(
                      value:
                          '${report.enrichedArtworks}/${report.totalArtworks}',
                      label: 'Schede ricche',
                      color: accent,
                    ),
                  ],
                ),
                if (report.languagesBreakdown.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('Lingue e registri', style: MuseumTheme.serifTitle(size: 15.5)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final e in report.languagesBreakdown.entries)
                        Chip(
                          label: Text(
                            '${e.key.toUpperCase()}: ${e.value}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          backgroundColor: const Color(0xFFF4F1EA),
                          side: const BorderSide(color: MuseumTheme.border),
                        ),
                      for (final e in report.tonesBreakdown.entries)
                        Chip(
                          label: Text(
                            '${e.key}: ${e.value}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: MuseumTheme.border),
                        ),
                    ],
                  ),
                ],
                if (report.topArtworks.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Top opere più interrogate',
                    style: MuseumTheme.serifTitle(size: 15.5),
                  ),
                  const SizedBox(height: 8),
                  for (final a in report.topArtworks)
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(11),
                      decoration: MuseumTheme.card(radius: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  a.room,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: MuseumTheme.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${a.questions} dom.${a.gaps > 0 ? ' · ${a.gaps} lac.' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: a.gaps > 0
                                  ? const Color(0xFFB45309)
                                  : accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (report.topGaps.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Lacune schede prioritarie',
                    style: MuseumTheme.serifTitle(size: 15.5),
                  ),
                  const SizedBox(height: 8),
                  for (final g in report.topGaps)
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${g.title} · ${g.room} [${g.lang.toUpperCase()}]',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '«${g.question}»',
                            style: const TextStyle(
                              fontSize: 13,
                              color: MuseumTheme.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Opere esposte senza ancora domande registrate: ${report.unaskedExhibitedArtworks}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: MuseumTheme.mutedInk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String value;
  final String label;
  final Color color;

  const _MiniStat({
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: MuseumTheme.card(radius: 12),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                color: MuseumTheme.mutedInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

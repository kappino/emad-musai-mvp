/// Modulo: undefined
///
/// I componenti presentano dati già elaborati e inoltrano le interazioni tramite callback;
/// caricamento, autorizzazioni e regole applicative restano nella schermata proprietaria.


import 'package:flutter/material.dart';

import '../../models/artwork.dart';

/// Elenco dei percorsi curati. Caricamento dei dati e cancellazione restano responsabilità della dashboard.
/// Aggiornamento e cancellazione sono callback: il pannello può così essere testato senza
/// dipendere direttamente da un repository o dal provider di autenticazione.
class CuratorToursPanel extends StatelessWidget {
  final List<CuratedTour> tours;
  final Future<void> Function() onRefresh;
  final ValueChanged<CuratedTour> onDelete;

  const CuratorToursPanel({
    super.key,
    required this.tours,
    required this.onRefresh,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: tours.isEmpty
          ? const Center(
              child: Text('Nessun percorso creato. Tocca "Crea percorso".'),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 96),
              itemCount: tours.length,
              itemBuilder: (context, i) {
                final tour = tours[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3F2EE),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      tour.category,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF52524E),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${tour.artworkIds.length} opere · ~${tour.estimatedMinutes} min',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF6E6E6A),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tour.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF141414),
                                ),
                              ),
                              if (tour.description.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  tour.description,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF6E6E6A),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Elimina percorso',
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: Color(0xFF8C8C87),
                          ),
                          onPressed: () => onDelete(tour),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Elenco dei dubbi dei visitatori. La schermata genitore fornisce le azioni di sintesi e aggiornamento.
class CuratorDoubtsPanel extends StatelessWidget {
  final List<ArtworkDoubts> doubts;
  final Future<void> Function() onRefresh;
  final ValueChanged<ArtworkDoubts> onSummarize;

  const CuratorDoubtsPanel({
    super.key,
    required this.doubts,
    required this.onRefresh,
    required this.onSummarize,
  });

  String _metaLine(ArtworkDoubts doubt) {
    final baseRoom = doubt.room.replaceAll(' (Open Data)', '');
    if (doubt.recentQuestions.isEmpty) return baseRoom;
    final languages = <String, int>{};
    var kidsCount = 0;
    for (final question in doubt.recentQuestions) {
      final code = question.language.toUpperCase();
      languages[code] = (languages[code] ?? 0) + 1;
      if (question.tone == 'kids') kidsCount++;
    }
    final languagePart = languages.entries
        .map((entry) => '${entry.key} ${entry.value}')
        .join(' · ');
    final kidsPart = kidsCount > 0 ? ' · Bambini $kidsCount' : '';
    return '$baseRoom\n$languagePart$kidsPart';
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
        itemCount: doubts.length,
        itemBuilder: (context, i) {
          final doubt = doubts[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ExpansionTile(
              shape: const Border(),
              title: Text(
                doubt.artworkTitle,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                _metaLine(doubt),
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF78716C),
                ),
              ),
              trailing: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (doubt.gapsCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Text(
                        '${doubt.gapsCount} ${doubt.gapsCount == 1 ? 'lacuna' : 'lacune'}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF9A3424).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${doubt.questionsCount} domande',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9A3424),
                      ),
                    ),
                  ),
                ],
              ),
              children: [
                if (doubt.recentQuestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('Nessuna domanda registrata finora.'),
                  )
                else ...[
                  for (final question in doubt.recentQuestions)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        backgroundColor: const Color(0xFFF3ECE0),
                        child: Text(
                          question.language.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1C1917),
                          ),
                        ),
                      ),
                      title: Text(
                        question.question,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        question.isGap
                            ? 'Tono: ${question.tone} · Lacuna scheda (da integrare)'
                            : 'Tono: ${question.tone}',
                        style: TextStyle(
                          fontSize: 11,
                          color: question.isGap
                              ? const Color(0xFFB45309)
                              : null,
                          fontWeight: question.isGap ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () => onSummarize(doubt),
                        icon: const Icon(Icons.summarize_outlined, size: 18),
                        label: const Text(
                          'Sintetizza dubbi e suggerisci aggiornamenti',
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/widgets/curator/curator_dashboard_activity_panels.dart';

CuratedTour _tour() => const CuratedTour(
  id: 7,
  title: 'Percorso Farnese',
  category: 'Collezione',
  description: 'Un itinerario nella Collezione Farnese.',
  estimatedMinutes: 25,
  artworkIds: [1, 2, 3],
);

ArtworkDoubts _doubts({bool withQuestion = false}) => ArtworkDoubts(
  artworkId: 12,
  artworkTitle: 'Ercole Farnese',
  room: 'Sala 11 (Open Data)',
  status: 'restoration',
  questionsCount: withQuestion ? 2 : 0,
  gapsCount: withQuestion ? 1 : 0,
  recentQuestions: withQuestion
      ? [
          VisitorQuestion(
            id: 1,
            artworkId: 12,
            question: 'Ercole è in restauro?',
            answer: 'La scheda segnala un restauro.',
            language: 'it',
            tone: 'kids',
            isGap: true,
            createdAt: DateTime.utc(2026, 12, 15),
          ),
          VisitorQuestion(
            id: 2,
            artworkId: 12,
            question: 'When will it return?',
            answer: 'La scheda non indica una data.',
            language: 'en',
            tone: 'standard',
            createdAt: DateTime.utc(2026, 12, 15),
          ),
        ]
      : const [],
);

void main() {
  group('CuratorToursPanel', () {
    testWidgets('renders its empty state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorToursPanel(
              tours: const [],
              onRefresh: () async {},
              onDelete: (_) {},
            ),
          ),
        ),
      );

      expect(
        find.text('Nessun percorso creato. Tocca "Crea percorso".'),
        findsOneWidget,
      );
    });

    testWidgets('renders tours and forwards deletion', (tester) async {
      CuratedTour? deleted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorToursPanel(
              tours: [_tour()],
              onRefresh: () async {},
              onDelete: (tour) => deleted = tour,
            ),
          ),
        ),
      );

      expect(find.text('Percorso Farnese'), findsOneWidget);
      expect(find.text('Collezione'), findsOneWidget);
      expect(find.text('3 opere · ~25 min'), findsOneWidget);
      expect(
        find.text('Un itinerario nella Collezione Farnese.'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Elimina percorso'));
      expect(deleted?.id, 7);
    });
  });

  group('CuratorDoubtsPanel', () {
    testWidgets('renders an empty list without creating doubt cards', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorDoubtsPanel(
              doubts: const [],
              onRefresh: () async {},
              onSummarize: (_) {},
            ),
          ),
        ),
      );

      expect(find.byType(ExpansionTile), findsNothing);
    });

    testWidgets('renders visitor questions and forwards synthesis', (
      tester,
    ) async {
      ArtworkDoubts? summarized;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorDoubtsPanel(
              doubts: [_doubts(withQuestion: true)],
              onRefresh: () async {},
              onSummarize: (doubt) => summarized = doubt,
            ),
          ),
        ),
      );

      expect(find.text('Ercole Farnese'), findsOneWidget);
      expect(find.textContaining('Sala 11'), findsOneWidget);
      expect(find.text('1 lacuna'), findsOneWidget);
      expect(find.text('2 domande'), findsOneWidget);

      await tester.tap(find.text('Ercole Farnese'));
      await tester.pumpAndSettle();
      expect(find.text('Ercole è in restauro?'), findsOneWidget);
      expect(find.text('When will it return?'), findsOneWidget);

      await tester.tap(
        find.text('Sintetizza dubbi e suggerisci aggiornamenti'),
      );
      expect(summarized?.artworkId, 12);
    });
  });
}

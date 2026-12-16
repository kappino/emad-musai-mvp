import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/services/voice_guide_service.dart';
import 'package:musai_app/widgets/tour_player/tour_player_panels.dart';
import 'package:musai_app/widgets/tour_player/tour_player_sheets.dart';

Artwork _artwork(
  int id,
  String title, {
  int floor = 0,
  String room = 'Sala 11',
  String status = 'exhibited',
}) => Artwork.fromJson({
  'id': id,
  'title': title,
  'artist': 'Artista di prova',
  'period': 'Età romana',
  'museum_id': 'mann',
  'floor': floor,
  'floor_label': 'Livello $floor',
  'room': room,
  'map_x': 0.6,
  'map_y': 0.7,
  'status': status,
  'status_note': status == 'exhibited' ? '' : 'Temporaneamente non esposta',
  'description': 'Descrizione di prova dell\'opera.',
  'updated_at': '2026-12-09T10:00:00Z',
});

GuideAnswer _answer() => const GuideAnswer(
  question: 'Perché è importante?',
  answer: 'Perché documenta una fase storica.',
  language: 'it',
  tone: 'standard',
  llmProvider: 'test',
  llmModel: 'test-model',
  latencyMs: 1,
);

void main() {
  group('TourPlayerArtworkView', () {
    testWidgets('shows the artwork-first presentation', (tester) async {
      final artwork = _artwork(1, 'Ercole Farnese');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TourPlayerArtworkView(artwork: artwork)),
        ),
      );

      expect(find.text('Ercole Farnese'), findsOneWidget);
      expect(find.text('Artista di prova · Età romana'), findsOneWidget);
    });
  });

  group('TourPlayerConversationView', () {
    testWidgets('renders narration, next stop and previous answers', (
      tester,
    ) async {
      final progress = ValueNotifier<double?>(null);
      final answer = _answer();
      final current = _artwork(1, 'Ercole Farnese');
      final next = _artwork(2, 'Toro Farnese', floor: 1, room: 'Sala 62');
      var nextTapped = false;
      GuideAnswer? spokenAnswer;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TourPlayerConversationView(
              artwork: current,
              nextArtwork: next,
              narration: 'Un racconto introduttivo.',
              isNarrating: false,
              isSpeaking: false,
              isAsking: false,
              answers: [answer],
              speakingAnswerId: null,
              speechProgress: progress,
              accent: Colors.blue,
              onGenerateNarration: () {},
              onOpenNext: () => nextTapped = true,
              onSpeakAnswer: (value) => spokenAnswer = value,
            ),
          ),
        ),
      );

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SpokenHighlightText &&
              widget.text == 'Un racconto introduttivo.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Prossima tappa: Toro Farnese'),
        findsOneWidget,
      );
      expect(find.text('Perché è importante?'), findsOneWidget);

      await tester.tap(find.textContaining('Prossima tappa: Toro Farnese'));
      expect(nextTapped, isTrue);

      await tester.tap(find.text('Ascolta'));
      expect(spokenAnswer, answer);

      progress.dispose();
    });

    testWidgets('shows a retry action when narration is not available', (
      tester,
    ) async {
      final progress = ValueNotifier<double?>(null);
      var retried = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TourPlayerConversationView(
              artwork: _artwork(1, 'Ercole Farnese'),
              nextArtwork: null,
              narration: null,
              isNarrating: false,
              isSpeaking: false,
              isAsking: false,
              answers: const [],
              speakingAnswerId: null,
              speechProgress: progress,
              accent: Colors.blue,
              onGenerateNarration: () => retried = true,
              onOpenNext: () {},
              onSpeakAnswer: (_) {},
            ),
          ),
        ),
      );

      await tester.tap(find.text('Genera racconto guidato AI'));
      expect(retried, isTrue);

      progress.dispose();
    });
  });

  group('TourPlayerQuickActions', () {
    testWidgets('forwards mode changes and contextual questions', (
      tester,
    ) async {
      var toggled = false;
      String? question;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TourPlayerQuickActions(
              showText: false,
              hooks: const ['Dettaglio più curioso?'],
              isAsking: false,
              onToggleText: () => toggled = true,
              onAsk: (value) => question = value,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Leggi testo'));
      await tester.tap(find.text('Dettaglio più curioso?'));

      expect(toggled, isTrue);
      expect(question, 'Dettaglio più curioso?');
    });
  });

  group('TourPlayerComposer', () {
    testWidgets('sends a question and forwards bottom navigation actions', (
      tester,
    ) async {
      final controller = TextEditingController();
      var sent = false;
      var openedStops = false;
      var openedMap = false;
      var advanced = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TourPlayerComposer(
                controller: controller,
                accent: Colors.blue,
                isListening: false,
                isAsking: false,
                currentStep: 1,
                totalSteps: 3,
                nextArtwork: _artwork(2, 'Toro Farnese'),
                isLastStep: false,
                onToggleDictation: () {},
                onSend: () => sent = true,
                onInputChanged: () => setState(() {}),
                onSubmit: (_) {},
                onOpenStops: () => openedStops = true,
                onOpenMap: () => openedMap = true,
                onAdvance: () => advanced = true,
              ),
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byType(TextField),
        'Qual è il dettaglio più interessante?',
      );
      await tester.pump();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Invia domanda'));
      await tester.tap(find.text('1/3'));
      await tester.tap(find.text('Mappa'));
      await tester.tap(find.text('Prossima'));

      expect(sent, isTrue);
      expect(openedStops, isTrue);
      expect(openedMap, isTrue);
      expect(advanced, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  });

  group('Tour player sheets', () {
    testWidgets('returns the selected stop index', (tester) async {
      final stops = [
        _artwork(1, 'Ercole Farnese'),
        _artwork(2, 'Toro Farnese'),
      ];
      int? selectedIndex;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showTourStopsSheet(
                  context: context,
                  tourTitle: 'Percorso di prova',
                  stops: stops,
                  activeIndex: 0,
                  onStopSelected: (index) => selectedIndex = index,
                ),
                child: const Text('Apri tappe'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Apri tappe'));
      await tester.pumpAndSettle();
      expect(find.text('Percorso di prova (2 tappe)'), findsOneWidget);
      await tester.tap(find.text('2. Toro Farnese'));
      await tester.pumpAndSettle();

      expect(selectedIndex, 1);
    });

    testWidgets('reports language and tone selections to the player', (
      tester,
    ) async {
      String? selectedLanguage;
      String? selectedTone;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showTourStyleSheet(
                  context: context,
                  language: 'it',
                  tone: 'standard',
                  onLanguageChanged: (value) => selectedLanguage = value,
                  onToneChanged: (value) => selectedTone = value,
                ),
                child: const Text('Apri stile'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Apri stile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.tap(find.text('Bambini'));

      expect(selectedLanguage, 'en');
      expect(selectedTone, 'kids');
    });
  });
}

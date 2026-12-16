import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/providers/visit_plan_provider.dart';
import 'package:musai_app/repositories/museum_repository.dart';
import 'package:musai_app/screens/route_map_screen.dart';
import 'package:musai_app/services/tour_planner.dart';
import 'package:provider/provider.dart';

Artwork artwork(
  int id,
  String title, {
  String museumId = 'mann',
  int floor = 0,
  String room = 'Sala 11',
  String status = 'exhibited',
  String updatedAt = '2026-12-09T10:00:00Z',
  double x = 0.6,
  double y = 0.7,
}) => Artwork.fromJson({
  'id': id,
  'title': title,
  'museum_id': museumId,
  'floor': floor,
  'room': room,
  'map_x': x,
  'map_y': y,
  'status': status,
  'updated_at': updatedAt,
});

class TestMuseumRepository implements MuseumRepository {
  List<Artwork> catalog;
  bool offline = false;

  TestMuseumRepository(this.catalog);

  @override
  Future<List<Artwork>> getArtworks({
    String museumId = 'mann',
    int? floor,
    String? query,
  }) async {
    if (offline) throw const RepositoryException('Offline');
    return catalog.where((artwork) => artwork.museumId == museumId).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'placement status distinguishes verified rooms from Open Data proposals',
    () {
      final verified = artwork(1, 'Opera verificata');
      final provisional = artwork(
        2,
        'Opera Open Data',
        room: 'Sala 2 · Collezione Farnese (Open Data)',
      );
      final noRoom = artwork(
        3,
        'Senza sala',
        room: 'Da posizionare (Open Data)',
      );
      final noPin = artwork(4, 'Senza pin', room: 'Sala 12', x: 0.5, y: 0.5);

      expect(verified.hasVerifiedRoom, isTrue);
      expect(verified.needsPlacement, isFalse);
      expect(provisional.hasVerifiedRoom, isFalse);
      expect(provisional.needsPlacement, isTrue);
      expect(noRoom.needsPlacement, isTrue);
      expect(noPin.needsPlacement, isTrue);
    },
  );

  test(
    'visit plan keeps official guide sequence and locks substitutions',
    () async {
      final plan = VisitPlanProvider();
      final unavailable = artwork(10, 'Opera ufficiale', status: 'on_loan');
      final replacement = artwork(20, 'Opera alternativa', x: 0.7);
      await plan.refreshCatalog(
        TestMuseumRepository([unavailable, replacement]),
      );

      plan.setFocusIds([10, 20, 10], officialGuide: true);
      expect(plan.focusOrder, [10, 20]);
      expect(plan.isOfficialGuide, isTrue);
      expect(plan.replaceUnavailableStop(10, 20), isFalse);
      expect(
        plan.focusOrder,
        [10, 20],
        reason: 'Una guida ufficiale non deve cambiare sequenza dopo una sostituzione rifiutata.',
      );

      plan.toggleFocus(30);
      expect(plan.isOfficialGuide, isFalse);
      expect(plan.focusOrder, [10, 20, 30]);
      plan.dispose();
    },
  );

  test(
    'official tour ID sequence wins over mixed floor and room catalog order',
    () {
      final catalog = [
        artwork(30, 'Tappa 3', floor: 2, room: 'Sala C'),
        artwork(10, 'Tappa 1', floor: 0, room: 'Sala A'),
        artwork(20, 'Tappa 2', floor: 1, room: 'Sala B'),
      ];

      final ordered = TourPlanner.resolveInSourceOrder(
        orderedIds: [10, 30, 20, 30, 999],
        catalog: catalog,
      );

      expect(ordered.map((item) => item.id).toList(), [10, 30, 20]);
      expect(ordered.map((item) => item.floor).toList(), [0, 2, 1]);
      expect(ordered.map((item) => item.room).toList(), [
        'Sala A',
        'Sala C',
        'Sala B',
      ]);
    },
  );

  test('official guide flag can only be set for MANN', () {
    final uffiziPlan = VisitPlanProvider(initialMuseumId: 'uffizi');

    uffiziPlan.setFocusIds([10, 20], officialGuide: true);

    expect(uffiziPlan.isOfficialGuide, isFalse);
    expect(uffiziPlan.focusOrder, [10, 20]);
    uffiziPlan.dispose();
  });

  test('official ordered tour never uses catalog order or coordinates', () {
    final catalog = [
      artwork(30, 'Tappa 3', floor: 2, x: 0.1),
      artwork(10, 'Tappa 1', floor: 0, x: 0.9),
      artwork(20, 'Tappa 2', floor: 1, x: 0.2),
    ];

    final result = TourPlanner.buildOrderedTour(
      allArtworks: catalog,
      orderedArtworkIds: [10, 20, 30],
      minutesBudget: null,
    );

    expect(result.stops.map((item) => item.id).toList(), [10, 20, 30]);
    expect(result.unavailableWarnings, isEmpty);
  });

  test(
    'official ordered tour retains unavailable stops in canonical order',
    () {
      final catalog = [
        artwork(30, 'Tappa 3'),
        artwork(10, 'Tappa 1'),
        artwork(20, 'Tappa 2', status: 'on_loan'),
      ];

      final result = TourPlanner.buildOrderedTour(
        allArtworks: catalog,
        orderedArtworkIds: [10, 20, 30],
        minutesBudget: null,
      );

      expect(result.stops.map((item) => item.id).toList(), [10, 20, 30]);
      expect(result.unavailableWarnings.map((item) => item.id).toList(), [20]);
    },
  );

  test('short official tour remains a contiguous source-ordered window', () {
    final catalog = [
      artwork(8, 'Tappa 8', floor: 0, room: 'Sala A'),
      artwork(2, 'Tappa 2', floor: 1, room: 'Sala B'),
      artwork(6, 'Tappa 6', floor: 2, room: 'Sala C'),
      artwork(1, 'Tappa 1', floor: 2, room: 'Sala C'),
      artwork(4, 'Tappa 4', floor: 2, room: 'Sala C'),
      artwork(3, 'Tappa 3', floor: 0, room: 'Sala A'),
      artwork(7, 'Tappa 7', floor: 1, room: 'Sala B'),
      artwork(5, 'Tappa 5', floor: 0, room: 'Sala A'),
    ];

    final result = TourPlanner.buildOrderedTour(
      allArtworks: catalog,
      orderedArtworkIds: [1, 2, 3, 4, 5, 6, 7, 8],
      minutesBudget: 30,
      mustIncludeIds: {7},
    );

    expect(result.stops.map((item) => item.id).toList(), [4, 5, 6, 7, 8]);
    expect(result.stops.map((item) => item.floor).toList(), [2, 0, 2, 1, 0]);
    expect(result.stops.map((item) => item.room).toList(), [
      'Sala C',
      'Sala A',
      'Sala C',
      'Sala B',
      'Sala A',
    ]);
  });

  test('prefers the same room and skips unmapped and ineligible artworks', () {
    final missing = artwork(1, 'Ercole', status: 'on_loan');
    final sameRoom = artwork(2, 'Scultura nella stessa sala', x: 0.7);
    final anotherRoom = artwork(
      3,
      'Scultura nella sala a fianco',
      room: 'Sala 12',
    );
    final catalog = [
      missing,
      sameRoom,
      anotherRoom,
      artwork(4, 'Scultura Open Data mappata', room: 'Sala 11 (Open Data)'),
      artwork(5, 'Dipinto di Firenze', museumId: 'uffizi'),
      artwork(6, 'Opera già vista'),
      artwork(7, 'Al piano di sopra', floor: 1),
      artwork(8, 'In restauro', status: 'restoration'),
    ];

    expect(
      TourPlanner.suggestReplacement(missing, catalog, excludedIds: {6})?.id,
      sameRoom.id,
    );
    expect(
      TourPlanner.suggestReplacement(missing, catalog, excludedIds: {2, 6})?.id,
      anotherRoom.id,
    );
    expect(
      TourPlanner.suggestReplacement(missing, catalog, excludedIds: {2, 3, 6}),
      isNull,
    );
    final tour = TourPlanner.buildCircularTour(
      allArtworks: catalog.where((art) => art.museumId == 'mann').toList(),
      minutesBudget: null,
    );
    expect(tour.stops.map((art) => art.id), contains(4));
  });

  testWidgets(
    'a curator change reaches an open map and the visitor can replan',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final original = artwork(1, 'Ercole');
      final replacement = artwork(2, 'Atlante', x: 0.8);
      final olderLoan = artwork(3, 'Caracalla', status: 'on_loan');
      final repo = TestMuseumRepository([olderLoan, original, replacement]);
      final plan = VisitPlanProvider()
        ..setFocusIds([olderLoan.id, original.id]);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<MuseumRepository>.value(value: repo),
            ChangeNotifierProvider<VisitPlanProvider>.value(value: plan),
          ],
          child: const MaterialApp(home: RouteMapScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Caracalla · In prestito'), findsOneWidget);

      repo.catalog = [
        olderLoan,
        artwork(
          1,
          'Ercole',
          status: 'on_loan',
          updatedAt: '2026-12-12T19:00:00Z',
        ),
        replacement,
      ];
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(find.text('Ercole · In prestito'), findsOneWidget);
      expect(find.text('Alternativa nella stessa sala'), findsOneWidget);

      await tester.tap(find.text('Sostituisci tappa'));
      await tester.pumpAndSettle();
      expect(plan.focusIds, {olderLoan.id, replacement.id});
      expect(find.text('Ercole · In prestito'), findsNothing);

      repo.offline = true;
      await tester.tap(find.byTooltip('Aggiorna disponibilità'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aggiornamento non riuscito'), findsOneWidget);
      expect(plan.focusIds, {olderLoan.id, replacement.id});

      await tester.pumpWidget(const SizedBox.shrink());
      plan.dispose();
    },
  );
  testWidgets(
    'official MANN guide keeps unavailable stops and hides replacement action',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final unavailable = artwork(10, 'Ercole Farnese', status: 'restoration');
      final alternative = artwork(20, 'Alternativa nella stessa sala');
      final repository = TestMuseumRepository([unavailable, alternative]);
      final plan = VisitPlanProvider()
        ..setFocusIds([unavailable.id], officialGuide: true);
      await plan.refreshCatalog(repository);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<MuseumRepository>.value(value: repository),
            ChangeNotifierProvider<VisitPlanProvider>.value(value: plan),
          ],
          child: const MaterialApp(home: RouteMapScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ercole Farnese · In restauro'), findsOneWidget);
      expect(
        find.text(
          'Suggerimento facoltativo: questa opera non sostituisce la tappa ufficiale.',
        ),
        findsOneWidget,
      );
      expect(find.text('Sostituisci tappa'), findsNothing);
      expect(
        plan.replaceUnavailableStop(unavailable.id, alternative.id),
        isFalse,
      );
      expect(plan.focusOrder, [unavailable.id]);

      await tester.pumpWidget(const SizedBox.shrink());
      plan.dispose();
    },
  );
}

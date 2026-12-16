import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/providers/visit_plan_provider.dart';
import 'package:musai_app/repositories/museum_repository.dart';
import 'package:musai_app/screens/route_map_screen.dart';
import 'package:musai_app/screens/tour_player_screen.dart';
import 'package:musai_app/widgets/route_map/route_map_widgets.dart';
import 'package:provider/provider.dart';

Artwork _artwork(
  int id,
  String title, {
  int floor = 0,
  String room = 'Sala 11',
  String status = 'exhibited',
  double x = 0.6,
  double y = 0.7,
}) => Artwork.fromJson({
  'id': id,
  'title': title,
  'museum_id': 'mann',
  'floor': floor,
  'room': room,
  'map_x': x,
  'map_y': y,
  'status': status,
  'updated_at': '2026-12-09T10:00:00Z',
});

class _TourMuseumRepository implements MuseumRepository {
  final List<Artwork> catalog;

  _TourMuseumRepository(this.catalog);

  @override
  Future<List<Artwork>> getArtworks({
    String museumId = 'mann',
    int? floor,
    String? query,
  }) async => catalog.where((art) => art.museumId == museumId).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('an ordered non-official plan preserves order and allows same-index replacement', () async {
    final unavailable = _artwork(
      20,
      'Tappa indisponibile',
      floor: 1,
      room: 'Sala 20',
      status: 'on_loan',
    );
    final second = _artwork(10, 'Seconda tappa', floor: 0, room: 'Sala 1');
    final replacement = _artwork(
      30,
      'Alternativa',
      floor: 1,
      room: 'Sala 20',
      x: 0.8,
    );
    final plan = VisitPlanProvider();
    await plan.refreshCatalog(
      _TourMuseumRepository([second, unavailable, replacement]),
    );

    plan.setFocusIds([20, 10], preserveSourceOrder: true);
    expect(plan.isOfficialGuide, isFalse);
    expect(plan.preserveSourceOrder, isTrue);
    expect(plan.replaceUnavailableStop(20, 30), isTrue);
    expect(plan.focusOrder, [30, 10]);
    expect(plan.preserveSourceOrder, isTrue);

    plan.setMuseum('uffizi');
    expect(plan.focusOrder, isEmpty);
    expect(plan.preserveSourceOrder, isFalse);
    plan.dispose();
  });

  testWidgets(
    'the route map and the player use the same structured tour sequence',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final orderedIds = [20, 10, 30];
      final first = _artwork(20, 'Tappa prima', floor: 2, room: 'Sala 30');
      final second = _artwork(
        10,
        'Tappa seconda',
        floor: 0,
        room: 'Sala 1',
        status: 'on_loan',
      );
      final third = _artwork(30, 'Tappa terza', floor: 1, room: 'Sala 15');
      final repository = _TourMuseumRepository([second, third, first]);
      final plan = VisitPlanProvider()
        ..setFocusIds(orderedIds, preserveSourceOrder: true);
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

      final mainScrollable = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      expect(mainScrollable, findsOneWidget);
      final mapSequence = <int>[];
      for (final title in ['Tappa prima', 'Tappa seconda', 'Tappa terza']) {
        final rowFinder = find.ancestor(
          of: find.text(title),
          matching: find.byType(RouteStopRow),
        );
        await tester.scrollUntilVisible(
          rowFinder,
          220,
          scrollable: mainScrollable,
        );
        await tester.pumpAndSettle();
        final row = tester.widget<RouteStopRow>(rowFinder);
        mapSequence.add(row.stop.artwork.id);
        if (title == 'Tappa seconda') {
          expect(row.stop.available, isFalse);
        }
      }
      expect(mapSequence, orderedIds);

      await tester.ensureVisible(find.text('Avvia guida passo-passo'));
      await tester.tap(find.text('Avvia guida passo-passo'));
      await tester.pumpAndSettle();

      final player = tester.widget<TourPlayerScreen>(
        find.byType(TourPlayerScreen),
      );
      expect(player.stops.map((art) => art.id).toList(), orderedIds);
      expect(player.stops[1].isExhibited, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      plan.dispose();
    },
  );

  test('a structured plan can contain more than twenty stops', () {
    final ids = List<int>.generate(25, (index) => index + 1);
    final plan = VisitPlanProvider()
      ..setFocusIds(ids, preserveSourceOrder: true);

    expect(plan.focusOrder, ids);
    expect(plan.preserveSourceOrder, isTrue);
    plan.dispose();
  });

  test('manual focus changes clear the structured ordering flag', () {
    final plan = VisitPlanProvider()
      ..setFocusIds([20, 10, 30], preserveSourceOrder: true);

    plan.toggleFocus(40);

    expect(plan.preserveSourceOrder, isFalse);
    expect(plan.isOfficialGuide, isFalse);
    plan.dispose();
  });
}

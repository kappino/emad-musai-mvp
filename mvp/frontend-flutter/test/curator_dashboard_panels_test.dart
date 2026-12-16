import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/widgets/curator/curator_dashboard_panels.dart';

Artwork _artwork({String room = 'Sala 1', String status = 'exhibited'}) =>
    Artwork(
      id: 1,
      museumId: 'mann',
      code: 'MANN-001',
      title: 'Ercole Farnese',
      artist: 'Glykon',
      period: '',
      floor: 0,
      floorLabel: 'Piano Terra',
      room: room,
      roomOrder: 1,
      mapX: 0.6,
      mapY: 0.7,
      status: status,
      statusNote: '',
      summary: '',
      description: '',
      imageUrl: '',
      updatedAt: DateTime.utc(2026),
    );

void main() {
  group('CuratorDashboardKpiStrip', () {
    testWidgets('renders dashboard totals without owning their state', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CuratorDashboardKpiStrip(
              exhibitedCount: 7,
              totalArtworks: 10,
              totalQuestions: 24,
            ),
          ),
        ),
      );

      expect(find.text('7/10'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('24'), findsOneWidget);
      expect(find.text('Esposte'), findsOneWidget);
      expect(find.text('Prestito / Rest.'), findsOneWidget);
      expect(find.text('Domande'), findsOneWidget);
    });
  });

  group('CuratorCatalogFilters', () {
    testWidgets('forwards search and filter changes to the parent', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      String query = '';
      String filter = 'all';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorCatalogFilters(
              searchController: controller,
              query: query,
              selectedFilter: filter,
              totalCount: 12,
              enrichmentCount: 3,
              unavailableCount: 2,
              unmappedCount: 4,
              onQueryChanged: (value) => query = value,
              onFilterChanged: (value) => filter = value,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Farnese');
      expect(query, 'Farnese');

      await tester.tap(find.text('Da arricchire (3)'));
      expect(filter, 'enrich');
    });

    testWidgets('clear action clears the controller and notifies the parent', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'Mosaico');
      addTearDown(controller.dispose);
      String query = 'Mosaico';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorCatalogFilters(
              searchController: controller,
              query: query,
              selectedFilter: 'all',
              totalCount: 1,
              enrichmentCount: 0,
              unavailableCount: 0,
              unmappedCount: 0,
              onQueryChanged: (value) => query = value,
              onFilterChanged: (_) {},
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.close));
      expect(controller.text, isEmpty);
      expect(query, isEmpty);
    });
  });

  group('CuratorArtworkCatalogCard', () {
    testWidgets('renders verified and proposed room labels and forwards taps', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorArtworkCatalogCard(
              artwork: _artwork(room: 'Sala proposta (Open Data)'),
              needsEnrichment: true,
              isUpdating: false,
              onTap: () => tapped = true,
              onStatusSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ercole Farnese'), findsOneWidget);
      expect(
        find.text('Piano Terra · Da verificare: Sala proposta'),
        findsOneWidget,
      );
      expect(find.text('Da arricchire'), findsOneWidget);

      await tester.tap(find.text('Ercole Farnese'));
      expect(tapped, isTrue);
    });

    testWidgets('forwards quick status selection', (tester) async {
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CuratorArtworkCatalogCard(
              artwork: _artwork(),
              needsEnrichment: false,
              isUpdating: false,
              onTap: () {},
              onStatusSelected: (value) => selected = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Cambia stato rapido'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Segna In prestito'));
      expect(selected, 'on_loan');
    });
  });
}

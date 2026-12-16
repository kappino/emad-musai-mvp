import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/widgets/catalog/catalog_cards.dart';
import 'package:musai_app/widgets/catalog/catalog_controls.dart';

void main() {
  group('CatalogSearchField', () {
    testWidgets('forwards query changes and clear action', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final queries = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CatalogSearchField(
              controller: controller,
              query: '',
              hintText: 'Cerca opere',
              horizontalPadding: 16,
              onChanged: queries.add,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Ercole');
      expect(queries, ['Ercole']);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CatalogSearchField(
              controller: controller,
              query: 'Ercole',
              hintText: 'Cerca opere',
              horizontalPadding: 16,
              onChanged: queries.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.close));
      expect(controller.text, isEmpty);
      expect(queries.last, isEmpty);
    });
  });

  group('CatalogFloorFilterStrip', () {
    testWidgets('renders selected floor and forwards selection', (
      tester,
    ) async {
      int? selectedFloor = 0;
      final options = <CatalogFloorOption>[
        (floor: null, label: 'Tutte (3)'),
        (floor: 0, label: 'Livello 0 (2)'),
        (floor: 1, label: 'Livello 1 (1)'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CatalogFloorFilterStrip(
              options: options,
              selectedFloor: selectedFloor,
              horizontalPadding: 16,
              onSelected: (floor) => selectedFloor = floor,
            ),
          ),
        ),
      );

      final tabs = tester
          .widgetList<FilterTab>(find.byType(FilterTab))
          .toList();
      expect(tabs.map((tab) => tab.selected), [false, true, false]);

      await tester.tap(find.text('Livello 1 (1)'));
      expect(selectedFloor, 1);
    });
  });
}

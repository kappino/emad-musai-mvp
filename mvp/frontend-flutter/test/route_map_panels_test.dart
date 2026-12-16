import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/models/map_landmarks.dart';
import 'package:musai_app/widgets/route_map/route_map_panels.dart';
import 'package:musai_app/widgets/route_map/route_map_pin.dart';

Artwork _artwork(int id, String title) => Artwork.fromJson({
  'id': id,
  'title': title,
  'museum_id': 'mann',
  'floor': 0,
  'room': 'Sala 11',
  'map_x': 0.6,
  'map_y': 0.7,
  'status': 'exhibited',
  'updated_at': '2026-12-09T10:00:00Z',
});

void main() {
  testWidgets('cluster pin uses injected visit state and forwards taps', (
    tester,
  ) async {
    final artwork = _artwork(3, 'Toro Farnese');
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              RouteArtworkClusterPin(
                cluster: [artwork],
                stopByArtId: const {},
                isVisited: (_) => true,
                selectedArtworkId: null,
                width: 100,
                height: 100,
                onTap: () => tapped = true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('✓'), findsOneWidget);
    await tester.tap(find.text('✓'));
    expect(tapped, isTrue);
  });

  group('RouteMapSearchPanel', () {
    testWidgets('forwards a selected result to the owning screen', (
      tester,
    ) async {
      final controller = TextEditingController();
      final artwork = _artwork(1, 'Ercole Farnese');
      Artwork? selectedArtwork;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RouteMapSearchPanel(
              controller: controller,
              query: 'ercole',
              results: [artwork],
              onQueryChanged: (_) {},
              onClear: () {},
              onArtworkSelected: (value) => selectedArtwork = value,
            ),
          ),
        ),
      );

      expect(find.text('Ercole Farnese'), findsOneWidget);
      await tester.tap(find.text('Ercole Farnese'));
      expect(selectedArtwork?.id, artwork.id);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  });

  group('RouteMapControls', () {
    testWidgets('emits the selected floor instead of owning floor state', (
      tester,
    ) async {
      int? selectedFloor;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RouteMapControls(
              isUffizi: false,
              activeFloor: 0,
              landmarks: mannLandmarks,
              currentStart: mannLandmarks.first,
              onFloorChanged: (value) => selectedFloor = value,
              onStartChanged: (_) {},
            ),
          ),
        ),
      );

      await tester.tap(find.text('Liv. 1 · Mosaici'));
      expect(selectedFloor, 1);
    });
  });

  group('FloorArtworkStrip', () {
    testWidgets('renders the active floor artworks and forwards selection', (
      tester,
    ) async {
      final artwork = _artwork(2, 'Ercole Farnese');
      Artwork? selectedArtwork;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FloorArtworkStrip(
              artworks: [artwork],
              selectedArtworkId: null,
              onArtworkSelected: (value) => selectedArtwork = value,
            ),
          ),
        ),
      );

      expect(find.text('Opere su questo piano (1)'), findsOneWidget);
      await tester.tap(find.text('Ercole Farnese'));
      expect(selectedArtwork?.id, artwork.id);
    });

    testWidgets(
      'renders no carousel when the active floor has no mapped works',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: FloorArtworkStrip(
                artworks: [],
                selectedArtworkId: null,
                onArtworkSelected: _ignoreArtwork,
              ),
            ),
          ),
        );

        expect(find.textContaining('Opere su questo piano'), findsNothing);
      },
    );
  });
}

void _ignoreArtwork(Artwork _) {}

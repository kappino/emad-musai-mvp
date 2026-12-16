import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/widgets/common/artwork_photo.dart';

Artwork _artwork(int id) => Artwork.fromJson({
  'id': id,
  'code': 'MANN-TEST-$id',
  'title': 'Opera $id',
  'museum_id': 'mann',
  'floor': 0,
  'room': 'Sala 11',
  'map_x': 0.5,
  'map_y': 0.5,
  'status': 'exhibited',
});

void main() {
  testWidgets('compact placeholders fit small artwork thumbnails', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              ArtworkPhoto(
                artwork: _artwork(1),
                width: 26,
                height: 26,
              ),
              ArtworkPhoto(
                artwork: _artwork(2),
                width: 42,
                height: 42,
              ),
              ArtworkPhoto(
                artwork: _artwork(3),
                width: 80,
                height: 80,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.museum_outlined), findsNWidgets(3));
    expect(find.text('MANN-TEST-3'), findsOneWidget);
  });
}

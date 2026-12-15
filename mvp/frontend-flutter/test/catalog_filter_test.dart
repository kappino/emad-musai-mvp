import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/utils/catalog_filter.dart';

Artwork _artwork({
  int id = 1,
  String museumId = 'mann',
  String title = 'Ercole Farnese',
  String artist = 'Glykon',
  String? code,
  int floor = 0,
  String room = 'Sala 11',
}) => Artwork(
  id: id,
  museumId: museumId,
  code: code ?? 'MANN-${id.toString().padLeft(3, '0')}',
  title: title,
  artist: artist,
  period: '',
  floor: floor,
  floorLabel: 'Piano Terra',
  room: room,
  roomOrder: 1,
  mapX: 0.6,
  mapY: 0.7,
  status: 'exhibited',
  statusNote: '',
  summary: '',
  description: '',
  imageUrl: '',
  updatedAt: DateTime.utc(2026, 12, 15),
);

void main() {
  final catalog = [
    _artwork(id: 1, title: 'Ercole Farnese', artist: 'Glykon', floor: 0),
    _artwork(
      id: 2,
      title: 'Mosaico di Alessandro',
      artist: 'Anonimo',
      floor: 2,
      room: 'Sala 60',
    ),
    _artwork(
      id: 3,
      title: 'Toro Farnese',
      artist: 'Apollonios',
      floor: 1,
      room: 'Sala 16',
    ),
    _artwork(
      id: 4,
      museumId: 'uffizi',
      title: 'Nascita di Venere',
      artist: 'Botticelli',
      code: 'UFFIZI-001',
      floor: 2,
      room: 'Sala A11',
    ),
  ];

  group('CatalogFilter.apply', () {
    test('scopes results to the active museum and preserves source order', () {
      final result = CatalogFilter.apply(
        artworks: catalog,
        museumId: 'mann',
      );

      expect(result.map((artwork) => artwork.id), [1, 2, 3]);
    });

    test('filters by floor without reordering items', () {
      final result = CatalogFilter.apply(
        artworks: catalog,
        museumId: 'mann',
        floor: 2,
      );

      expect(result.map((artwork) => artwork.id), [2]);
    });

    test('normalizes text and searches title, artist, room and code', () {
      expect(
        CatalogFilter.apply(
          artworks: catalog,
          museumId: 'mann',
          query: '  GLYKON ',
        ).map((artwork) => artwork.id),
        [1],
      );
      expect(
        CatalogFilter.apply(
          artworks: catalog,
          museumId: 'mann',
          query: 'sala 16',
        ).map((artwork) => artwork.id),
        [3],
      );
      expect(
        CatalogFilter.apply(
          artworks: catalog,
          museumId: 'mann',
          query: 'mann-001',
        ).map((artwork) => artwork.id),
        [1],
      );
      expect(
        CatalogFilter.apply(
          artworks: catalog,
          museumId: 'mann',
          query: 'MOSAICO DI ALESSANDRO',
        ).map((artwork) => artwork.id),
        [2],
      );
    });

    test('combines museum, floor and text criteria', () {
      final result = CatalogFilter.apply(
        artworks: catalog,
        museumId: 'mann',
        floor: 2,
        query: 'mosaico',
      );

      expect(result.map((artwork) => artwork.id), [2]);
    });

    test('returns an empty result when no item matches', () {
      expect(
        CatalogFilter.apply(
          artworks: catalog,
          museumId: 'uffizi',
          floor: 0,
          query: 'farnese',
        ),
        isEmpty,
      );
    });
  });
}

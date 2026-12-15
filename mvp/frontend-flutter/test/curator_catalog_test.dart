import 'package:flutter_test/flutter_test.dart';
import 'package:musai_app/models/artwork.dart';
import 'package:musai_app/utils/curator_catalog.dart';

Artwork _artwork({
  int id = 1,
  String title = 'Opera',
  String artist = 'Autore',
  String? code,
  String room = 'Sala 1',
  String? description,
  String status = 'exhibited',
  double mapX = 0.6,
  double mapY = 0.7,
}) => Artwork(
  id: id,
  museumId: 'mann',
  code: code ?? 'MANN-${id.toString().padLeft(3, '0')}',
  title: title,
  artist: artist,
  period: '',
  floor: 0,
  floorLabel: 'Piano Terra',
  room: room,
  roomOrder: 1,
  mapX: mapX,
  mapY: mapY,
  status: status,
  statusNote: '',
  summary: '',
  description: description ?? List.filled(150, 'D').join(),
  imageUrl: '',
  updatedAt: DateTime.utc(2026),
);

void main() {
  final artworks = [
    _artwork(id: 1, title: 'Ercole Farnese', artist: 'Glykon'),
    _artwork(
      id: 2,
      title: 'Mosaico',
      room: 'Sala proposta (Open Data)',
      description: 'Descrizione verificata e sufficientemente lunga.',
    ),
    _artwork(
      id: 3,
      title: 'Toro Farnese',
      status: 'on_loan',
      description: 'Descrizione breve',
    ),
    _artwork(
      id: 4,
      title: 'Affresco',
      room: 'Sala 4',
      mapX: 0.5,
      mapY: 0.5,
    ),
  ];

  group('CuratorCatalog.filter', () {
    test('all preserves the original catalog order', () {
      final result = CuratorCatalog.filter(
        artworks: artworks,
        filter: CuratorCatalog.all,
      );

      expect(result.map((artwork) => artwork.id), [1, 2, 3, 4]);
    });

    test('enrichment includes Open Data proposals and short descriptions', () {
      final result = CuratorCatalog.filter(
        artworks: artworks,
        filter: CuratorCatalog.enrich,
      );

      expect(result.map((artwork) => artwork.id), [2, 3]);
    });

    test('unavailable includes every non-exhibited status', () {
      final result = CuratorCatalog.filter(
        artworks: artworks,
        filter: CuratorCatalog.unavailable,
      );

      expect(result.map((artwork) => artwork.id), [3]);
    });

    test('unmapped uses the Artwork placement invariant, not coordinates alone', () {
      final result = CuratorCatalog.filter(
        artworks: artworks,
        filter: CuratorCatalog.unmapped,
      );

      // Open Data is not a verified room even when its coordinates are set.
      expect(result.map((artwork) => artwork.id), [2, 4]);
    });

    test('search matches title, room, code and artist case-insensitively', () {
      expect(
        CuratorCatalog.filter(
          artworks: artworks,
          filter: CuratorCatalog.all,
          query: '  GLYKON ',
        ).map((artwork) => artwork.id),
        [1],
      );
      expect(
        CuratorCatalog.filter(
          artworks: artworks,
          filter: CuratorCatalog.all,
          query: 'mann-001',
        ).map((artwork) => artwork.id),
        [1],
      );
    });

    test('combines search and selected filter', () {
      final result = CuratorCatalog.filter(
        artworks: artworks,
        filter: CuratorCatalog.unmapped,
        query: 'mosaico',
      );

      expect(result.map((artwork) => artwork.id), [2]);
    });
  });

  test('count shares the exact predicates used by the catalog filters', () {
    expect(
      CuratorCatalog.count(artworks: artworks, filter: CuratorCatalog.all),
      4,
    );
    expect(
      CuratorCatalog.count(artworks: artworks, filter: CuratorCatalog.enrich),
      2,
    );
    expect(
      CuratorCatalog.count(
        artworks: artworks,
        filter: CuratorCatalog.unavailable,
      ),
      1,
    );
    expect(
      CuratorCatalog.count(artworks: artworks, filter: CuratorCatalog.unmapped),
      2,
    );
  });
}

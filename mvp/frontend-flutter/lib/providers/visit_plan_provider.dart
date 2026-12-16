/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


import 'package:flutter/foundation.dart';

import '../models/artwork.dart';
import '../repositories/museum_repository.dart';

/// Stato condiviso del percorso Focus del visitatore (sincronizzato tra
/// Esplora, Mappa MANN e Dettaglio Opera).
class VisitPlanProvider extends ChangeNotifier {
  final Set<int> _focusIds = <int>{};
  final List<int> _focusOrder = <int>[];
  final Set<int> _visitedIds = <int>{};
  bool _isOfficialGuide = false;
  bool _preserveSourceOrder = false;
  List<Artwork> _allArtworks = const [];
  String _activeMuseumId;
  int _activeTab;
  int? _highlightedArtworkId;
  int _catalogRevision = 0;
  DateTime? _catalogSyncedAt;

  VisitPlanProvider({String initialMuseumId = 'mann', int initialTab = 0})
    : _activeMuseumId = initialMuseumId == 'uffizi' ? 'uffizi' : 'mann',
      _activeTab = initialTab.clamp(0, 2);

  Set<int> get focusIds => Set.unmodifiable(_focusIds);
  List<int> get focusOrder => List.unmodifiable(_focusOrder);
  bool get isOfficialGuide => _isOfficialGuide;
  bool get preserveSourceOrder => _preserveSourceOrder;
  Set<int> get visitedIds => Set.unmodifiable(_visitedIds);
  List<Artwork> get allArtworks => _allArtworks;
  DateTime? get catalogSyncedAt => _catalogSyncedAt;
  String get activeMuseumId => _activeMuseumId;
  bool get isUffizi => _activeMuseumId == 'uffizi';
  String get activeMuseumLabel =>
      isUffizi ? 'Uffizi · Firenze' : 'MANN · Napoli';
  int get activeTab => _activeTab;
  int? get highlightedArtworkId => _highlightedArtworkId;

  void setMuseum(String museumId) {
    if (_activeMuseumId == museumId) return;
    _activeMuseumId = museumId;
    _focusIds.clear();
    _focusOrder.clear();
    _isOfficialGuide = false;
    _preserveSourceOrder = false;
    _visitedIds.clear();
    _allArtworks = const [];
    _catalogSyncedAt = null;
    _catalogRevision++;
    _highlightedArtworkId = null;
    notifyListeners();
  }

  bool isInFocus(int id) => _focusIds.contains(id);
  bool isVisited(int id) => _visitedIds.contains(id);

  Future<void> refreshCatalog(MuseumRepository repository) async {
    final museumId = _activeMuseumId;
    final revision = ++_catalogRevision;
    try {
      final items = await repository.getArtworks(museumId: museumId);
      if (revision != _catalogRevision) return;
      _allArtworks = List.unmodifiable(items);
      _catalogSyncedAt = DateTime.now();
      notifyListeners();
    } catch (_) {
      if (revision == _catalogRevision) rethrow;
    }
  }

  void applyArtworkUpdate(Artwork saved) {
    if (saved.museumId != _activeMuseumId) return;
    _catalogRevision++;
    final updated =
        [
          for (final artwork in _allArtworks)
            if (artwork.id != saved.id) artwork,
          saved,
        ]..sort((a, b) {
          final byFloor = a.floor.compareTo(b.floor);
          if (byFloor != 0) return byFloor;
          final byRoom = a.roomOrder.compareTo(b.roomOrder);
          return byRoom != 0 ? byRoom : a.id.compareTo(b.id);
        });
    _allArtworks = List.unmodifiable(updated);
    notifyListeners();
  }

  bool replaceUnavailableStop(int previousId, int replacementId) {
    final previous = _allArtworks
        .where((art) => art.id == previousId)
        .firstOrNull;
    final replacement = _allArtworks
        .where((art) => art.id == replacementId)
        .firstOrNull;
    if (_isOfficialGuide ||
        previous == null ||
        previous.isExhibited ||
        !isInFocus(previousId) ||
        isVisited(previousId) ||
        replacement == null ||
        !replacement.canSuggestAsReplacement ||
        replacement.museumId != previous.museumId ||
        replacement.floor != previous.floor ||
        isInFocus(replacementId) ||
        isVisited(replacementId)) {
      return false;
    }
    final orderIndex = _focusOrder.indexOf(previousId);
    _focusIds
      ..remove(previousId)
      ..add(replacementId);
    if (orderIndex >= 0) {
      _focusOrder[orderIndex] = replacementId;
    } else {
      _focusOrder.add(replacementId);
    }
    _isOfficialGuide = false;
    focusOnMap(replacement);
    return true;
  }

  @override
  void dispose() {
    _catalogRevision++;
    super.dispose();
  }

  void setTab(int index) {
    if (_activeTab == index) return;
    _activeTab = index;
    notifyListeners();
  }

  void toggleFocus(int id) {
    if (_focusIds.remove(id)) {
      _focusOrder.remove(id);
    } else {
      _focusIds.add(id);
      _focusOrder.add(id);
    }
    _isOfficialGuide = false;
    _preserveSourceOrder = false;
    notifyListeners();
  }

  void toggleVisited(int id) {
    if (!_visitedIds.remove(id)) {
      _visitedIds.add(id);
    }
    notifyListeners();
  }

  void applyMasterpiecesPreset() {
    // Capolavori iconici del MANN (include un'opera in prestito per mostrare l'avviso aggiornato in tempo reale).
    const presetCodes = {
      'MANN-6001', // Ercole Farnese
      'MANN-6033', // Busto di Caracalla (in prestito -> alert!)
      'MANN-6002', // Toro Farnese
      'MANN-10020', // Mosaico di Alessandro
      'MANN-9991', // Cave Canem
    };
    _focusIds.clear();
    _focusOrder.clear();
    _isOfficialGuide = false;
    _preserveSourceOrder = false;
    for (final art in _allArtworks) {
      if (presetCodes.contains(art.code)) {
        _focusIds.add(art.id);
        _focusOrder.add(art.id);
      }
    }
    if (_focusIds.isEmpty) {
      final fallbackIds = _allArtworks.take(4).map((a) => a.id);
      _focusIds.addAll(fallbackIds);
      _focusOrder.addAll(fallbackIds);
    }
    notifyListeners();
  }

  void setFocusIds(
    Iterable<int> ids, {
    bool officialGuide = false,
    bool preserveSourceOrder = true,
  }) {
    _focusIds.clear();
    _focusOrder.clear();
    final seen = <int>{};
    for (final id in ids) {
      if (seen.add(id)) {
        _focusIds.add(id);
        _focusOrder.add(id);
      }
    }
    _isOfficialGuide = officialGuide && _activeMuseumId == 'mann';
    _preserveSourceOrder = _isOfficialGuide || preserveSourceOrder;
    notifyListeners();
  }

  void clearFocus() {
    _focusIds.clear();
    _focusOrder.clear();
    _isOfficialGuide = false;
    _preserveSourceOrder = false;
    _visitedIds.clear();
    notifyListeners();
  }

  void focusOnMap(Artwork art) {
    _highlightedArtworkId = art.id;
    _activeTab = 1;
    notifyListeners();
  }

  void clearHighlight() {
    _highlightedArtworkId = null;
  }
}

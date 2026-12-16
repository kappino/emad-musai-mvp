/// Modulo: undefined
///
/// Separazione delle responsabilità: la UI consuma modelli e servizi condivisi;
/// le regole di dominio e le chiamate al backend restano nei rispettivi livelli.


import 'package:flutter/foundation.dart';

import '../repositories/museum_repository.dart';

class CuratorAuthProvider extends ChangeNotifier {
  final MuseumRepository _repo;
  String? _email;
  String? _museumId;

  CuratorAuthProvider(this._repo);

  String? get email => _email;
  String? get museumId => _museumId;
  bool get isLoggedIn => _email != null;
  bool get isUffiziCurator => _museumId == 'uffizi';
  String get museumLabel =>
      isUffiziCurator ? 'Galleria degli Uffizi' : 'MANN Napoli';

  Future<void> restore() async {
    _email = await _repo.restoreCuratorEmail();
    _museumId = _email != null ? (_repo.curatorMuseumId ?? 'mann') : null;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    _email = await _repo.loginCurator(email, password);
    _museumId = _repo.curatorMuseumId ?? 'mann';
    notifyListeners();
  }

  Future<void> logout() async {
    await _repo.logoutCurator();
    _email = null;
    _museumId = null;
    notifyListeners();
  }
}

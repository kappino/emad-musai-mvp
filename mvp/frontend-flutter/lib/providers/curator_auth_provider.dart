import 'package:flutter/foundation.dart';

import '../repositories/museum_repository.dart';

class CuratorAuthProvider extends ChangeNotifier {
  final MuseumRepository _repo;
  String? _email;

  CuratorAuthProvider(this._repo);

  String? get email => _email;
  bool get isLoggedIn => _email != null;

  Future<void> restore() async {
    _email = await _repo.restoreCuratorEmail();
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    _email = await _repo.loginCurator(email, password);
    notifyListeners();
  }

  Future<void> logout() async {
    await _repo.logoutCurator();
    _email = null;
    notifyListeners();
  }
}

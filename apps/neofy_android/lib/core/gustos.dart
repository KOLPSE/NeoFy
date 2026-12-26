import 'package:flutter/foundation.dart';

import 'web_api.dart';

/// «Me gusta» de canciones, albumes y artistas. Solo consulta lo que se mira.
class GustosStore extends ChangeNotifier {
  GustosStore(this.api);
  final WebApi api;
  final Map<String, bool> _guardado = {};
  final Set<String> _pidiendo = {};

  bool? guardado(String uri) => _guardado[uri];

  Future<void> consultar(String uri) async {
    if (uri.isEmpty || _guardado.containsKey(uri) || !_pidiendo.add(uri)) return;
    try {
      _guardado[uri] = await api.estaGuardado(uri);
      if (_guardado.length > 500) _guardado.remove(_guardado.keys.first);
      notifyListeners();
    } catch (_) {
      // Sin dato: el corazon queda vacio y se puede pulsar igual.
    } finally {
      _pidiendo.remove(uri);
    }
  }

  /// Cambia al momento y deshace si Spotify lo rechaza.
  Future<void> alternar(String uri) async {
    final antes = _guardado[uri] ?? false;
    _guardado[uri] = !antes;
    notifyListeners();
    try {
      await api.guardar(uri, !antes);
    } catch (_) {
      _guardado[uri] = antes;
      notifyListeners();
      rethrow;
    }
  }

  void limpiar() {
    _guardado.clear();
    notifyListeners();
  }
}

import 'package:flutter/foundation.dart';

import 'web_api.dart';

/// Lista paginada independiente de la vista: conserva lo cargado al cambiar de
/// pestaña y pide la pagina siguiente solo cuando hace falta.
class Paginador extends ChangeNotifier {
  Paginador(this._pedir);
  final Future<Pagina> Function(int desde) _pedir;

  final List<Item> items = [];
  bool cargando = false;
  bool hayMas = true;
  Object? error;
  int? total;
  int _desde = 0;
  int _generacion = 0;
  bool _vivo = true;

  Future<void> mas() async {
    if (cargando || !hayMas || error != null) return;
    final gen = _generacion;
    cargando = true;
    _avisar();
    try {
      final p = await _pedir(_desde);
      if (gen != _generacion) return;
      // El desplazamiento cuenta lo que devolvio la API, no lo que se pinta:
      // hay entradas nulas o no disponibles.
      _desde += p.crudos;
      items.addAll(p.items);
      total = p.total;
      hayMas = p.siguiente && p.crudos > 0;
    } catch (e) {
      if (gen == _generacion) error = e;
    } finally {
      if (gen == _generacion) {
        cargando = false;
        _avisar();
      }
    }
  }

  /// Todas las paginas, para ordenar o filtrar la lista entera.
  Future<void> todo() async {
    final gen = _generacion;
    while (hayMas && error == null && _vivo && gen == _generacion) {
      if (cargando) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      } else {
        await mas();
      }
    }
  }

  void quitar(Item item) {
    if (!items.remove(item)) return;
    // La posicion de lo que queda por pedir retrocede con la fila quitada.
    if (_desde > 0) _desde--;
    if (total != null) total = total! - 1;
    _avisar();
  }

  Future<void> reintentar() {
    error = null;
    return mas();
  }

  Future<void> recargar() {
    limpiar();
    return mas();
  }

  void limpiar() {
    _generacion++;
    items.clear();
    _desde = 0;
    hayMas = true;
    cargando = false;
    error = null;
    total = null;
    _avisar();
  }

  void _avisar() {
    if (_vivo) notifyListeners();
  }

  @override
  void dispose() {
    _vivo = false;
    super.dispose();
  }
}

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'models.dart';

/// Aviso de las filas de canciones al modo sin Premium: el ratón está encima
/// ([visible] falso) o la fila acaba de aparecer ([visible] verdadero). `null`
/// cuando no hay nada que preparar, como en Premium.
void Function(Track pista, {bool visible})? prepararPista;

/// Tareas de precarga con prioridad a la última pedida: al pasar el ratón por
/// una lista larga importa la fila actual, no las que se han quedado atrás.
class ColaDePrecarga {
  ColaDePrecarga({this.simultaneas = 3, this.maximo = 12});

  final int simultaneas;
  final int maximo;
  final List<({String id, Future<void> Function() tarea})> _pendientes = [];
  final Set<String> _activas = {};

  void pedir(String id, Future<void> Function() tarea) {
    if (_activas.contains(id)) return;
    _pendientes.removeWhere((t) => t.id == id);
    _pendientes.add((id: id, tarea: tarea));
    if (_pendientes.length > maximo) _pendientes.removeAt(0);
    _seguir();
  }

  void _seguir() {
    while (_activas.length < simultaneas && _pendientes.isNotEmpty) {
      final siguiente = _pendientes.removeLast();
      _activas.add(siguiente.id);
      unawaited(
        siguiente.tarea().catchError((_) {}).whenComplete(() {
          _activas.remove(siguiente.id);
          _seguir();
        }),
      );
    }
  }
}

/// Tiempos de arranque del modo sin Premium, para saber por qué vía va cada
/// canción. No guarda títulos, identificadores ni datos de la cuenta.
class RegistroDeArranque {
  RegistroDeArranque([this._archivo]);

  static const int _maximo = 64 * 1024;

  final File? _archivo;
  Future<void> _turno = Future.value();

  void anotar(String linea) {
    final ahora = DateTime.now().toIso8601String().substring(0, 19);
    _turno = _turno.then((_) async {
      try {
        final f = _archivo ?? File(p.join(cacheDir().path, 'audio_free.log'));
        if (await f.exists() && await f.length() > _maximo) await f.delete();
        await f.writeAsString('$ahora $linea\n', mode: FileMode.append);
      } catch (_) {
        // Es solo diagnóstico.
      }
    });
  }
}

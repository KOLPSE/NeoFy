import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Nombre de archivo para una clave o una direccion cualquiera.
String huella(String s) => sha1.convert(utf8.encode(s)).toString();

/// Lo ultimo que se vio de cada lista, para pintarlo al momento la proxima vez
/// mientras llega lo nuevo. Va en la cache del movil: perderlo no pierde nada.
class Despensa {
  Despensa(this.carpeta);
  final Directory carpeta;

  static const _tope = 80;
  int _generacion = 0;
  bool _recortada = false;

  File _de(String clave) => File(p.join(carpeta.path, '${huella(clave)}.json'));

  Future<Map<String, dynamic>?> leer(String clave) async {
    try {
      return jsonDecode(await _de(clave).readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> poner(String clave, Map<String, dynamic> valor) async {
    final gen = _generacion;
    try {
      await carpeta.create(recursive: true);
      final f = _de(clave);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(valor));
      if (gen != _generacion) {
        await tmp.delete(); // se cerro la sesion: no es de esta cuenta
        return;
      }
      await tmp.rename(f.path);
      if (!_recortada) {
        _recortada = true;
        await _recortar();
      }
    } on FileSystemException {
      // Sin espacio: se seguira pidiendo a Spotify.
    }
  }

  Future<void> quitar(String clave) async {
    try {
      await _de(clave).delete();
    } on FileSystemException {
      // No estaba.
    }
  }

  Future<void> vaciar() async {
    _generacion++;
    try {
      await carpeta.delete(recursive: true);
    } on FileSystemException {
      // No existia.
    }
  }

  Future<void> _recortar() => recortarCarpeta(carpeta, archivos: _tope);
}

/// Borra lo mas antiguo de [carpeta] hasta bajar de los topes.
Future<void> recortarCarpeta(Directory carpeta, {int? archivos, int? bytes}) async {
  try {
    final todos = <(File, FileStat)>[
      await for (final e in carpeta.list())
        if (e is File) (e, await e.stat()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var ocupa = 0;
    for (final (i, (f, s)) in todos.indexed) {
      ocupa += s.size;
      if ((archivos != null && i >= archivos) || (bytes != null && ocupa > bytes)) await f.delete();
    }
  } on FileSystemException {
    // Otra limpieza se adelanto.
  }
}

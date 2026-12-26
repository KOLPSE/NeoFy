import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Textos cifrados con una clave que no sale del móvil (AndroidKeyStore).
class Boveda {
  Boveda(this.carpeta, {MethodChannel? canal}) : _m = canal ?? const MethodChannel('neofy/engine');

  final String carpeta;
  final MethodChannel _m;

  File _archivo(String nombre) => File(p.join(carpeta, '$nombre.cif'));

  Future<String?> leer(String nombre) async {
    try {
      final f = _archivo(nombre);
      if (!await f.exists()) return null;
      return await _m.invokeMethod<String>('descifrar', {'texto': await f.readAsString()});
    } catch (_) {
      return null;
    }
  }

  Future<void> guardar(String nombre, String texto) async {
    final cifrado = await _m.invokeMethod<String>('cifrar', {'texto': texto});
    if (cifrado == null) throw const FileSystemException('Este móvil no permite guardar la cuenta cifrada');
    final f = _archivo(nombre);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(cifrado, flush: true);
    await tmp.rename(f.path);
  }

  Future<void> borrar(String nombre) async {
    final f = _archivo(nombre);
    if (await f.exists()) await f.delete();
  }
}

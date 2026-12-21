import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'canal.dart';
import 'web_api.dart';

/// Escritura atomica de JSON en el directorio privado de la app.
Future<void> escribirJson(File f, Object datos) async {
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(jsonEncode(datos), flush: true);
  await tmp.rename(f.path);
}

/// Carpetas locales: agrupan referencias a playlists. Pertenecen al perfil
/// local y funcionan sin red. Mismo modelo que `CarpetasStore` de Desktop
/// (carpeta -> lista de referencias), con almacenamiento privado de Android.
class Carpeta {
  Carpeta(this.id, this.nombre, [List<Item>? items]) : items = items ?? [];
  final String id;
  String nombre;
  final List<Item> items;

  Map<String, dynamic> toJson() => {
    'id': id,
    'nombre': nombre,
    'items': items.map((i) => i.toJson()).toList(),
  };
}

class CarpetasStore extends ChangeNotifier {
  CarpetasStore(this._archivo);
  final File _archivo;
  final List<Carpeta> carpetas = [];

  static Future<CarpetasStore> abrir(String dir) async {
    final s = CarpetasStore(File(p.join(dir, 'carpetas.json')));
    await s._cargar();
    return s;
  }

  Future<void> _cargar() async {
    if (!await _archivo.exists()) return;
    try {
      final j = jsonDecode(await _archivo.readAsString()) as List<dynamic>;
      for (final c in j.cast<Map<String, dynamic>>()) {
        carpetas.add(
          Carpeta(
            c['id'] as String,
            c['nombre'] as String,
            (c['items'] as List<dynamic>)
                .map((i) => Item.desdeJson(i as Map<String, dynamic>))
                .toList(),
          ),
        );
      }
    } catch (_) {
      // Fichero danado: se parte de cero sin perder el original.
      await _archivo.rename('${_archivo.path}.danado');
    }
  }

  Future<void> _guardar() async {
    await escribirJson(_archivo, carpetas.map((c) => c.toJson()).toList());
    notifyListeners();
  }

  Future<Carpeta> crear(String nombre) async {
    final c = Carpeta(DateTime.now().microsecondsSinceEpoch.toString(), nombre.trim());
    carpetas.add(c);
    await _guardar();
    return c;
  }

  Future<void> renombrar(Carpeta c, String nombre) async {
    c.nombre = nombre.trim();
    await _guardar();
  }

  Future<void> borrar(Carpeta c) async {
    carpetas.remove(c);
    await _guardar();
  }

  /// Sin duplicados: una referencia por URI y carpeta.
  Future<bool> agregar(Carpeta c, Item item) async {
    if (c.items.any((i) => i.uri == item.uri)) return false;
    c.items.add(item);
    await _guardar();
    return true;
  }

  Future<void> quitar(Carpeta c, Item item) async {
    c.items.removeWhere((i) => i.uri == item.uri);
    await _guardar();
  }
}

/// Modo rendimiento, como en escritorio: sin color ambiental, sombras ni
/// animaciones continuas, y con la cache de imagenes al minimo.
final ValueNotifier<bool> modoRendimiento = ValueNotifier(false);

class Ajustes extends ChangeNotifier {
  Ajustes(this._archivo, this.canal);
  final File _archivo;
  CanalActualizacion canal;
  ThemeMode brillo = ThemeMode.dark;

  static Future<Ajustes> abrir(String dir, CanalActualizacion porDefecto) async {
    final f = File(p.join(dir, 'ajustes.json'));
    final a = Ajustes(f, porDefecto);
    try {
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        a.canal = CanalActualizacion.desdeValor(j['canal'] as String?);
        a.brillo = ThemeMode.values.asNameMap()[j['brillo']] ?? ThemeMode.dark;
        modoRendimiento.value = j['rendimiento'] == true;
      }
    } catch (_) {}
    return a;
  }

  Future<void> fijarCanal(CanalActualizacion c) async {
    canal = c;
    await _guardar();
  }

  Future<void> fijarBrillo(ThemeMode m) async {
    brillo = m;
    await _guardar();
  }

  Future<void> fijarRendimiento(bool activo) async {
    modoRendimiento.value = activo;
    await _guardar();
  }

  Future<void> _guardar() async {
    notifyListeners();
    await escribirJson(_archivo, {
      'canal': canal.name,
      'brillo': brillo.name,
      'rendimiento': modoRendimiento.value,
    });
  }
}

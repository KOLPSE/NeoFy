import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'canal.dart';
import 'idioma.dart';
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

/// Diseño y color de acento, los mismos que ofrece escritorio.
typedef Aspecto = ({bool clasico, String acento});
final ValueNotifier<Aspecto> aspecto = ValueNotifier((clasico: false, acento: ''));

/// `kAcentosDeInterfaz` de escritorio. Vacio = el verde de cada diseño.
const kAcentos = {
  '': 'Verde NeoFy',
  '#3D91F4': 'Azul',
  '#8D67AB': 'Morado',
  '#E8115B': 'Rosa',
  '#F59B23': 'Naranja',
  '#E22134': 'Rojo',
  '#1DB9A7': 'Turquesa',
};

const kCalidades = {96: 'Baja', 160: 'Normal', 320: 'Alta'};
const kTamanosCacheMb = [128, 256, 512, 1024, 2048];
enum OrdenBiblioteca { recientes, alfabetico }

class Ajustes extends ChangeNotifier {
  Ajustes(this._archivo, this.canal);
  final File _archivo;
  CanalActualizacion canal;
  ThemeMode brillo = ThemeMode.dark;

  /// Vacio = el del movil.
  String idiomaElegido = '';
  int calidad = 160;
  int cacheMb = 256;

  /// Tipo de la cuenta de Spotify la última vez: `premium`, `free`…
  String? cuenta;

  void recordarCuenta(String? tipo) {
    if (tipo == cuenta) return;
    cuenta = tipo;
    unawaited(_guardar());
  }

  static String _modo(Object? valor) => switch (valor) {
    'crossfade' || 'automix' => 'crossfade',
    _ => 'desactivado',
  };

  String transicion = 'desactivado';
  int segundosTransicion = 5;
  OrdenBiblioteca orden = OrdenBiblioteca.recientes;
  List<String> fijados = [];

  /// Velocidad de los episodios que suenan desde YouTube.
  double velocidad = 1;
  bool borrarEscuchados = false;
  List<String> busquedas = [];

  /// Adelanto o retraso de la letra por cancion, en milisegundos.
  Map<String, int> desfases = {};

  static Future<Ajustes> abrir(String dir, CanalActualizacion porDefecto) async {
    final f = File(p.join(dir, 'ajustes.json'));
    final a = Ajustes(f, porDefecto);
    try {
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        a.canal = CanalActualizacion.desdeValor(j['canal'] as String?);
        a.brillo = ThemeMode.values.asNameMap()[j['brillo']] ?? ThemeMode.dark;
        modoRendimiento.value = j['rendimiento'] == true;
        aspecto.value = (
          clasico: j['clasico'] == true,
          acento: kAcentos.containsKey(j['acento']) ? j['acento'] as String : '',
        );
        a.idiomaElegido = kIdiomas.containsKey(j['idioma']) ? j['idioma'] as String : '';
        a.cuenta = j['cuenta'] as String?;
        if (kCalidades.containsKey(j['calidad'])) a.calidad = j['calidad'] as int;
        if (kTamanosCacheMb.contains(j['cacheMb'])) a.cacheMb = j['cacheMb'] as int;
        a.transicion = _modo(j['transicion']);
        a.segundosTransicion = ((j['segundos'] as num?)?.toInt() ?? 5).clamp(1, 12);
        a.orden = OrdenBiblioteca.values.asNameMap()[j['orden']] ?? OrdenBiblioteca.recientes;
        a.velocidad = ((j['velocidad'] as num?)?.toDouble() ?? 1).clamp(0.8, 2.0);
        a.borrarEscuchados = j['borrarEscuchados'] == true;
        a.fijados = [...?(j['fijados'] as List?)?.whereType<String>()];
        a.busquedas = [...?(j['busquedas'] as List?)?.whereType<String>()];
        a.desfases = {
          for (final MapEntry(:key, :value) in ((j['desfases'] as Map?) ?? const {}).entries)
            if (value is int) '$key': value,
        };
        // El motor también lee un archivo propio antes de abrir Ajustes.
        if (j['transicion'] == 'automix') {
          await a.fijarTransicion(a.transicion, a.segundosTransicion);
        }
      }
    } catch (_) {}
    idioma.value = idiomaEfectivo(a.idiomaElegido);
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

  Future<void> fijarIdioma(String codigo) async {
    idiomaElegido = codigo;
    idioma.value = idiomaEfectivo(codigo);
    await _guardar();
  }

  Future<void> fijarAspecto({bool? clasico, String? acento}) async {
    aspecto.value = (clasico: clasico ?? aspecto.value.clasico, acento: acento ?? aspecto.value.acento);
    await _guardar();
  }

  /// El motor lee la calidad y la cache al abrir la sesion.
  Future<void> fijarAudio({int? calidad, int? cacheMb}) async {
    this.calidad = calidad ?? this.calidad;
    this.cacheMb = cacheMb ?? this.cacheMb;
    await escribirJson(File(p.join(_archivo.parent.path, 'motor.json')), {
      'bitrate': this.calidad,
      'cacheMb': this.cacheMb,
    });
    await _guardar();
  }

  /// El motor vuelve a leer este archivo mientras suena: se aplica al momento.
  Future<void> fijarTransicion(String modo, int segundos) async {
    transicion = _modo(modo);
    segundosTransicion = segundos.clamp(1, 12);
    final f = File(p.join(_archivo.parent.path, 'transiciones'));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString('$transicion $segundosTransicion\n', flush: true);
    await tmp.rename(f.path);
    await _guardar();
  }

  Future<void> fijarPodcasts({double? velocidad, bool? borrarEscuchados}) async {
    this.velocidad = velocidad ?? this.velocidad;
    this.borrarEscuchados = borrarEscuchados ?? this.borrarEscuchados;
    await _guardar();
  }

  Future<void> fijarOrden(OrdenBiblioteca o) async {
    orden = o;
    await _guardar();
  }

  Future<void> alternarFijado(String uri) async {
    if (!fijados.remove(uri)) fijados.add(uri);
    await _guardar();
  }

  Future<void> recordarBusqueda(String texto) async {
    final t = texto.trim();
    if (t.isEmpty) return;
    busquedas = [t, ...busquedas.where((b) => b.toLowerCase() != t.toLowerCase())].take(12).toList();
    await _guardar();
  }

  Future<void> olvidarBusqueda([String? texto]) async {
    busquedas = texto == null ? [] : (busquedas..remove(texto));
    await _guardar();
  }

  Future<void> fijarDesfase(String uri, int ms) async {
    desfases.remove(uri);
    if (ms != 0) desfases[uri] = ms.clamp(-5000, 5000);
    while (desfases.length > 300) {
      desfases.remove(desfases.keys.first);
    }
    await _guardar();
  }

  Future<void>? _escribiendo;

  /// Una escritura detras de otra: dos a la vez se pisarian el temporal.
  Future<void> _guardar() {
    notifyListeners();
    return _escribiendo = (_escribiendo ?? Future.value()).then((_) => _escribir());
  }

  Future<void> _escribir() async {
    await escribirJson(_archivo, {
      'canal': canal.name,
      'brillo': brillo.name,
      'rendimiento': modoRendimiento.value,
      'clasico': aspecto.value.clasico,
      'acento': aspecto.value.acento,
      'idioma': idiomaElegido,
      'calidad': calidad,
      if (cuenta != null) 'cuenta': cuenta,
      'cacheMb': cacheMb,
      'transicion': transicion,
      'segundos': segundosTransicion,
      'orden': orden.name,
      if (velocidad != 1) 'velocidad': velocidad,
      if (borrarEscuchados) 'borrarEscuchados': true,
      'fijados': fijados,
      'busquedas': busquedas,
      'desfases': desfases,
    });
  }
}

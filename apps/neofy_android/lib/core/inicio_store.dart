import 'package:flutter/foundation.dart';

import 'despensa.dart';
import 'web_api.dart';

/// Contenido de Inicio, con las mismas secciones que escritorio. Vive mientras
/// viva la interfaz: volver a la pestaña no repite peticiones.
class InicioStore extends ChangeNotifier {
  InicioStore(this.api, {this.despensa});
  final WebApi api;
  final Despensa? despensa;

  List<Item> recientes = const [];
  List<Item> playlists = const [];
  List<Item> albumes = const [];
  List<Item> artistas = const [];
  List<Item> novedades = const [];
  List<Item> masEscuchadas = const [];

  /// Las que prepara Spotify para la cuenta, con su título.
  List<(String, List<Item>)> secciones = const [];
  bool cargando = false;
  bool inicioLigero = false;
  String? error;
  bool _cargado = false;
  int _generacion = 0;

  bool get vacio =>
      secciones.isEmpty &&
      recientes.isEmpty &&
      playlists.isEmpty &&
      albumes.isEmpty &&
      artistas.isEmpty &&
      novedades.isEmpty &&
      masEscuchadas.isEmpty;

  static const _clave = 'inicio';

  /// Lo que se vio la ultima vez, para no abrir en blanco.
  Future<void> verGuardado() async {
    final gen = _generacion;
    final j = await despensa?.leer(_clave);
    if (j == null || !vacio || gen != _generacion) return;
    try {
      List<Item> de(Object? l) => [
        for (final i in l as List? ?? const []) Item.desdeJson(i as Map<String, dynamic>),
      ];
      final guardadas = [
        for (final s in j['secciones'] as List? ?? const []) (s['t'] as String, de(s['i'])),
      ];
      final listas = de(j['playlists']);
      final discos = de(j['albumes']);
      final ultimas = de(j['recientes']);
      secciones = guardadas;
      playlists = listas;
      albumes = discos;
      recientes = ultimas;
    } on TypeError {
      // Un caché antiguo o parcial nunca debe impedir el arranque.
      await despensa?.quitar(_clave);
      return;
    }
    notifyListeners();
  }

  Future<void> _guardar() async => despensa?.poner(_clave, {
    'secciones': [
      for (final (t, i) in secciones) {'t': t, 'i': i},
    ],
    'playlists': playlists,
    'albumes': albumes,
    'recientes': recientes,
  });

  Future<void> cargar({bool forzar = false}) async {
    if (cargando || (_cargado && !forzar)) return;
    final gen = _generacion;
    cargando = true;
    error = null;
    notifyListeners();
    Object? fallo;
    var bien = false;
    // Cada seccion es independiente: si Spotify no da una, las demas se ven.
    Future<void> seccion<T>(Future<T> Function() pedir, void Function(T) poner) async {
      try {
        final datos = await pedir();
        if (gen != _generacion) return;
        poner(datos);
        bien = true;
        notifyListeners();
      } catch (e) {
        fallo ??= e;
      }
    }

    await Future.wait([
      seccion(api.secciones, (v) {
        if (v.isNotEmpty) secciones = v;
      }),
      // Con API key propia hay cupo para lo ultimo que se escucho.
      if (api.conClave) seccion(api.recientes, (v) => recientes = v),
      seccion(() async => (await api.misPlaylists(0)).items, (v) => playlists = v),
      seccion(() async => (await api.misAlbumes(0)).items, (v) => albumes = v),
    ]);
    if (gen != _generacion) return;
    // Estas solo las da la API publica, que casi siempre esta limitada.
    if (secciones.isEmpty) {
      await Future.wait([
        if (!api.conClave) seccion(api.recientes, (v) => recientes = v),
        seccion(api.misArtistasTop, (v) => artistas = v),
        seccion(api.novedades, (v) => novedades = v),
        seccion(api.masEscuchadas, (v) => masEscuchadas = v),
      ]);
    }
    if (gen != _generacion) return;
    cargando = false;
    _cargado = bien && !vacio;
    // Aunque se vea lo guardado: al conectar se vuelve a pedir.
    error = !_cargado && fallo != null ? '$fallo' : null;
    notifyListeners();
    if (_cargado) await _guardar();
  }

  void limpiar() {
    _generacion++;
    cargando = false;
    secciones = const [];
    recientes = playlists = albumes = artistas = novedades = masEscuchadas = const [];
    _cargado = false;
    error = null;
    notifyListeners();
  }

  /// Ocho accesos como en escritorio: hasta 3 playlists, 2 albumes y el resto
  /// canciones recientes de discos distintos. «Canciones que te gustan» ocupa
  /// el primer hueco y lo añade la interfaz.
  List<Item> accesosRapidos({int huecos = 7}) {
    final salida = <Item>[];
    final vistos = <String>{};
    void poner(Iterable<Item> items, int maximo) {
      var puestos = 0;
      for (final i in items) {
        if (salida.length >= huecos || puestos >= maximo) return;
        if (i.nombre.trim().isEmpty || !vistos.add(i.uri)) continue;
        salida.add(i);
        puestos++;
      }
    }

    poner(playlists, 3);
    poner(albumes, 2);
    final discos = <String>{};
    poner(recientes.where((t) => t.albumId == null || discos.add(t.albumId!)), huecos);
    poner(playlists, huecos);
    return salida;
  }
}

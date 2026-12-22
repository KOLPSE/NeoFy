import 'package:flutter/foundation.dart';

import 'web_api.dart';

/// Contenido de Inicio, con las mismas secciones que escritorio. Vive mientras
/// viva la interfaz: volver a la pestaña no repite peticiones.
class InicioStore extends ChangeNotifier {
  InicioStore(this.api);
  final WebApi api;

  List<Item> recientes = const [];
  List<Item> playlists = const [];
  List<Item> albumes = const [];
  List<Item> artistas = const [];
  List<Item> novedades = const [];
  List<Item> masEscuchadas = const [];

  /// Las que prepara Spotify para la cuenta, con su título.
  List<(String, List<Item>)> secciones = const [];
  bool cargando = false;
  String? error;
  bool _cargado = false;

  bool get vacio =>
      secciones.isEmpty &&
      recientes.isEmpty &&
      playlists.isEmpty &&
      albumes.isEmpty &&
      artistas.isEmpty &&
      novedades.isEmpty &&
      masEscuchadas.isEmpty;

  Future<void> cargar({bool forzar = false}) async {
    if (cargando || (_cargado && !forzar)) return;
    cargando = true;
    error = null;
    notifyListeners();
    Object? fallo;
    // Cada seccion es independiente: si Spotify no da una, las demas se ven.
    Future<void> seccion(Future<List<Item>> Function() pedir, void Function(List<Item>) poner) async {
      try {
        poner(await pedir());
        notifyListeners();
      } catch (e) {
        fallo ??= e;
      }
    }

    await Future.wait([
      api.secciones().then((v) {
        secciones = v;
        notifyListeners();
      }, onError: (Object e) => fallo ??= e),
      seccion(() async => (await api.misPlaylists(0)).items, (v) => playlists = v),
      seccion(() async => (await api.misAlbumes(0)).items, (v) => albumes = v),
    ]);
    // Estas solo las da la API publica, que casi siempre esta limitada.
    if (secciones.isEmpty) {
      await Future.wait([
        seccion(api.recientes, (v) => recientes = v),
        seccion(api.misArtistasTop, (v) => artistas = v),
        seccion(api.novedades, (v) => novedades = v),
        seccion(api.masEscuchadas, (v) => masEscuchadas = v),
      ]);
    }
    cargando = false;
    _cargado = !vacio;
    error = vacio && fallo != null ? '$fallo' : null;
    notifyListeners();
  }

  void limpiar() {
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

import 'models.dart';

/// Cache ligero y acotado de metadatos de pistas vistas en la sesion para
/// evitar llamadas redundantes a `GET /v1/tracks` en cuentas Free o sin cuota.
class TrackCatalog {
  TrackCatalog({this._maxEntries = 1500});

  final int _maxEntries;
  final Map<String, Track> _porUri = <String, Track>{};

  /// Nombre de la pista de relleno que se fabrica cuando no hay metadatos.
  static const String nombreMarcador = 'Canción';

  /// `true` si [t] es un relleno sin metadatos reales (no hay que buscarlo en
  /// YouTube Music: se encontraría una pista cualquiera llamada "Canción").
  static bool esMarcador(Track t) =>
      t.name == nombreMarcador && t.artists.isEmpty && t.durationMs == 0;

  int get length => _porUri.length;

  void registrar(Track track) {
    final uri = track.uri.isNotEmpty
        ? track.uri
        : (track.id.isNotEmpty ? 'spotify:track:${track.id}' : '');
    if (uri.isEmpty) return;

    if (_porUri.length >= _maxEntries && !_porUri.containsKey(uri)) {
      _porUri.remove(_porUri.keys.first);
    }
    // Reinsertar mueve la entrada al final: se expulsa la menos usada.
    _porUri.remove(uri);
    _porUri[uri] = track.uri.isNotEmpty ? track : track.copyWith(uri: uri);
  }

  void registrarTodas(Iterable<Track> tracks) {
    for (final t in tracks) {
      registrar(t);
    }
  }

  Track? buscarPorUri(String uri) {
    final directo = _porUri[uri];
    if (directo != null) {
      _porUri.remove(uri);
      _porUri[uri] = directo;
      return directo;
    }
    if (!uri.startsWith('spotify:')) {
      return _porUri['spotify:track:$uri'];
    }
    return null;
  }

  Future<List<Track>> resolverPorUris(
    List<String> uris, {
    List<Track>? pistasDirectas,
    Future<List<Track>> Function(List<String> ids)? fetchTracksByIds,
  }) async {
    // Una lista ordenada puede superar las 1500 entradas de la caché.
    // Conservar también las repeticiones y los episodios en su posición.
    if (pistasDirectas != null && pistasDirectas.length == uris.length &&
        uris.asMap().entries.every((e) => pistasDirectas[e.key].uri == e.value &&
            !esMarcador(pistasDirectas[e.key]))) {
      registrarTodas(pistasDirectas);
      return List.of(pistasDirectas);
    }
    if (pistasDirectas != null) {
      registrarTodas(pistasDirectas);
    }

    final faltantes = <String>[];
    for (final uri in uris) {
      if (buscarPorUri(uri) == null && uri.startsWith('spotify:track:')) {
        faltantes.add(uri.substring('spotify:track:'.length));
      }
    }

    if (faltantes.isNotEmpty && fetchTracksByIds != null) {
      try {
        final descargadas = await fetchTracksByIds(faltantes);
        registrarTodas(descargadas);
      } catch (_) {}
    }

    final salida = <Track>[];
    for (final uri in uris) {
      final encontrada = buscarPorUri(uri);
      if (encontrada != null) {
        salida.add(encontrada);
      } else {
        final id = uri.startsWith('spotify:track:')
            ? uri.substring('spotify:track:'.length)
            : uri;
        salida.add(
          Track(
            id: id,
            uri: uri,
            name: nombreMarcador,
            artists: '',
            album: '',
            artSmall: null,
            artMedium: null,
            durationMs: 0,
            isLocal: false,
          ),
        );
      }
    }
    return salida;
  }

  void limpiar() => _porUri.clear();
}

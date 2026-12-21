import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'letra_sincronizada.dart';
import 'seleccion_letra.dart';

/// Resultado de búsqueda de letra para una pista en LRCLIB.
class ResultadoLetra {
  const ResultadoLetra(
    this.lineas,
    this.textoPlano, {
    this.instrumental = false,
    this.sincronizacionDescartada = false,
  });

  final List<LineaDeLetra> lineas;
  final String textoPlano;
  final bool instrumental;

  /// LRCLIB solo tenía letra sincronizada de otra versión (duración distinta a
  /// la pista que suena): se muestra el texto sin tiempos en vez de una letra
  /// que iría adelantada o atrasada.
  final bool sincronizacionDescartada;
}

/// Servicio compartido de letras (LRCLIB) con caché LRU en memoria para que
/// la vista completa y la vista previa del sidebar derecho no dupliquen peticiones.
class Lrclib {
  Lrclib({http.Client? cliente, required this.agente})
      : _client = cliente ?? http.Client(),
        _propio = cliente == null;

  static final _reNormalizar = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  static const int _maxCache = 30;

  final String agente;
  final http.Client _client;
  final bool _propio;
  final Map<String, ResultadoLetra?> _cache = {};

  Future<ResultadoLetra?> obtener({
    required String uri,
    required String titulo,
    required String artistas,
    String? artistaPrincipal,
    required String album,
    required int duracionMs,
    bool forzar = false,
  }) async {
    // La duración forma parte de la clave: la letra que encaja con una pista de
    // 3:30 no es la misma que encaja con la de 3:41 de otra versión.
    final duracion = (duracionMs / 1000).round();
    final base = uri.isNotEmpty ? uri : '$titulo|$artistas';
    final clave = '$base|$duracion';
    if (!forzar && _cache.containsKey(clave)) {
      final existente = _cache.remove(clave);
      _cache[clave] = existente;
      return existente;
    }

    final artista = artistaPrincipal ?? artistas;
    final campos = {'track_name': titulo, 'artist_name': artista};
    // Sin duración (pistas de Inicio en Free) no se manda `duration=0`: LRCLIB
    // no lo encontraría; se busca solo por título y artista.
    final sinDuracion = duracionMs <= 0;
    final futDirecta = sinDuracion
        ? Future<({Map<String, dynamic>? datos, Object? error})>.value(
            (datos: null, error: null),
          )
        : _pedir('/api/get-cached', {
            ...campos,
            'album_name': album,
            'duration': '$duracion',
          }).then(
            (raw) => (
              datos: raw is Map<String, dynamic> ? raw : null,
              error: null as Object?,
            ),
            onError: (Object e) => (datos: null, error: e),
          );
    final futBusqueda = _pedir('/api/search', campos).then(
      (raw) => (
        datos: raw is List<dynamic> ? raw : null,
        error: null as Object?,
      ),
      onError: (Object e) => (datos: null, error: e),
    );
    final (resDirecta, resBusqueda) = await (futDirecta, futBusqueda).wait;
    final directa = resDirecta.datos;
    final candidatos = resBusqueda.datos;
    if (directa == null && candidatos == null) {
      final err = resBusqueda.error ?? resDirecta.error;
      if (err != null) throw err;
    }
    final albumBuscado = _normalizar(album);
    bool mismoAlbum(Map<String, dynamic> datos) =>
        _normalizar(datos['albumName']) == albumBuscado;

    // Siempre contrastamos con `/api/search` para aplicar el consenso por
    // primer verso y no aceptar a ciegas una subida mal temporizada o solo
    // texto plano de `/api/get-cached`. Se deduplica `directa` para no contarla
    // dos veces en la votación.
    final tituloBuscado = _normalizar(titulo);
    final artistaBuscado = _normalizar(artista);
    final coincidentes = <Map<String, dynamic>>[
      for (final item
          in (candidatos ?? const []).whereType<Map<String, dynamic>>())
        if (_normalizar(item['trackName']) == tituloBuscado &&
            _normalizar(item['artistName']) == artistaBuscado)
          item,
    ];
    if (directa != null && !_yaIncluida(coincidentes, directa)) {
      coincidentes.add(directa);
    }
    final seleccion = seleccionarLetra(
      coincidentes,
      duracionMs: duracionMs,
      mismoAlbum: mismoAlbum,
    );

    final data = seleccion.elegida ?? seleccion.textoAlternativo;
    ResultadoLetra? resultado;
    if (data != null) {
      if (seleccion.elegida != null && data['instrumental'] == true) {
        resultado = const ResultadoLetra([], '', instrumental: true);
      } else {
        final lines = seleccion.lineas;
        final plain = data['plainLyrics'] as String? ?? '';
        if (lines.isNotEmpty || plain.trim().isNotEmpty) {
          resultado = ResultadoLetra(
            lines,
            plain,
            sincronizacionDescartada: seleccion.sincronizacionDescartada,
          );
        }
      }
    }

    _guardarEnCache(clave, resultado);
    return resultado;
  }

  void _guardarEnCache(String clave, ResultadoLetra? resultado) {
    _cache.remove(clave);
    if (_cache.length >= _maxCache) {
      _cache.remove(_cache.keys.first);
    }
    _cache[clave] = resultado;
  }

  Future<dynamic> _pedir(String path, Map<String, String> query) async {
    final resp = await _client
        .get(
          Uri.https('lrclib.net', path, query),
          headers: {'User-Agent': agente},
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode != 200) {
      throw StateError('LRCLIB HTTP ${resp.statusCode}');
    }

    return jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
  }

  bool _yaIncluida(
    List<Map<String, dynamic>> lista,
    Map<String, dynamic> candidato,
  ) {
    final id = candidato['id'];
    if (id != null) {
      return lista.any((item) => item['id'] == id);
    }
    final dur = candidato['duration'];
    final sync = candidato['syncedLyrics'];
    final plana = candidato['plainLyrics'];
    return lista.any(
      (item) =>
          item['duration'] == dur &&
          item['syncedLyrics'] == sync &&
          item['plainLyrics'] == plana,
    );
  }

  String _normalizar(Object? texto) =>
      (texto as String? ?? '').toLowerCase().replaceAll(_reNormalizar, '');

  void dispose() {
    if (_propio) _client.close();
  }
}

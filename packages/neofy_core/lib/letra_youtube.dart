import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Texto de un vídeo según YouTube. Los [subtitulos] automáticos tienen
/// errores, así que pesan menos que la letra publicada.
typedef TextoDeVideo = ({String texto, bool subtitulos});

/// Letra o subtítulos de un vídeo de YouTube, para comprobar que es la misma
/// canción que la de Spotify.
class LetraYouTube {
  LetraYouTube(this._http);

  final http.Client _http;
  static const _tope = Duration(seconds: 2);

  static const _musica = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20261206.14.00',
      'hl': 'es',
      'gl': 'ES',
    },
  };
  static const _agenteWeb =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
  static const _agenteAndroid =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip';

  /// `null` si el vídeo no tiene letra ni subtítulos, o si no hay red.
  Future<TextoDeVideo?> de(String videoId) async {
    try {
      final letra = await _letra(videoId);
      if (letra != null) return (texto: letra, subtitulos: false);
    } catch (_) {
      // Se prueba con los subtítulos.
    }
    try {
      final texto = await _subtitulos(videoId);
      if (texto != null) return (texto: texto, subtitulos: true);
    } catch (_) {}
    return null;
  }

  Future<dynamic> _post(
    String servidor,
    String metodo,
    Map<String, dynamic> cuerpo,
    String agente,
  ) async {
    final res = await _http
        .post(
          Uri.https(servidor, '/youtubei/v1/$metodo', const {
            'prettyPrint': 'false',
          }),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': agente,
            'Origin': 'https://$servidor',
          },
          body: jsonEncode(cuerpo),
        )
        .timeout(_tope);
    return res.statusCode == 200 ? jsonDecode(utf8.decode(res.bodyBytes)) : null;
  }

  Future<String?> _letra(String videoId) async {
    final ficha = await _post('music.youtube.com', 'next', {
      'context': _musica,
      'videoId': videoId,
      'isAudioOnly': true,
    }, _agenteWeb);
    final pagina = _buscar(
      ficha,
      (m) => m['browseId'] is String && (m['browseId'] as String).startsWith('MPLYt'),
    )?['browseId'];
    if (pagina == null) return null;
    final letra = await _post('music.youtube.com', 'browse', {
      'context': _musica,
      'browseId': pagina,
    }, _agenteWeb);
    final caja = _buscar(letra, (m) => m['musicDescriptionShelfRenderer'] is Map);
    final trozos =
        caja?['musicDescriptionShelfRenderer']['description']?['runs'];
    if (trozos is! List) return null;
    return _conTexto(trozos.whereType<Map>().map((t) => t['text']).join());
  }

  Future<String?> _subtitulos(String videoId) async {
    final json = await _post('www.youtube.com', 'player', {
      'context': {
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'osName': 'Android',
          'osVersion': '14',
          'androidSdkVersion': 34,
          'hl': 'es',
          'gl': 'ES',
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    }, _agenteAndroid);
    if (json is! Map) return null;
    final pistas =
        json['captions']?['playerCaptionsTracklistRenderer']?['captionTracks'];
    if (pistas is! List || pistas.isEmpty) return null;
    // Los automáticos están en el idioma que se canta; los demás pueden ser
    // una traducción.
    final todas = pistas.whereType<Map>();
    final pista = todas.firstWhere(
      (t) => t['kind'] == 'asr',
      orElse: () => todas.first,
    );
    final direccion = Uri.tryParse('${pista['baseUrl']}');
    if (direccion == null || !direccion.host.endsWith('youtube.com')) return null;
    final res = await _http.get(
      direccion.replace(
        queryParameters: {...direccion.queryParameters, 'fmt': 'json3'},
      ),
      headers: const {'User-Agent': _agenteAndroid},
    ).timeout(_tope);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
    final eventos = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['events'];
    if (eventos is! List) return null;
    return _conTexto([
      for (final e in eventos.whereType<Map>())
        if (e['segs'] case final List trozos)
          trozos.whereType<Map>().map((t) => t['utf8']).join(),
    ].join(' '));
  }

  static String? _conTexto(String texto) =>
      texto.trim().isEmpty ? null : texto;

  /// Primer mapa de [nodo] que cumple [vale], a cualquier profundidad.
  static Map<dynamic, dynamic>? _buscar(
    dynamic nodo,
    bool Function(Map<dynamic, dynamic>) vale,
  ) {
    if (nodo is Map && vale(nodo)) return nodo;
    final hijos = nodo is Map
        ? nodo.values
        : nodo is List
        ? nodo
        : const [];
    for (final h in hijos) {
      final hallado = _buscar(h, vale);
      if (hallado != null) return hallado;
    }
    return null;
  }
}

final _sinEspacios = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]');
final _noLetra = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _anotacion = RegExp(r'\[[^\]]*\]');

Set<String> _parejas(String texto) {
  // El japonés y el chino no separan las palabras: cada signo cuenta como una.
  final palabras = texto
      .replaceAll(_anotacion, ' ')
      .toLowerCase()
      .replaceAllMapped(_sinEspacios, (m) => ' ${m[0]} ')
      .split(_noLetra)
      .where((p) => p.isNotEmpty)
      .toList();
  return {
    for (var i = 0; i + 1 < palabras.length; i++)
      '${palabras[i]} ${palabras[i + 1]}',
  };
}

/// Cuánto se parecen dos letras, de 0 a 1, comparando parejas de palabras
/// seguidas. `null` si alguna es demasiado corta para decidir.
double? parecidoDeLetras(String a, String b) {
  final pa = _parejas(a);
  final pb = _parejas(b);
  final menor = min(pa.length, pb.length);
  if (menor < 20) return null;
  return pa.intersection(pb).length / menor;
}

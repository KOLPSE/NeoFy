import 'package:http/http.dart' as http;
import 'package:neofy_core/lrclib.dart';

import 'models.dart';

export 'package:neofy_core/lrclib.dart' show ResultadoLetra;

/// Letras de LRCLIB para las pistas de escritorio. La búsqueda, la selección y
/// la caché son las de packages/neofy_core, comunes con NeoFy Android.
class LetrasService {
  LetrasService({http.Client? cliente})
      : _lrclib = Lrclib(
          cliente: cliente,
          agente: 'NeoFy (desktop music player)',
        );

  final Lrclib _lrclib;

  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) =>
      _lrclib.obtener(
        uri: track.uri,
        titulo: track.name,
        artistas: track.artists,
        artistaPrincipal: track.listaDeArtistas.firstOrNull?.name,
        album: track.album,
        duracionMs: track.durationMs,
        forzar: forzar,
      );

  void dispose() => _lrclib.dispose();
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:neofy_core/audio_stream_resolver.dart';
import 'package:neofy_core/cuenta_youtube.dart';
import 'package:neofy_core/descargas.dart';
import 'package:neofy_core/models.dart';
import 'package:neofy_core/podcast_matcher.dart';
import 'package:neofy_core/podcasts.dart';
import 'package:neofy_core/track_matcher.dart';
import 'package:neofy_core/traspaso_cuentas.dart';
import 'package:path/path.dart' as p;

import 'boveda.dart';
import 'idioma.dart';
import 'web_api.dart';

/// Cuenta de YouTube recibida del PC con el QR, cifrada en el móvil.
class SesionYouTube extends ChangeNotifier with CuentaYouTube {
  SesionYouTube(this.boveda);

  static const _nombre = 'youtube';

  final Boveda boveda;
  Future<void>? _carga;

  @override
  Future<void> cargar() => _carga ??= () async {
    final guardada = await boveda.leer(_nombre);
    if (guardada == null || activa) return;
    try {
      sesionDescodificada(guardada);
    } catch (_) {
      // Ilegible: se vuelve a escanear el código.
    }
    if (activa) notifyListeners();
  }();

  @override
  Future<void> guardarSesion() => boveda.guardar(_nombre, sesionCodificada());

  /// [json] tal como lo envía el PC.
  Future<void> recibir(Map<dynamic, dynamic> json) async {
    await cargar();
    sesionDeJson(json);
    if (!activa) throw TraspasoException(tr('La cuenta de YouTube ha caducado en el PC.'));
    await guardarSesion();
    notifyListeners();
  }

  Future<void> cerrar() async {
    await cargar();
    aplicarSesion(const []);
    await boveda.borrar(_nombre);
    notifyListeners();
  }
}

Track pistaDe(Item i) => Track(
  id: i.id,
  uri: i.uri,
  name: i.nombre,
  artists: i.subtitulo,
  album: i.tipo == 'episode' ? i.subtitulo : '',
  artSmall: null,
  artMedium: i.imagen,
  durationMs: i.duracionMs,
  isLocal: false,
);

Item itemDe(Track t) => Item(
  uri: t.uri,
  id: t.id,
  tipo: t.isEpisode ? 'episode' : 'track',
  nombre: t.name,
  subtitulo: t.artists,
  imagen: t.artMedium ?? t.artSmall,
  duracionMs: t.durationMs,
);

/// Canciones guardadas en el móvil para las cuentas sin Premium.
class DescargasMovil extends Descargas with ChangeNotifier {
  DescargasMovil({required super.buscar, required super.carpeta, super.cliente}) : super(simultaneas: 3);

  @override
  void alCambiar() => notifyListeners();

  @override
  void dispose() {
    cerrar();
    super.dispose();
  }
}

/// Busca en YouTube la canción y su audio, con el mismo buscador que escritorio.
class AudioYouTube {
  AudioYouTube({
    required this.sesion,
    required String datos,
    required String cache,
    required http.Client cliente,
    Future<FichaEpisodio?> Function(Track)? fichaDeEpisodio,
  }) : matcher = TrackMatcher(
        cache: MatchCache(
          cacheDirResolver: () => Directory(cache),
          directorioPreferencias: () => Directory(datos),
        ),
        httpClient: cliente,
        podcasts: PodcastMatcher(
          carpeta: () => Directory(cache),
          httpClient: cliente,
          ficha: fichaDeEpisodio,
        ),
      ) {
    resolver = AudioStreamResolver(
      httpClient: cliente,
      visitanteDeSesion: () => sesion.visitante(cliente),
      sesionValida: () async => await sesion.comprobar(cliente) != false,
      archivoCache: () => File(p.join(cache, 'audio_direcciones.json')),
    );
    descargas = DescargasMovil(
      carpeta: () => Directory(p.join(datos, 'canciones')),
      cliente: cliente,
      buscar: (pista, {renovar = false}) async {
        final match = await matcher.resolveTrack(pista);
        if (match == null) return null;
        final stream = await resolver.resolve(match.videoId, forceRefresh: renovar);
        return stream == null ? null : (match: match, stream: stream);
      },
    );
  }

  final SesionYouTube sesion;
  late final DescargasMovil descargas;
  final TrackMatcher matcher;
  late final AudioStreamResolver resolver;

  Future<ResolvedAudioStream?> audio(Item pista, {Set<String> excluir = const {}, bool renovar = false}) async {
    if (!renovar) {
      await descargas.cargar();
      final guardada = descargas.de(pista.id);
      if (guardada != null) return guardada.stream;
    }
    final encontrada = await matcher.resolveTrack(pistaDe(pista));
    if (encontrada == null) return null;
    return resolver.resolve(encontrada.videoId, forceRefresh: renovar, excluirClientes: excluir);
  }

  /// Otra versión a mano deja de valer la copia guardada de la anterior.
  Future<void> elegir(Item pista, InnertubeTrackCandidate? opcion) async {
    await matcher.elegir(pistaDe(pista), opcion);
    await descargas.cargar();
    if (opcion == null || descargas.de(pista.id)?.match.videoId != opcion.videoId) {
      await descargas.descartar(pista.id);
    }
  }

  void dispose() {
    descargas.dispose();
    matcher.dispose();
    resolver.dispose();
  }
}

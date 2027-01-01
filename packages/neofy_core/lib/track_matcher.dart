import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'letra_youtube.dart';
import 'models.dart';
import 'podcast_matcher.dart';

/// Parametro de filtro `Canciones` (`Songs`) en Innertube `WEB_REMIX`.
const String kInnertubeSearchEpisodesParams = 'EgWKAQJIAWoMEA4QChADEAQQCRAF';
const String kInnertubeSearchSongsParams = 'EgWKAQIIAWoKEAoQAxAEEAkQBQ%3D%3D';

const String _kWebRemixClientVersion = '1.20261206.14.00';
const String _kWebRemixOrigin = 'https://music.youtube.com';

/// Resultado persistente de correspondencia entre una pista de Spotify y un
/// `videoId` de YouTube Music.
@immutable
class MatchEntry {
  const MatchEntry({
    required this.spotifyTrackId,
    required this.videoId,
    required this.title,
    required this.channel,
    required this.confidence,
    required this.verifiedAtMs,
    this.durationMs,
    this.isrc,
    this.album = '',
    this.revisada = false,
    this.porLetra = false,
  });

  final String spotifyTrackId;
  final String videoId;
  final int? durationMs;
  final String title;
  final String channel;
  final int confidence;
  final int verifiedAtMs;
  final String? isrc;
  final String album;

  /// Ya se ha contrastado con otras versiones y con la letra.
  final bool revisada;

  /// La letra coincide: vale aunque el título esté escrito de otra forma.
  final bool porLetra;

  Map<String, dynamic> toJson() => {
    'videoId': videoId,
    if (durationMs != null) 'durationMs': durationMs,
    'title': title,
    'channel': channel,
    if (album.isNotEmpty) 'album': album,
    'confidence': confidence,
    'verifiedAt': verifiedAtMs,
    if (isrc != null && isrc!.isNotEmpty) 'isrc': isrc,
    if (revisada) 'revisada': true,
    if (porLetra) 'porLetra': true,
  };

  static MatchEntry? fromJson(String spotifyTrackId, Map<String, dynamic> m) {
    final vid = (m['videoId'] as String?)?.trim();
    if (vid == null || vid.isEmpty) return null;
    return MatchEntry(
      spotifyTrackId: spotifyTrackId,
      videoId: vid,
      durationMs: (m['durationMs'] as num?)?.toInt(),
      title: (m['title'] as String?) ?? '',
      channel: (m['channel'] as String?) ?? '',
      album: (m['album'] as String?) ?? '',
      confidence: (m['confidence'] as num?)?.toInt() ?? 0,
      revisada: m['revisada'] == true,
      porLetra: m['porLetra'] == true,
      verifiedAtMs: (m['verifiedAt'] as num?)?.toInt() ?? 0,
      isrc: m['isrc'] as String?,
    );
  }
}

/// Candidato extraido de Innertube `WEB_REMIX` antes de puntuarlo.
@immutable
class InnertubeTrackCandidate {
  const InnertubeTrackCandidate({
    required this.videoId,
    required this.title,
    required this.channel,
    this.artists = const <String>[],
    this.album = '',
    this.durationMs,
    this.isSong = false,
    this.isOfficialVideo = false,
    this.explicit = false,
    this.subtitle = '',
  });

  final String videoId;
  final String title;
  final String channel;
  final List<String> artists;
  final String album;
  final int? durationMs;
  final bool isSong;
  final bool isOfficialVideo;
  final bool explicit;
  final String subtitle;

  String get autor => artists.isNotEmpty
      ? artists.join(', ')
      : channel.isNotEmpty
      ? channel
      : _autorDe(subtitle);

  static final _noEsAutor = RegExp(
    r'^(v[ií]deo|canci[oó]n|song|episodio?|episode)$|\d.*(visualizaci|views|reproducc|vistas)|^\d+(:\d\d)+$',
    caseSensitive: false,
  );

  /// «Vídeo • Artista • 38 M de visualizaciones • 4:40» → «Artista».
  static String _autorDe(String texto) => texto
      .split('•')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty && !_noEsAutor.hasMatch(t))
      .join(' · ');
}

/// Cache en disco (`match_cache.json`) con auto-curacion de correspondencias
/// Spotify -> YouTube Music.
class MatchCache {
  MatchCache({
    Directory Function()? cacheDirResolver,
    this._maxAge = const Duration(days: 30),
    bool persistToDisk = true,
    Directory Function()? directorioPreferencias,
  }) : _persistToDisk = persistToDisk && cacheDirResolver != null,
       _cacheDirResolver = cacheDirResolver ?? _sinCarpeta,
       _directorioPreferencias =
           directorioPreferencias ?? cacheDirResolver ?? _sinCarpeta;

  /// Sin carpeta indicada solo se recuerda mientras la app esta abierta.
  static Directory _sinCarpeta() => Directory.systemTemp;

  // Las elecciones del usuario no caducan ni se expulsan al llenar la caché.
  final Directory Function() _directorioPreferencias;
  final _elegidas = <String, MatchEntry>{};
  Future<void> _cambio = Future.value();

  File get _preferencias =>
      File(p.join(_directorioPreferencias().path, 'versiones_audio.json'));

  Future<MatchEntry?> elegida(String uri) async {
    await _ensureLoaded();
    return _elegidas[uri];
  }

  Future<void> elegir(String uri, MatchEntry? entrada) async {
    await _ensureLoaded();
    final cambio = _cambio.then((_) async {
      final nuevas = Map.of(_elegidas);
      if (entrada == null) {
        nuevas.remove(uri);
      } else {
        nuevas[uri] = entrada;
      }
      if (_persistToDisk) {
        final destino = _preferencias;
        await destino.parent.create(recursive: true);
        final tmp = File('${destino.path}.tmp');
        await tmp.writeAsString(
          jsonEncode({for (final e in nuevas.entries) e.key: e.value.toJson()}),
          flush: true,
        );
        await tmp.rename(destino.path);
      }
      _elegidas
        ..clear()
        ..addAll(nuevas);
    });
    _cambio = cambio.catchError((_) {});
    await cambio;
  }

  final Directory Function() _cacheDirResolver;
  final Duration _maxAge;
  final bool _persistToDisk;

  final Map<String, MatchEntry> _entries = <String, MatchEntry>{};
  static const int _maxEntriesEnMemoria = 1500;
  bool _loaded = false;
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future<void>.value();

  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    if (!_persistToDisk) {
      _loaded = true;
      return Future<void>.value();
    }
    return _loadFuture ??= _cargarDesdeDisco();
  }

  Future<File> _archivo() async {
    final dir = _cacheDirResolver();
    return File(p.join(dir.path, 'match_cache.json'));
  }

  Future<void> _cargarDesdeDisco() async {
    if (!_persistToDisk) {
      _loaded = true;
      return;
    }
    try {
      if (await _preferencias.exists()) {
        final mapa = jsonDecode(await _preferencias.readAsString()) as Map;
        for (final e in mapa.entries) {
          try {
            final uri = e.key as String;
            final entrada = MatchEntry.fromJson(
              uri.split(':').last,
              (e.value as Map).cast<String, dynamic>(),
            );
            if (entrada != null) _elegidas[uri] = entrada;
          } catch (_) {
            // Una preferencia ilegible no afecta a las demás.
          }
        }
      }
    } catch (_) {
      // La selección automática sigue disponible.
    }
    try {
      final f = await _archivo();
      if (await f.exists()) {
        final raw = await f.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key?.toString() ?? '';
              final v = entry.value;
              if (k.isEmpty || v is! Map) continue;
              final parsed = MatchEntry.fromJson(k, v.cast<String, dynamic>());
              if (parsed != null) {
                if (_entries.length >= _maxEntriesEnMemoria &&
                    !_entries.containsKey(k)) {
                  _entries.remove(_entries.keys.first);
                }
                _entries[k] = parsed;
              }
            }
          }
        }
      }
    } catch (_) {
      // Archivo corrupto o inaccesible: empezamos vacios sin bloquear la app.
    } finally {
      _loaded = true;
    }
  }

  Future<void> _persistir() {
    if (!_persistToDisk) return Future<void>.value();
    _writeChain = _writeChain.then((_) async {
      try {
        final f = await _archivo();
        await f.parent.create(recursive: true);
        final payload = <String, dynamic>{
          for (final e in _entries.entries) e.key: e.value.toJson(),
        };
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode(payload));
        if (await tmp.exists()) {
          await tmp.rename(f.path);
        }
      } catch (_) {}
    });
    return _writeChain;
  }

  Future<MatchEntry?> get(String spotifyTrackId) async {
    if (spotifyTrackId.isEmpty) return null;
    await _ensureLoaded();
    final entry = _entries[spotifyTrackId];
    if (entry == null) return null;
    final ageMs = DateTime.now().millisecondsSinceEpoch - entry.verifiedAtMs;
    if (entry.verifiedAtMs > 0 && ageMs > _maxAge.inMilliseconds) {
      _entries.remove(spotifyTrackId);
      unawaited(_persistir());
      return null;
    }
    return entry;
  }

  Future<void> put(MatchEntry entry) async {
    if (entry.spotifyTrackId.isEmpty || entry.videoId.isEmpty) return;
    await _ensureLoaded();
    _entries.remove(entry.spotifyTrackId);
    if (_entries.length >= _maxEntriesEnMemoria) {
      _entries.remove(_entries.keys.first);
    }
    _entries[entry.spotifyTrackId] = entry;
    await _persistir();
  }

  Future<void> invalidate(String spotifyTrackId) async {
    if (spotifyTrackId.isEmpty) return;
    await _ensureLoaded();
    if (_entries.remove(spotifyTrackId) != null) {
      await _persistir();
    }
  }

  Future<void> invalidateByVideoId(String videoId) async {
    if (videoId.isEmpty) return;
    await _ensureLoaded();
    final keys = _entries.entries
        .where((e) => e.value.videoId == videoId)
        .map((e) => e.key)
        .toList();
    if (keys.isEmpty) return;
    for (final k in keys) {
      _entries.remove(k);
    }
    await _persistir();
  }

  Future<void> clear() async {
    await _ensureLoaded();
    if (_entries.isNotEmpty) {
      _entries.clear();
      await _persistir();
    }
  }
}

typedef InnertubeSearchPostFn =
    Future<Map<String, dynamic>?> Function(String query, {String? params});

typedef _Puntuada = ({InnertubeTrackCandidate candidato, int puntos});

/// Motor de correspondencia exacta entre pistas de Spotify y YouTube Music.
///
/// Sigue la cascada:
/// Las elecciones explícitas tienen prioridad. Los episodios van a [PodcastMatcher].
/// 1. Cache persistente `match_cache.json`.
/// 2. Busqueda por ISRC (`external_ids.isrc`) cuando existe.
/// 3. Busqueda `WEB_REMIX` filtrada por `Songs` (`EgWKAQIIAWoKEAoQAxAEEAkQBQ%3D%3D`).
/// 4. Respaldo `WEB_REMIX` sin filtro (bandas sonoras, versiones raras).
/// 5. Si queda alguna duda y se va a reproducir, se contrasta con el primer
///    resultado de YouTube y con la letra de cada versión.
class TrackMatcher {
  TrackMatcher({
    MatchCache? cache,
    http.Client? httpClient,
    this._searchFn,
    this._letraOriginal,
    Future<TextoDeVideo?> Function(String videoId)? letraDeVideo,
    this.podcasts,
  }) : _cache = cache ?? MatchCache(),
       _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null {
    _letraDeVideo = letraDeVideo ?? LetraYouTube(_http).de;
  }

  /// Desde aquí título, artista, duración y tipo coinciden: no hay duda.
  static const int kConfianzaSegura = 120;
  static const Duration _topeDeLetras = Duration(milliseconds: 2500);
  static const Duration _topeDeRevision = Duration(seconds: 5);

  /// Letra de la canción de Spotify; sin ella no se comparan versiones.
  final Future<String?> Function(Track track)? _letraOriginal;
  late final Future<TextoDeVideo?> Function(String videoId) _letraDeVideo;

  /// Los episodios se buscan aparte: con las reglas de las canciones sonaría
  /// cualquier cosa.
  final PodcastMatcher? podcasts;

  final MatchCache _cache;
  final http.Client _http;
  final bool _ownsHttp;
  final InnertubeSearchPostFn? _searchFn;

  final Map<String, Future<MatchEntry?>> _enVuelo =
      <String, Future<MatchEntry?>>{};

  static const List<String> _palabrasProhibidas = <String>[
    'live',
    'cover',
    'remix',
    'slowed',
    'reverb',
    'sped up',
    'nightcore',
    'karaoke',
    'instrumental',
    'acoustic',
    'en vivo',
    'acustico',
    'parody',
    'parodia',
    '8d audio',
    'bass boosted',
    'reaction',
    'tutorial',
    'teaser',
    'mashup',
    'bootleg',
    'extended',
    'radio edit',
    'club mix',
    'dub mix',
    'speed up',
    'spedup',
    'en directo',
    'unplugged',
    'version karaoke',
    'lo fi',
    'tribute',
  ];

  static const Map<String, String> _diacriticos = <String, String>{
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'ã': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'õ': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };

  MatchCache get cache => _cache;

  void dispose() {
    if (_ownsHttp) _http.close();
    podcasts?.dispose();
  }

  /// El selector permite buscar por otro título y conserva el orden de
  /// relevancia del proveedor. Una versión manual puede ser un vídeo, un
  /// directo o un episodio que jamás deberíamos seleccionar automáticamente.
  ///
  /// Con [episodio] la segunda búsqueda es la de episodios: las canciones que
  /// se llaman parecido no pintan nada.
  Future<List<InnertubeTrackCandidate>> opciones(
    String texto, {
    bool episodio = false,
  }) async {
    if (texto.trim().isEmpty) return const [];
    // La búsqueda general trae vídeos y directos; la de canciones, el catálogo.
    final respuestas = (await Future.wait([
      _postSearch(texto.trim(), params: null),
      _postSearch(
        texto.trim(),
        params: episodio
            ? kInnertubeSearchEpisodesParams
            : kInnertubeSearchSongsParams,
      ),
    ])).nonNulls;
    if (respuestas.isEmpty) throw const HttpException('Búsqueda no disponible');
    final unicos = <String, InnertubeTrackCandidate>{};
    for (final c in respuestas.expand(parseSearchCandidates)) {
      final previo = unicos[c.videoId];
      if (previo == null || (previo.channel.isEmpty && c.channel.isNotEmpty)) {
        unicos[c.videoId] = c;
      }
    }
    return unicos.values.toList(growable: false);
  }

  Future<void> elegir(Track t, InnertubeTrackCandidate? opcion) async {
    if (t.uri.isEmpty || t.id.isEmpty) throw ArgumentError('Falta la pista');
    await _cache.elegir(
      t.uri,
      opcion == null
          ? null
          : MatchEntry(
              spotifyTrackId: t.id,
              videoId: opcion.videoId,
              title: opcion.title,
              channel: opcion.autor,
              album: opcion.album,
              durationMs: opcion.durationMs,
              confidence: 100,
              verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
    );
    await _cache.invalidate(t.id);
    podcasts?.olvidar(t.uri);
  }

  /// Resuelve una pista de Spotify al `MatchEntry` mas fiable.
  ///
  /// Deduplica peticiones concurrentes sobre la misma pista. Con [verificar],
  /// una coincidencia dudosa se contrasta antes de darla por buena; cuesta
  /// varias consultas, así que solo se pide para lo que se va a escuchar.
  /// [anterior] es la versión que ya se estaba usando, por ejemplo descargada.
  Future<MatchEntry?> resolveTrack(
    Track track, {
    bool bypassCache = false,
    bool verificar = false,
    MatchEntry? anterior,
  }) async {
    final pista = _clavePista(track);
    if (pista.isEmpty) return null;
    final revisar = verificar && _letraOriginal != null;
    final clave = revisar ? '$pista|revisar' : pista;

    final elegida = await _cache.elegida(track.uri);
    if (elegida != null) return elegida;
    // Un episodio jamás pasa por el buscador automático de canciones.
    if (track.isEpisode) return _resolverEpisodio(track, bypassCache);
    if (!bypassCache && track.id.isNotEmpty) {
      final hit = await _cache.get(track.id);
      if (hit != null && compatible(track, hit)) {
        if (!revisar || !esDudosa(hit)) return hit;
        anterior ??= hit;
      }
    }

    final activa = _enVuelo[clave];
    if (activa != null) return activa;

    final Future<MatchEntry?> automatica;
    if (revisar && anterior != null) {
      // Ya hay una versión que suena: no se espera más de la cuenta por otra.
      final previa = anterior;
      automatica = _resolverInterno(track, revisar: true, anterior: previa)
          .timeout(_topeDeRevision, onTimeout: () => previa)
          .then((auto) => auto ?? previa);
    } else {
      automatica = _resolverInterno(track, revisar: revisar);
    }
    final futura = automatica.then(
      (auto) async => await _cache.elegida(track.uri) ?? auto,
    );
    _enVuelo[clave] = futura;
    try {
      return await futura;
    } finally {
      if (identical(_enVuelo[clave], futura)) {
        _enVuelo.remove(clave);
      }
    }
  }

  /// Lanza [YouTubeNoResponde] si no se ha podido preguntar, que no es lo mismo
  /// que no encontrarlo.
  Future<MatchEntry?> _resolverEpisodio(Track track, bool sinCache) async {
    if (!sinCache) {
      final hit = await _cache.get(track.id);
      if (hit != null) return hit;
    }
    final entrada = (await podcasts?.buscar(track))?.entrada;
    return await _cache.elegida(track.uri) ??
        (entrada == null ? null : await _guardar(track, entrada));
  }

  /// La coincidencia se aceptó con dudas y todavía no se ha contrastado.
  bool esDudosa(MatchEntry entrada) =>
      _letraOriginal != null &&
      !entrada.revisada &&
      entrada.confidence < kConfianzaSegura;

  /// Precarga en segundo plano la correspondencia sin propagar errores.
  void precacheTrack(Track track) {
    if (_clavePista(track).isEmpty) return;
    unawaited(
      resolveTrack(track).then<void>((_) {}, onError: (Object _) {}),
    );
  }

  Future<void> invalidateTrack(String spotifyTrackId) =>
      _cache.invalidate(spotifyTrackId);

  Future<void> invalidateVideoId(String videoId) {
    podcasts?.descartar(videoId);
    return _cache.invalidateByVideoId(videoId);
  }

  String _clavePista(Track track) {
    if (track.id.isNotEmpty) return track.id;
    final clean = '${track.artists}|${track.name}|${track.durationMs}'.trim();
    return clean == '||' ? '' : clean;
  }

  Future<MatchEntry?> _resolverInterno(
    Track track, {
    bool revisar = false,
    MatchEntry? anterior,
  }) async {
    final consulta = _construirConsulta(track);
    final isrc = track.isrc?.trim();

    // 1. Busqueda por ISRC si la API devolvio `external_ids.isrc`.
    // Si tarda mas de 120 ms en red, adelantamos en paralelo la busqueda por
    // titulo+artista para no pagar dos viajes completos cuando el ISRC no
    // aparece en YouTube Music.
    Future<List<InnertubeTrackCandidate>?>? cancionesAdelantada;
    Future<List<InnertubeTrackCandidate>?> buscarCanciones() =>
        _buscar(consulta, params: kInnertubeSearchSongsParams);
    if (isrc != null && isrc.isNotEmpty) {
      Timer? adelanto;
      if (consulta.isNotEmpty) {
        adelanto = Timer(const Duration(milliseconds: 120), () {
          cancionesAdelantada = buscarCanciones();
        });
      }
      final _Puntuada? porIsrc;
      try {
        // Un resultado exacto por ISRC que cumple duracion (+/-15s) y no cae en
        // palabras prohibidas recibe prima de certeza.
        porIsrc = _mejor(
          _puntuar(track, await _buscar('"$isrc"', params: null), prima: 35),
          umbral: 30,
        );
      } finally {
        adelanto?.cancel();
      }
      if (porIsrc != null) {
        if (cancionesAdelantada != null) {
          unawaited(cancionesAdelantada!.catchError((_) => null));
        }
        return _guardar(track, _entrada(track, porIsrc, revisada: revisar));
      }
    }

    if (consulta.isEmpty) return null;

    // 2. Filtro especifico Songs en WEB_REMIX.
    final canciones = await (cancionesAdelantada ?? buscarCanciones());
    var mejor = _mejor(_puntuar(track, canciones));
    if (mejor != null &&
        mejor.puntos >= (revisar ? kConfianzaSegura : 45)) {
      return _guardar(track, _entrada(track, mejor));
    }

    // 3. Respaldo sin filtro (conciertos declarados o bandas sonoras).
    final general = await _buscar(consulta, params: null);
    if (revisar && (canciones != null || general != null)) {
      return _contrastar(track, canciones ?? const [], general ?? const [], anterior);
    }
    final otra = _mejor(_puntuar(track, general));
    if (mejor == null || (otra != null && otra.puntos > mejor.puntos)) {
      mejor = otra;
    }
    return mejor == null ? null : _guardar(track, _entrada(track, mejor));
  }

  /// Entre varias versiones parecidas, el título y la duración no bastan. Se
  /// tiene en cuenta cuál pone YouTube primero y qué letra lleva cada una.
  Future<MatchEntry?> _contrastar(
    Track track,
    List<InnertubeTrackCandidate> canciones,
    List<InnertubeTrackCandidate> general,
    MatchEntry? anterior,
  ) async {
    final vistos = <String>{};
    final todos = [
      for (final c in [...general, ...canciones])
        if (vistos.add(c.videoId)) c,
    ];
    final primero = general.firstOrNull?.videoId;
    var versiones = [
      for (final v in _puntuar(track, todos))
        (
          candidato: v.candidato,
          puntos: v.puntos + (v.candidato.videoId == primero ? 15 : 0),
        ),
      if (anterior != null && !vistos.contains(anterior.videoId))
        (candidato: _comoCandidato(anterior), puntos: anterior.confidence),
    ];
    // Nada coincide por el título: la letra todavía puede reconocerla.
    if (versiones.isEmpty) {
      versiones = [
        for (final c in todos)
          if (_mismaVersion(track, c) &&
              track.durationMs > 0 &&
              (c.durationMs ?? 0) > 0 &&
              (track.durationMs - c.durationMs!).abs() <= 15000)
            (candidato: c, puntos: 0),
      ];
    }
    if (versiones.isEmpty) return null;

    final parecidos = await _compararLetras(
      track,
      ([...versiones]..sort((a, b) => b.puntos.compareTo(a.puntos)))
          .take(3)
          .toList(),
    );
    _Puntuada? mejor;
    var coincide = false;
    for (final v in versiones) {
      final p = parecidos[v.candidato.videoId];
      final igual = p != null && p.parecido >= 0.3;
      if (!igual && v.puntos < 35) continue;
      // Otra letra resta, pero no descarta: mejor la más parecida que dejar
      // la canción muda.
      final puntos =
          v.puntos +
          (igual
              ? 40
              : p != null && p.parecido <= 0.1
              ? (p.subtitulos ? -20 : -40)
              : 0);
      if (mejor == null || puntos > mejor.puntos) {
        mejor = (candidato: v.candidato, puntos: puntos);
        coincide = igual;
      }
    }
    if (mejor == null) return null;
    return _guardar(
      track,
      _entrada(track, mejor, revisada: true, porLetra: coincide),
    );
  }

  Future<Map<String, ({double parecido, bool subtitulos})>> _compararLetras(
    Track track,
    List<_Puntuada> versiones,
  ) async {
    final salida = <String, ({double parecido, bool subtitulos})>{};
    Future<void> comparar() async {
      final original = await _letraOriginal!(track);
      if (original == null || original.trim().isEmpty) return;
      await Future.wait([
        for (final v in versiones)
          () async {
            final id = v.candidato.videoId;
            final suya = await _letraDeVideo(id);
            if (suya == null) return;
            final parecido = parecidoDeLetras(original, suya.texto);
            if (parecido == null) return;
            salida[id] = (parecido: parecido, subtitulos: suya.subtitulos);
          }(),
      ]);
    }

    try {
      await comparar().timeout(_topeDeLetras);
    } catch (_) {
      // Sin letra a tiempo se decide con lo demás.
    }
    return Map.of(salida);
  }

  static InnertubeTrackCandidate _comoCandidato(MatchEntry m) =>
      InnertubeTrackCandidate(
        videoId: m.videoId,
        title: m.title,
        channel: m.channel,
        album: m.album,
        durationMs: m.durationMs,
      );

  Future<MatchEntry> _guardar(Track track, MatchEntry entry) async {
    if (track.id.isNotEmpty) await _cache.put(entry);
    return entry;
  }

  Future<List<InnertubeTrackCandidate>?> _buscar(
    String query, {
    required String? params,
  }) async {
    final json = await _postSearch(query, params: params);
    return json == null ? null : parseSearchCandidates(json);
  }

  static List<_Puntuada> _puntuar(
    Track track,
    List<InnertubeTrackCandidate>? candidatos, {
    int prima = 0,
  }) => [
    for (final c in candidatos ?? const <InnertubeTrackCandidate>[])
      if (scoreCandidate(track, c) case final s?)
        (candidato: c, puntos: s + prima),
  ];

  static _Puntuada? _mejor(List<_Puntuada> versiones, {int umbral = 35}) {
    _Puntuada? mejor;
    for (final v in versiones) {
      if (v.puntos >= umbral && (mejor == null || v.puntos > mejor.puntos)) {
        mejor = v;
      }
    }
    return mejor;
  }

  static MatchEntry _entrada(
    Track track,
    _Puntuada version, {
    bool revisada = false,
    bool porLetra = false,
  }) {
    final c = version.candidato;
    return MatchEntry(
      spotifyTrackId: track.id,
      videoId: c.videoId,
      durationMs: c.durationMs,
      title: c.title,
      channel: c.autor,
      // Sin álbum propio se valoró el subtítulo: hay que recordar el mismo
      // dato o la entrada guardada dejaría de cumplir sus condiciones.
      album: c.album.isEmpty ? c.subtitle : c.album,
      confidence: version.puntos,
      verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      isrc: track.isrc,
      revisada: revisada,
      porLetra: porLetra,
    );
  }

  Future<Map<String, dynamic>?> _postSearch(
    String query, {
    String? params,
  }) async {
    if (_searchFn != null) {
      return _searchFn(query, params: params);
    }
    try {
      final resp = await _http
          .post(
            Uri.https('music.youtube.com', '/youtubei/v1/search', const {
              'prettyPrint': 'false',
            }),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Origin': _kWebRemixOrigin,
              'Referer': '$_kWebRemixOrigin/',
              'X-Youtube-Client-Name': '67',
              'X-Youtube-Client-Version': _kWebRemixClientVersion,
              'User-Agent':
                  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
            body: jsonEncode(<String, dynamic>{
              'context': const <String, dynamic>{
                'client': <String, dynamic>{
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _kWebRemixClientVersion,
                  'platform': 'DESKTOP',
                  'hl': 'es',
                  'gl': 'ES',
                },
              },
              'query': query,
              if (params != null && params.isNotEmpty) 'params': params,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic>
          ? decoded
          : (decoded is Map ? decoded.cast<String, dynamic>() : null);
    } catch (_) {
      return null;
    }
  }

  String _construirConsulta(Track track) {
    final titulo = cleanTrackTitle(track.name);
    final artista = track.artists.trim();
    if (titulo.isEmpty) return artista;
    if (artista.isEmpty) return titulo;
    return '$artista $titulo';
  }

  /// Limpia sufijos editoriales de Spotify (`(Remastered 2011)`, `- Deluxe`)
  /// sin mutilar versiones reales como `Live` o `Acoustic`.
  static String cleanTrackTitle(String raw) {
    var t = raw.trim();
    t = t.replaceAll(
      RegExp(
        r'\s*[\(\[]\s*(?:\d{4}\s+)?(?:remaster(?:ed)?|deluxe|expanded|bonus\s+track|anniversary|mono|stereo)[^\)\]]*[\)\]]',
        caseSensitive: false,
      ),
      '',
    );
    t = t.replaceAll(
      RegExp(
        r'\s+-\s+(?:\d{4}\s+)?(?:remaster(?:ed)?|deluxe\s+edition|single\s+version|radio\s+edit).*$',
        caseSensitive: false,
      ),
      '',
    );
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final _grupo = RegExp(r'[\(\[]([^\)\]]*)[\)\]]');
  static final _adorno = RegExp(
    r'^\s*(con|feat|ft|featuring|with|junto a|prod|official|oficial|v[ií]deo|audio|lyrics?|letra|visuali[sz]er|explicit|hd|hq|4k)\b',
    caseSensitive: false,
  );
  static final _colaboracion = RegExp(
    r'\s+(feat|ft|featuring)\b\.?\s.*$',
    caseSensitive: false,
  );

  /// Quita lo que solo cuenta quién colabora o qué clase de vídeo es: «(con
  /// Bad Bunny)», «ft. Cazzu», «(Official Video)». Nunca lo que cambia la
  /// grabación, como «(Remix)» o «(Live with…)».
  static String _sinAdornos(String titulo) {
    final sinGrupos = titulo.replaceAllMapped(_grupo, (m) {
      final dentro = _version(m[1]!);
      return _adorno.hasMatch(m[1]!) &&
              !_palabrasProhibidas.any((p) => _contiene(dentro, p))
          ? ' '
          : m[0]!;
    });
    final corto = sinGrupos.replaceFirst(_colaboracion, '').trim();
    return corto.isEmpty ? titulo : corto;
  }

  static final _letraODigito = RegExp(r'[\p{L}\p{N}\s]', unicode: true);

  static String normalizeText(String input) {
    final sb = StringBuffer();
    for (final rune in input.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _diacriticos[ch];
      if (mapped != null) {
        sb.write(mapped);
      } else if (_letraODigito.hasMatch(ch)) {
        sb.write(ch);
      } else {
        sb.write(' ');
      }
    }
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int? parseDurationMs(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim();
    final match = RegExp(r'^(\d{1,2}:)?(\d{1,2}):(\d{2})$').firstMatch(clean);
    if (match == null) return null;
    final h = match.group(1) != null
        ? int.parse(match.group(1)!.replaceAll(':', ''))
        : 0;
    final m = int.parse(match.group(2)!);
    final s = int.parse(match.group(3)!);
    if (m >= 60 || s >= 60) return null;
    return Duration(hours: h, minutes: m, seconds: s).inMilliseconds;
  }

  static bool compatible(Track t, MatchEntry m) {
    if (t.isrc != null && m.isrc != null && t.isrc != m.isrc) return false;
    return m.porLetra || scoreCandidate(t, _comoCandidato(m)) != null;
  }

  /// Las primeras versiones del buscador aceptaban lo primero que saliese, y en
  /// las descargas quedan canciones que no tienen nada que ver con la pedida.
  static bool esOtraCancion(Track t, MatchEntry m) {
    if (t.isEpisode) return false;
    // Las que elige el usuario llevan 100 y no guardan el ISRC.
    if ((m.confidence == 100 && m.isrc == null) || compatible(t, m)) {
      return false;
    }
    Set<String> palabras(String titulo) => normalizeText(
      cleanTrackTitle(_sinAdornos(titulo)),
    ).split(' ').where((p) => p.isNotEmpty).toSet();
    final pedidas = palabras(t.name);
    final guardadas = palabras(m.title);
    if (pedidas.isEmpty || guardadas.isEmpty) return false;
    return pedidas.intersection(guardadas).length * 2 <
        min(pedidas.length, guardadas.length);
  }

  static bool _contiene(String texto, String termino) =>
      termino.isNotEmpty && ' $texto '.contains(' $termino ');

  static bool _mismaDuracion(Track t, InnertubeTrackCandidate c) =>
      t.durationMs > 0 &&
      (c.durationMs ?? 0) > 0 &&
      (t.durationMs - c.durationMs!).abs() <= 5000;

  static String _version(String texto) => normalizeText(texto)
      .replaceAll(RegExp(r'\b(en vivo|en directo)\b'), 'live')
      .replaceAll(RegExp(r'\b(acustico|acustica)\b'), 'acoustic');

  /// Ni un directo por el original ni el original por un remix.
  static bool _mismaVersion(Track track, InnertubeTrackCandidate candidate) {
    final original = _version(track.name);
    final variante = _version(candidate.title);
    final album = _version(track.album);
    final otroAlbum = _version(
      candidate.album.isEmpty ? candidate.subtitle : candidate.album,
    );
    for (final palabra in _palabrasProhibidas) {
      final pedida = _contiene(original, palabra);
      final encontrada = _contiene(variante, palabra);
      if (pedida && !encontrada && !_contiene(otroAlbum, palabra)) {
        // YouTube suele omitir «Radio Edit»: con la misma duración es la misma.
        if (palabra != 'radio edit' || !_mismaDuracion(track, candidate)) {
          return false;
        }
      }
      if (!pedida &&
          !_contiene(album, palabra) &&
          (encontrada || _contiene(otroAlbum, palabra))) {
        return false;
      }
    }
    return true;
  }

  /// Duración y tipo de resultado sólo desempatan coincidencias plausibles.
  /// Una búsqueda por ISRC tampoco garantiza que cada fila sea esa grabación.
  static int? scoreCandidate(Track track, InnertubeTrackCandidate candidate) {
    if (track.isEpisode || !_mismaVersion(track, candidate)) return null;
    // El recinto y el año de un directo pueden aparecer sólo en una ficha.
    String titulo(String nombre) => _version(
      cleanTrackTitle(_sinAdornos(nombre)),
    ).replaceFirst(RegExp(r' live (?:at|on|in|from|en) .+$'), ' live');
    final spTitulo = titulo(track.name);
    final ytTitulo = titulo(candidate.title);
    if (spTitulo.isEmpty || ytTitulo.isEmpty) return null;
    final artistas = [
      for (final nombre in track.listaDeArtistas.isNotEmpty
          ? track.listaDeArtistas.map((a) => a.name)
          : track.artists.split(','))
        if (normalizeText(nombre) case final n when n.isNotEmpty) n,
    ];
    final autores = normalizeText(candidate.autor);
    // En una colaboración YouTube puede firmar con cualquiera de sus artistas.
    final autor = artistas.firstWhere(
      (a) => _contiene(autores, a) || ytTitulo.startsWith('$a '),
      orElse: () => '',
    );
    if (artistas.isNotEmpty && autor.isEmpty) {
      return null;
    }
    if (spTitulo != ytTitulo) {
      final limpio = ytTitulo
          .replaceAll(
            RegExp(
              r'\b(official (music )?(video|audio)|lyrics?|visualizer|audio oficial|video oficial)\b',
            ),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final sinArtista = autor.isNotEmpty && limpio.startsWith('$autor ')
          ? limpio.substring(autor.length + 1)
          : limpio;
      if (spTitulo != sinArtista &&
          (_tokenOverlap(spTitulo, sinArtista) < 0.8 ||
              _tokenOverlap(sinArtista, spTitulo) < 0.65)) {
        return null;
      }
    }
    if (track.durationMs > 0 &&
        (candidate.durationMs ?? 0) > 0 &&
        (track.durationMs - candidate.durationMs!).abs() > 15000) {
      return null;
    }

    var score = 0;

    // 1. Duracion (+/-15s ya garantizado arriba).
    if (track.durationMs > 0 &&
        candidate.durationMs != null &&
        candidate.durationMs! > 0) {
      final diffSec = (track.durationMs - candidate.durationMs!).abs() / 1000.0;
      if (diffSec <= 3.0) {
        score += 40;
      } else if (diffSec <= 5.0) {
        score += 25;
      } else if (diffSec <= 10.0) {
        score += 5;
      }
    } else {
      // Sin duracion comparable en la fila, neutral pero prudente.
      score += 10;
    }

    // 2. Autoridad de tipo cancion o canal Art Track `- Topic`.
    final channelLower = candidate.channel.toLowerCase();
    final subtitleLower = candidate.subtitle.toLowerCase();
    if (candidate.isSong ||
        channelLower.endsWith('- topic') ||
        subtitleLower.startsWith('canción') ||
        subtitleLower.startsWith('cancion') ||
        subtitleLower.startsWith('song')) {
      score += 30;
    } else if (candidate.isOfficialVideo) {
      score += 15;
    }

    // 3. Similitud de titulo.
    score += spTitulo == ytTitulo ? 30 : 20;
    if (autor.isNotEmpty && _contiene(autores, autor)) score += 25;

    // 4. Coincidencia de album.
    final spAlbum = normalizeText(track.album);
    final ytAlbum = normalizeText('${candidate.album} ${candidate.subtitle}');
    if (spAlbum.isNotEmpty && ytAlbum.contains(spAlbum)) {
      score += 15;
    }

    // 5. YouTube Music tiene a menudo la canción original y otra censurada.
    if (track.explicit && candidate.isSong && !candidate.explicit) {
      score = max(score - 20, min(score, 45));
    }

    return score;
  }

  static bool _esExplicita(dynamic insignias) =>
      insignias is List &&
      insignias.whereType<Map>().any(
        (i) =>
            i['musicInlineBadgeRenderer']?['icon']?['iconType'] ==
            'MUSIC_EXPLICIT_BADGE',
      );

  static double _tokenOverlap(String a, String b) {
    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final comunes = ta.intersection(tb).length;
    return comunes / ta.length;
  }

  /// Extrae candidatos `musicResponsiveListItemRenderer` y `musicCardShelfRenderer`
  /// de una respuesta JSON `WEB_REMIX`.
  static List<InnertubeTrackCandidate> parseSearchCandidates(
    Map<String, dynamic> json,
  ) {
    final sl = _sectionList(json);
    if (sl == null) return const <InnertubeTrackCandidate>[];
    final contents = sl['contents'];
    if (contents is! List) return const <InnertubeTrackCandidate>[];

    final salida = <InnertubeTrackCandidate>[];
    for (final c in contents) {
      if (c is! Map) continue;
      final m = c.cast<String, dynamic>();
      if (m['musicCardShelfRenderer'] is Map) {
        final card = (m['musicCardShelfRenderer'] as Map)
            .cast<String, dynamic>();
        final top = _parsearCardShelfTop(card);
        if (top != null) salida.add(top);
        final inner = card['contents'];
        if (inner is List) {
          for (final item in inner) {
            final parsed = _parsearResponsiveRow(item);
            if (parsed != null) salida.add(parsed);
          }
        }
      } else if (m['musicShelfRenderer'] is Map) {
        final shelf = (m['musicShelfRenderer'] as Map).cast<String, dynamic>();
        final rows = shelf['contents'];
        if (rows is List) {
          for (final row in rows) {
            final parsed = _parsearResponsiveRow(row);
            if (parsed != null) salida.add(parsed);
          }
        }
      } else if (m['itemSectionRenderer'] is Map) {
        final rows = (m['itemSectionRenderer'] as Map)['contents'];
        if (rows is List) {
          for (final sub in rows) {
            if (sub is Map && sub['musicShelfRenderer'] is Map) {
              final shelfRows = (sub['musicShelfRenderer'] as Map)['contents'];
              if (shelfRows is List) {
                for (final row in shelfRows) {
                  final parsed = _parsearResponsiveRow(row);
                  if (parsed != null) salida.add(parsed);
                }
              }
            }
          }
        }
      }
    }
    return salida;
  }

  static Map<String, dynamic>? _sectionList(Map<String, dynamic> json) {
    final contents = json['contents'];
    if (contents is! Map) return null;
    if (contents['sectionListRenderer'] is Map) {
      return (contents['sectionListRenderer'] as Map).cast<String, dynamic>();
    }
    final tabbed = contents['tabbedSearchResultsRenderer'];
    if (tabbed is Map && tabbed['tabs'] is List) {
      final tabs = tabbed['tabs'] as List;
      for (final t in tabs) {
        final tr = t is Map ? t['tabRenderer'] : null;
        if (tr is Map && (tr['selected'] == true || tabs.length == 1)) {
          final content = tr['content'];
          if (content is Map && content['sectionListRenderer'] is Map) {
            return (content['sectionListRenderer'] as Map)
                .cast<String, dynamic>();
          }
        }
      }
    }
    return null;
  }

  static InnertubeTrackCandidate? _parsearCardShelfTop(
    Map<String, dynamic> card,
  ) {
    final title = _textoRuns(card['title']);
    if (title.isEmpty) return null;

    String? videoId;
    String? videoType;
    final onTap = card['onTap'];
    if (onTap is Map && onTap['watchEndpoint'] is Map) {
      final w = onTap['watchEndpoint'] as Map;
      videoId = w['videoId']?.toString();
      videoType =
          w['watchEndpointMusicSupportedConfigs']?['watchEndpointMusicConfig']?['musicVideoType']
              ?.toString();
    }
    if ((videoId == null || videoId.isEmpty) && card['buttons'] is List) {
      for (final b in card['buttons'] as List) {
        final br = b is Map ? b['buttonRenderer'] : null;
        final cmd = br is Map ? br['command'] : null;
        final w = cmd is Map ? cmd['watchEndpoint'] : null;
        if (w is Map && w['videoId'] != null) {
          videoId = w['videoId'].toString();
          videoType ??=
              w['watchEndpointMusicSupportedConfigs']?['watchEndpointMusicConfig']?['musicVideoType']
                  ?.toString();
          break;
        }
      }
    }
    if (videoId == null || videoId.isEmpty) return null;

    final subtitle = _textoRuns(card['subtitle']);
    final duracionMs = _extraerDuracionDeTexto(subtitle);
    return InnertubeTrackCandidate(
      videoId: videoId,
      title: title,
      channel: '',
      durationMs: duracionMs,
      isSong: videoType == 'MUSIC_VIDEO_TYPE_ATV',
      isOfficialVideo: videoType == 'MUSIC_VIDEO_TYPE_OMV',
      explicit: _esExplicita(card['subtitleBadges']),
      subtitle: subtitle,
    );
  }

  static InnertubeTrackCandidate? _parsearResponsiveRow(dynamic raw) {
    if (raw is! Map) return null;
    final m = raw['musicResponsiveListItemRenderer'] is Map
        ? (raw['musicResponsiveListItemRenderer'] as Map)
              .cast<String, dynamic>()
        : raw.cast<String, dynamic>();
    final flexCols = m['flexColumns'];
    if (flexCols is! List || flexCols.isEmpty) return null;

    String? videoId = m['playlistItemData']?['videoId']?.toString();
    String? videoType;
    void revisarWatch(dynamic watch) {
      if (watch is! Map) return;
      final vid = watch['videoId']?.toString().trim();
      if (vid != null && vid.isNotEmpty) videoId ??= vid;
      final vt =
          watch['watchEndpointMusicSupportedConfigs']?['watchEndpointMusicConfig']?['musicVideoType']
              ?.toString();
      if (vt != null && vt.isNotEmpty) videoType ??= vt;
    }

    final navRaiz = m['navigationEndpoint'];
    if (navRaiz is Map) revisarWatch(navRaiz['watchEndpoint']);
    final overlay =
        m['overlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint'];
    if (overlay is Map) revisarWatch(overlay['watchEndpoint']);

    var titulo = '';
    final partesSub = <String>[];
    final artistas = <String>[];
    var album = '';

    for (var i = 0; i < flexCols.length; i++) {
      final col = flexCols[i] is Map
          ? (flexCols[i] as Map)['musicResponsiveListItemFlexColumnRenderer']
          : null;
      if (col is! Map) continue;
      final textNode = col['text'];
      if (textNode is! Map) continue;
      final runs = textNode['runs'];
      final buf = StringBuffer();
      if (runs is List) {
        for (final r in runs) {
          if (r is! Map) continue;
          final txt = r['text']?.toString() ?? '';
          buf.write(txt);
          final nav = r['navigationEndpoint'];
          if (nav is! Map) continue;
          revisarWatch(nav['watchEndpoint']);
          final browse = nav['browseEndpoint'];
          if (browse is Map) {
            final bid = browse['browseId']?.toString() ?? '';
            final pageType =
                browse['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
                    ?.toString();
            final limpio = txt.trim();
            if (limpio.isEmpty) continue;
            if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' || bid.startsWith('UC')) {
              artistas.add(limpio);
            } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
                bid.startsWith('MPREb_')) {
              if (album.isEmpty) album = limpio;
            }
          }
        }
      }
      final colTxt = buf.toString().trim();
      if (i == 0) {
        titulo = colTxt.isNotEmpty ? colTxt : _textoRuns(textNode);
      } else if (colTxt.isNotEmpty) {
        partesSub.add(colTxt);
      }
    }

    if (videoId == null || videoId!.isEmpty || titulo.isEmpty) return null;

    int? duracionMs;
    final fixedCols = m['fixedColumns'];
    if (fixedCols is List) {
      for (final fc in fixedCols) {
        final fcr = fc is Map
            ? fc['musicResponsiveListItemFixedColumnRenderer']
            : null;
        final txt = _textoRuns(fcr is Map ? fcr['text'] : null);
        duracionMs = parseDurationMs(txt);
        if (duracionMs != null) break;
      }
    }

    final subtitle = partesSub.join(' • ');
    duracionMs ??= _extraerDuracionDeTexto(subtitle);

    final channel = artistas.isNotEmpty ? artistas.first : '';
    final isSong =
        videoType == 'MUSIC_VIDEO_TYPE_ATV' ||
        (videoType == null && artistas.isNotEmpty && album.isNotEmpty);

    return InnertubeTrackCandidate(
      videoId: videoId!,
      title: titulo,
      channel: channel,
      artists: List<String>.unmodifiable(artistas),
      album: album,
      durationMs: duracionMs,
      isSong: isSong,
      isOfficialVideo: videoType == 'MUSIC_VIDEO_TYPE_OMV',
      explicit: _esExplicita(m['badges']),
      subtitle: subtitle,
    );
  }

  static int? _extraerDuracionDeTexto(String text) {
    final matches = RegExp(r'\b(\d{1,2}:\d{2}(?::\d{2})?)\b').allMatches(text);
    for (final m in matches.toList().reversed) {
      final parsed = parseDurationMs(m.group(1));
      if (parsed != null) return parsed;
    }
    return null;
  }

  static String _textoRuns(dynamic node) {
    if (node is! Map) return '';
    final simple = node['simpleText']?.toString().trim();
    if (simple != null && simple.isNotEmpty) return simple;
    final runs = node['runs'];
    if (runs is! List) return '';
    final sb = StringBuffer();
    for (final r in runs) {
      if (r is Map && r['text'] != null) sb.write(r['text'].toString());
    }
    return sb.toString().trim();
  }
}

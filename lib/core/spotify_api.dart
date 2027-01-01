import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'auth.dart';
import 'idiomas_spotify.dart';
import 'models.dart';
import 'podcasts.dart';
import 'spotify_pathfinder.dart';
import 'track_catalog.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);

  bool get isDeviceNotFound => status == 404;

  bool get isForbidden => status == 403;

  bool get isPlaybackRestriction =>
      isForbidden && message.toLowerCase().contains('restriction violated');

  bool get isPremiumRequired {
    if (!isForbidden) return false;
    final lower = message.toLowerCase();
    // Las restricciones de la app de desarrollo no indican el plan del oyente.
    if (lower.contains('owner of the app')) return false;
    final pidePremium = lower.contains('premium') &&
        (lower.contains('required') ||
            lower.contains('necesit') ||
            lower.contains('exclusiv') ||
            lower.contains('only available'));
    return pidePremium ||
        lower.contains('premium_required') ||
        lower.contains('non-premium') ||
        lower.contains('not premium');
  }

  @override
  String toString() => message;
}

typedef _Perfil = ({
  Artist? artist,
  List<Track> topTracks,
  List<Album> albums,
  List<Artist> relacionados,
  List<Album> apareceEn,
});

class SpotifyApi {
  SpotifyApi(
    this.auth, {
    http.Client? cliente,
    String Function()? localeEfectivo,
    Future<void> Function(Duration)? esperar,
    TrackCatalog? catalog,
  })  : _http = cliente ?? http.Client(),
        _httpPropio = cliente == null,
        _localeEfectivo = localeEfectivo ?? localeSpotifyDesdePc,
        _esperar = esperar ?? Future<void>.delayed,
        catalog = catalog ?? TrackCatalog();

  final SpotifyAuth auth;
  final TrackCatalog catalog;
  final http.Client _http;
  final bool _httpPropio;
  final String Function() _localeEfectivo;
  final Future<void> Function(Duration) _esperar;

  SpotifyPathfinderClient? _pathfinderInst;
  Future<({List<Track> tracks, List<Album> albums, List<Artist> artists, List<Playlist> playlists})>? _homeInFlight;
  ({
    DateTime fetchedAt,
    ({List<Track> tracks, List<Album> albums, List<Artist> artists, List<Playlist> playlists}) data,
  })? _homeCache;

  SpotifyPathfinderClient get _pathfinder => _pathfinderInst ??= SpotifyPathfinderClient(
        client: _http,
        getUserWebToken: auth.webCatalogAccessToken,
        getClientToken: () => auth.clientToken,
        getClientTokenExpiresAt: () => auth.clientTokenExpiresAt,
        saveClientToken: auth.saveClientToken,
        getClientId: () => auth.webClientId,
        getClientVersion: () => auth.clientVersion,
        metadata: auth.webMetadata,
      );

  bool get _usarWebDirecto => auth.isWebSession;

  final Map<String, ({DateTime en, Future<_Perfil> futuro})> _perfilesArtista =
      {};

  /// La página de artista pide perfil, populares, discos, singles, "aparece en"
  /// y relacionados: todo sale de la misma consulta, así que se hace una vez.
  Future<_Perfil> _perfilDeArtista(String id) {
    final previo = _perfilesArtista[id];
    if (previo != null &&
        DateTime.now().difference(previo.en) < const Duration(minutes: 5)) {
      return previo.futuro;
    }
    final futuro = _pathfinder.artistOverview(id);
    _perfilesArtista[id] = (en: DateTime.now(), futuro: futuro);
    // Un fallo no se queda en caché: el siguiente intento vuelve a consultar.
    futuro.then<void>((_) {}, onError: (Object _) {
      if (_perfilesArtista[id]?.futuro == futuro) _perfilesArtista.remove(id);
    });
    if (_perfilesArtista.length > 40) {
      _perfilesArtista.remove(_perfilesArtista.keys.first);
    }
    return futuro;
  }

  void limpiarCacheHomeWeb() {
    _homeCache = null;
    _homeInFlight = null;
  }

  Future<T> _conRespaldoWeb<T>({
    required Future<T> Function() rest,
    required Future<T> Function() pathfinder,
    bool requiereCuentaWebPara403 = true,
    bool respaldar404 = false,
  }) async {
    if (_usarWebDirecto) {
      try {
        return await pathfinder();
      } on SpotifyPathfinderException catch (pfErr) {
        if (pfErr.requiereLoginWeb) {
          auth.markWebCatalogRequired(true);
        }
        throw ApiException(pfErr.status, pfErr.message);
      }
    }
    try {
      return await rest();
    } on ApiException catch (e) {
      if (!e.isForbidden && !(respaldar404 && e.status == 404)) rethrow;
      if (auth.hasWebCatalog || !requiereCuentaWebPara403) {
        try {
          final res = await pathfinder();
          if (auth.hasWebCatalog) auth.markWebCatalogRequired(false);
          return res;
        } on SpotifyPathfinderException catch (pfErr) {
          if (pfErr.requiereLoginWeb &&
              (requiereCuentaWebPara403 || auth.hasWebCatalog)) {
            auth.markWebCatalogRequired(true);
          }
          if (!auth.hasWebCatalog) throw e;
          throw ApiException(pfErr.status, pfErr.message);
        }
      }
      auth.markWebCatalogRequired(true);
      rethrow;
    }
  }

  Future<({List<Track> tracks, List<Album> albums, List<Artist> artists, List<Playlist> playlists})>
      _obtenerHomePathfinder({bool allowAnonymousFallback = false}) async {
    final cache = _homeCache;
    if (cache != null &&
        DateTime.now().difference(cache.fetchedAt) < const Duration(seconds: 25)) {
      return cache.data;
    }
    final pending = _homeInFlight;
    if (pending != null) return pending;

    final tarea = () async {
      final data = await _pathfinder.homeSections(
        allowAnonymousFallback: allowAnonymousFallback,
      );
      _homeCache = (fetchedAt: DateTime.now(), data: data);
      catalog.registrarTodas(data.tracks);
      return data;
    }();
    _homeInFlight = tarea;
    try {
      return await tarea;
    } finally {
      if (identical(_homeInFlight, tarea)) _homeInFlight = null;
    }
  }

  void close() {
    if (_httpPropio) _http.close();
  }

  static const _base = 'api.spotify.com';

  static const _plazo = Duration(seconds: 20);

  static const _esperaMaximaEn429 = Duration(seconds: 10);

  static const List<Duration> _esperasTransitorias = [
    Duration(milliseconds: 250),
    Duration(milliseconds: 600),
    Duration(milliseconds: 1200),
  ];

  static bool _esMetodoIdempotente(String method) =>
      method == 'GET' || method == 'HEAD';

  static bool _esEstadoTransitorio(int status) =>
      status == 408 ||
      status == 500 ||
      status == 502 ||
      status == 503 ||
      status == 504;

  Duration _esperaParaTransitorio(http.Response res, int indice) {
    final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
    if (retryAfter != null && retryAfter >= 0 && retryAfter <= 5) {
      return Duration(seconds: retryAfter);
    }
    return _esperasTransitorias[indice];
  }

  final Map<String, DateTime> _penalizadas = {};

  /// Frenos cortos (Retry-After de pocos segundos) en `/me/player`. No son
  /// la cuota agotada del Modo Desarrollo: solo piden espaciar las órdenes,
  /// así que no se anuncian como tal.
  final Map<String, DateTime> _frenosCortos = {};

  /// Aviso cuando Spotify frena unos segundos las órdenes de reproducción.
  static const String avisoFrenoReproduccion =
      'Spotify pide ir más despacio: espera un par de segundos entre cambios '
      'de canción.';

  static bool _esFamiliaReproduccion(String path) =>
      _familia(path) == '/me/player';

  static String _familia(String path) {
    final tramos = path.split('/').where((t) => t.isNotEmpty).toList();
    if (tramos.isEmpty) return '/';
    if (tramos.first == 'me' && tramos.length >= 2) {
      return '/${tramos.take(2).join('/')}';
    }
    return '/${tramos.first}';
  }

  Duration? esperaDe(String path) {
    final familia = _familia(path);
    final hasta = _penalizadas[familia];
    if (hasta != null) {
      final queda = hasta.difference(DateTime.now());
      if (!queda.isNegative) return queda;
      _penalizadas.remove(familia);
    }
    return null;
  }

  /// Tiempo que queda de un freno corto sobre [path], si lo hay.
  Duration? frenoCortoDe(String path) {
    final familia = _familia(path);
    final hasta = _frenosCortos[familia];
    if (hasta == null) return null;
    final queda = hasta.difference(DateTime.now());
    if (!queda.isNegative) return queda;
    _frenosCortos.remove(familia);
    return null;
  }

  bool get reproduccionLimitada => esperaDe('/me/player') != null;

  String? get avisoDeCuota {
    _penalizadas.removeWhere((_, hasta) => hasta.isBefore(DateTime.now()));
    if (_penalizadas.isEmpty) return null;

    final hasta = _penalizadas.values.reduce((a, b) => a.isAfter(b) ? a : b);
    final h = hasta.hour.toString().padLeft(2, '0');
    final m = hasta.minute.toString().padLeft(2, '0');
    final quedan = hasta.difference(DateTime.now());
    final cuanto = quedan.inHours >= 1
        ? '${quedan.inHours} h ${quedan.inMinutes % 60} min'
        : '${quedan.inMinutes} min';

    final alcance = reproduccionLimitada
        ? 'Spotify ha agotado la cuota de peticiones de la app'
        : 'Spotify ha agotado la cuota de buscar y navegar (la reproducción '
            'sigue funcionando)';
    return '$alcance. Vuelve sobre las $h:$m (en $cuanto). Es el límite del '
        'Modo Desarrollo y se recupera solo.';
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool retryOn401 = true,
    int reintentosTransitorios = 3,
    int reintentos429 = 3,
    void Function(int ms)? alMedirRespuesta,
  }) async {
    if (esperaDe(path) != null) throw ApiException(429, avisoDeCuota ?? '');
    if (frenoCortoDe(path) != null) {
      throw ApiException(429, avisoFrenoReproduccion);
    }

    final token = await auth.accessToken();
    final uri = Uri.https(_base, '/v1$path', query);
    final req = http.Request(method, uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept-Language'] =
          localeParaAcceptLanguage(_localeEfectivo());
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    Future<dynamic> reintentar(Duration espera, {bool es429 = false}) async {
      await _esperar(espera);
      return _request(
        method,
        path,
        query: query,
        body: body,
        retryOn401: retryOn401,
        reintentosTransitorios:
            es429 ? reintentosTransitorios : reintentosTransitorios - 1,
        reintentos429: es429 ? reintentos429 - 1 : reintentos429,
        alMedirRespuesta: alMedirRespuesta,
      );
    }

    final cronometro = alMedirRespuesta == null ? null : (Stopwatch()..start());
    final http.Response res;
    try {
      final streamed = await _http.send(req).timeout(
            _plazo,
            onTimeout: () => throw ApiException(
                408, 'Spotify no contestó a $method /v1$path en ${_plazo.inSeconds} s.'),
          );
      res = await http.Response.fromStream(streamed).timeout(
            _plazo,
            onTimeout: () => throw ApiException(
                408, 'Spotify cortó la respuesta de $method /v1$path.'),
          );
    } on Exception catch (e) {
      final esTimeout = e is ApiException && e.status == 408;
      final esRed = e is SocketException || e is http.ClientException;
      if ((esTimeout || esRed) &&
          _esMetodoIdempotente(method) &&
          reintentosTransitorios > 0) {
        final idx = _esperasTransitorias.length - reintentosTransitorios;
        return reintentar(_esperasTransitorias[idx]);
      }
      rethrow;
    }

    if (res.statusCode == 401 && retryOn401) {
      await auth.forceRefresh(tokenFallido: token);
      return _request(
        method,
        path,
        query: query,
        body: body,
        retryOn401: false,
        reintentosTransitorios: reintentosTransitorios,
        reintentos429: reintentos429,
        alMedirRespuesta: alMedirRespuesta,
      );
    }
    if (res.statusCode == 429) {
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 3;
      // Las órdenes de reproducción no se reintentan tras dormir: un «siguiente»
      // que llega 4 s tarde ya no es lo que el usuario quiere y, apiladas con
      // las nuevas, alargan el bloqueo de /me/player. Se frena la familia el
      // tiempo pedido y la siguiente orden del usuario sale limpia.
      if (_esFamiliaReproduccion(path) &&
          wait <= _esperaMaximaEn429.inSeconds) {
        _frenosCortos[_familia(path)] =
            DateTime.now().add(Duration(seconds: wait < 1 ? 1 : wait));
        throw ApiException(429, avisoFrenoReproduccion);
      }
      if (wait > _esperaMaximaEn429.inSeconds || reintentos429 <= 0) {
        _penalizadas[_familia(path)] =
            DateTime.now().add(Duration(seconds: wait));
        throw ApiException(429, avisoDeCuota ?? '');
      }
      return reintentar(Duration(seconds: wait + 1), es429: true);
    }
    if (res.statusCode == 410) {
      throw ApiException(
        410,
        'Spotify ha retirado temporalmente esta parte de la API (410). Suele ir '
        'con la cuota agotada del Modo Desarrollo y se recupera solo; mientras '
        'tanto, la reproducción sigue funcionando.',
      );
    }
    if (_esEstadoTransitorio(res.statusCode) &&
        _esMetodoIdempotente(method) &&
        reintentosTransitorios > 0) {
      final idx = _esperasTransitorias.length - reintentosTransitorios;
      return reintentar(_esperaParaTransitorio(res, idx));
    }
    _penalizadas.remove(_familia(path));
    _frenosCortos.remove(_familia(path));
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _extractMessage(res));
    }
    if (res.statusCode == 204 || res.bodyBytes.isEmpty) return null;

    if (!_looksLikeJson(res)) return null;

    try {
      final text = utf8.decode(res.bodyBytes);
      if (text.trim().isEmpty) return null;
      final decoded = jsonDecode(text);
      if (cronometro != null) alMedirRespuesta!(cronometro.elapsedMilliseconds);
      return decoded;
    } on FormatException catch (e) {
      final preview = String.fromCharCodes(res.bodyBytes.take(120))
          .replaceAll(RegExp(r'\s+'), ' ');
      throw ApiException(
        res.statusCode,
        'Respuesta no válida de $method /v1$path (HTTP ${res.statusCode}, '
        'content-type: ${res.headers['content-type'] ?? 'ninguno'}): ${e.message}\n'
        'Empieza por: $preview',
      );
    }
  }

  static bool _looksLikeJson(http.Response res) {
    final type = res.headers['content-type'];
    if (type != null && type.contains('json')) return true;
    if (type != null && type.isNotEmpty) return false;
    for (final b in res.bodyBytes) {
      if (b == 0x20 || b == 0x09 || b == 0x0a || b == 0x0d) continue;
      return b == 0x7b || b == 0x5b;
    }
    return false;
  }

  String _extractMessage(http.Response res) {
    try {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final err = j['error'];
      if (err is Map && err['message'] is String) return err['message'] as String;
    } catch (_) {}
    if (res.statusCode == 503) {
      return 'Spotify no está disponible temporalmente (HTTP 503)';
    }
    return 'HTTP ${res.statusCode}';
  }

  /// El catálogo web vinculado puede pertenecer a otra cuenta. Solo la
  /// sesión elegida para reproducir determina si hay que usar el modo Free.
  Future<Map<String, dynamic>> perfilReproduccion() async {
    if (auth.isWebSession) return {...await me(), 'product': 'free'};
    return (await _request('GET', '/me')) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> me() async {
    if (_usarWebDirecto) {
      try {
        final j = (await _request('GET', '/me')) as Map<String, dynamic>;
        auth.markWebCatalogRequired(false);
        return j;
      } on ApiException catch (e) {
        if (!e.isForbidden) rethrow;
        return _perfilWeb();
      }
    }
    return _conRespaldoWeb(
      rest: () async => (await _request('GET', '/me')) as Map<String, dynamic>,
      pathfinder: _perfilWeb,
    );
  }

  /// Perfil por Pathfinder. Si no trae el plan, se pregunta aparte a
  /// `accountAttributes`; si tampoco lo dice, el perfil va sin `product`.
  Future<Map<String, dynamic>> _perfilWeb() async {
    final perfil = await _pathfinder.meProfile();
    if (perfil['product'] != null) return perfil;
    final producto = await _pathfinder.productoDeCuenta();
    return producto == null ? perfil : {...perfil, 'product': producto};
  }

  Future<Playback?> playbackState() async {
    var idaYVueltaMs = 0;
    final j = await _request(
      'GET',
      '/me/player',
      query: const {'additional_types': 'track,episode'},
      alMedirRespuesta: (ms) => idaYVueltaMs = ms,
    ) as Map<String, dynamic>?;
    if (j == null) return null;
    final estado = Playback.fromJson(j);
    final pista = estado.track;
    if (!estado.isPlaying || j['progress_ms'] == null || pista == null ||
        pista.durationMs <= 0) {
      return estado;
    }
    // timestamp en esta respuesta indica el último cambio de estado.
    // Estimamos el viaje de vuelta con la mitad del tiempo de esta petición.
    final viajeDeVuelta = (idaYVueltaMs ~/ 2).clamp(0, 450);
    return estado.copyWith(
      progressMs: (estado.progressMs + viajeDeVuelta).clamp(0, pista.durationMs),
    );
  }

  Future<List<Device>> devices() async {
    final j = await _request('GET', '/me/player/devices') as Map<String, dynamic>;
    return ((j['devices'] as List<dynamic>?) ?? const [])
        .map((d) => Device.fromJson(d as Map<String, dynamic>))
        .toList();
  }

  Future<void> transfer(String deviceId, {bool play = false}) => _request(
        'PUT',
        '/me/player',
        body: {'device_ids': [deviceId], 'play': play},
      );

  Future<void> play({
    String? deviceId,
    String? contextUri,
    List<String>? uris,
    int? offsetPosition,
    String? offsetUri,
    int? positionMs,
  }) {
    final body = <String, dynamic>{};
    if (contextUri != null) body['context_uri'] = contextUri;
    if (uris != null) body['uris'] = uris;
    if (offsetPosition != null) body['offset'] = {'position': offsetPosition};
    if (offsetUri != null) body['offset'] = {'uri': offsetUri};
    if (positionMs != null) body['position_ms'] = positionMs;
    return _request(
      'PUT',
      '/me/player/play',
      query: deviceId == null ? null : {'device_id': deviceId},
      body: body.isEmpty ? null : body,
    );
  }

  Future<void> pause() => _request('PUT', '/me/player/pause');
  Future<void> next() => _request('POST', '/me/player/next');
  Future<void> previous() => _request('POST', '/me/player/previous');

  Future<void> seek(int positionMs) =>
      _request('PUT', '/me/player/seek', query: {'position_ms': '$positionMs'});

  Future<void> setVolume(int percent, {String? deviceId}) =>
      _request('PUT', '/me/player/volume', query: {
        'volume_percent': '${percent.clamp(0, 100)}',
        'device_id': ?deviceId,
      });

  Future<void> setShuffle(bool on) =>
      _request('PUT', '/me/player/shuffle', query: {'state': '$on'});

  Future<void> setRepeat(String mode) =>
      _request('PUT', '/me/player/repeat', query: {'state': mode});

  Future<void> addToQueue(String uri) =>
      _request('POST', '/me/player/queue', query: {'uri': uri});

  Future<List<Track>> queue() async {
    final j = await _request('GET', '/me/player/queue') as Map<String, dynamic>?;
    if (j == null) return const [];
    return ((j['queue'] as List<dynamic>?) ?? const [])
        .map((t) => Track.fromJson(t as Map<String, dynamic>))
        .whereType<Track>()
        .toList();
  }

  Future<ApiPage<Playlist>> myPlaylists({int limit = 50, int offset = 0}) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _request('GET', '/me/playlists',
              query: {'limit': '$limit', 'offset': '$offset'}) as Map<String, dynamic>;
          final raw = (j['items'] as List<dynamic>?) ?? const [];
          return ApiPage(
            items: raw.whereType<Map<String, dynamic>>().map(Playlist.fromJson).toList(),
            hasMore: j['next'] != null && raw.isNotEmpty,
            rawCount: raw.length,
          );
        },
        pathfinder: () => _pathfinder.myPlaylists(limit: limit, offset: offset),
      );

  Future<ApiPage<Album>> myAlbums({int limit = 50, int offset = 0}) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _request('GET', '/me/albums',
              query: {'limit': '$limit', 'offset': '$offset'}) as Map<String, dynamic>;
          final raw = (j['items'] as List<dynamic>?) ?? const [];
          return ApiPage(
            items: raw
                .whereType<Map<String, dynamic>>()
                .map((it) => Album.fromJson(it['album'] as Map<String, dynamic>?))
                .whereType<Album>()
                .toList(),
            hasMore: j['next'] != null,
            rawCount: raw.length,
            total: (j['total'] as num?)?.toInt(),
          );
        },
        pathfinder: () => _pathfinder.myAlbums(limit: limit, offset: offset),
      );

  Future<ApiPage<Track>> playlistItems(String id, {int limit = 50, int offset = 0}) =>
      _conRespaldoWeb(
        requiereCuentaWebPara403: false,
        respaldar404: true,
        rest: () async {
          final j = await _request('GET', '/playlists/$id/items',
              query: {'limit': '$limit', 'offset': '$offset'}) as Map<String, dynamic>;
          final raw = (j['items'] as List<dynamic>?) ?? const [];
          final items = raw
              .whereType<Map<String, dynamic>>()
              .map(
                (it) => Track.fromJson(
                  (it['item'] ?? it['track']) as Map<String, dynamic>?,
                  addedAt: parsearFechaIso(it['added_at']),
                ),
              )
              .whereType<Track>()
              .toList();
          catalog.registrarTodas(items);
          return ApiPage(
            items: items,
            hasMore: j['next'] != null && raw.isNotEmpty,
            rawCount: raw.length,
            total: (j['total'] as num?)?.toInt(),
          );
        },
        pathfinder: () async {
          try {
            final res = await _pathfinder.playlistDetails(
              id,
              limit: limit,
              offset: offset,
            );
            catalog.registrarTodas(res.tracks.items);
            return res.tracks;
          } catch (e) {
            if (offset == 0) {
              final embed = await playlistItemsEmbed(id);
              if (embed != null && embed.items.isNotEmpty) {
                catalog.registrarTodas(embed.items);
                return embed;
              }
            }
            if (e is SpotifyPathfinderException) {
              if (!auth.isWebSession && !auth.hasWebCatalog) {
                throw ApiException(403, e.message);
              }
              if (e.requiereLoginWeb) {
                auth.markWebCatalogRequired(true);
              }
              throw ApiException(e.status, e.message);
            }
            rethrow;
          }
        },
      );

  /// Respaldo ligero para listas publicas cuando la Web API responde 403 en
  /// cuentas Free (donde `metadata-sidecar` no arranca). Lee el estado inicial
  /// del widget embebido oficial de Spotify.
  Future<ApiPage<Track>?> playlistItemsEmbed(String id) async {
    final cleanId = idDeSpotify(id.trim());
    if (cleanId.isEmpty) return null;
    try {
      final res = await _http
          .get(
            Uri.https('open.spotify.com', '/embed/playlist/$cleanId'),
            headers: const <String, String>{
              'User-Agent':
                  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200 || res.body.isEmpty) return null;
      final page = parsearEmbedPlaylistHtml(res.body);
      if (page != null) catalog.registrarTodas(page.items);
      return page;
    } catch (_) {
      return null;
    }
  }

  /// Parsea el JSON `__NEXT_DATA__` de `open.spotify.com/embed/playlist/...`.
  static ApiPage<Track>? parsearEmbedPlaylistHtml(String html) {
    final m = RegExp(
      r'<script\s+id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return null;
    try {
      final decoded = jsonDecode(m.group(1)!);
      if (decoded is! Map) return null;
      final entity = decoded['props']?['pageProps']?['state']?['data']?['entity'];
      if (entity is! Map) return null;
      final rawList = entity['trackList'];
      if (rawList is! List) return null;

      String? coverSmall;
      String? coverMedium;
      final sources = entity['coverArt']?['sources'];
      if (sources is List && sources.isNotEmpty) {
        final urls = sources.whereType<Map>().toList();
        if (urls.isNotEmpty) {
          coverMedium = urls.first['url']?.toString();
          coverSmall = urls.last['url']?.toString() ?? coverMedium;
        }
      }
      final out = <Track>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final uri = raw['uri']?.toString().trim() ?? '';
        final title = raw['title']?.toString().trim() ?? '';
        if (uri.isEmpty || title.isEmpty) continue;
        final parts = uri.split(':');
        final trackId = parts.length >= 3 ? parts.last : uri;
        out.add(
          Track(
            id: trackId,
            uri: uri,
            name: title,
            artists: (raw['subtitle']?.toString() ?? '').replaceAll('\u00A0', ' '),
            album: '',
            durationMs: (raw['duration'] as num?)?.toInt() ?? 0,
            artSmall: coverSmall,
            artMedium: coverMedium,
            isLocal: false,
          ),
        );
      }
      return ApiPage(
        items: out,
        hasMore: false,
        rawCount: rawList.length,
        total: out.length,
      );
    } catch (_) {
      return null;
    }
  }

  Future<ApiPage<Track>> savedTracks({int limit = 50, int offset = 0}) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _request('GET', '/me/tracks',
              query: {'limit': '$limit', 'offset': '$offset'}) as Map<String, dynamic>;
          final raw = (j['items'] as List<dynamic>?) ?? const [];
          final items = raw
              .whereType<Map<String, dynamic>>()
              .map(
                (it) => Track.fromJson(
                  (it['track'] ?? it['item']) as Map<String, dynamic>?,
                  addedAt: parsearFechaIso(it['added_at']),
                ),
              )
              .whereType<Track>()
              .toList();
          catalog.registrarTodas(items);
          return ApiPage(
            items: items,
            hasMore: j['next'] != null,
            rawCount: raw.length,
            total: (j['total'] as num?)?.toInt(),
          );
        },
        pathfinder: () async {
          final page = await _pathfinder.savedTracks(limit: limit, offset: offset);
          catalog.registrarTodas(page.items);
          return page;
        },
      );

  Future<List<bool>> savedContains(List<String> uris) async {
    if (uris.isEmpty) return const [];
    return _conRespaldoWeb(
      rest: () async {
        final j = await _request('GET', '/me/library/contains',
            query: {'uris': uris.join(',')}) as List<dynamic>;
        return j.map((e) => e == true).toList();
      },
      pathfinder: () => _pathfinder.areEntitiesInLibrary(uris),
    );
  }

  Future<void> saveTracks(List<String> uris) => _conRespaldoWeb(
        rest: () =>
            _request('PUT', '/me/library', query: {'uris': uris.join(',')}),
        pathfinder: () => _pathfinder.addToLibrary(uris),
      );

  Future<void> removeSavedTracks(List<String> uris) => _conRespaldoWeb(
        rest: () =>
            _request('DELETE', '/me/library', query: {'uris': uris.join(',')}),
        pathfinder: () => _pathfinder.removeFromLibrary(uris),
      );

  static String _albumUri(String idOrUri) =>
      idOrUri.startsWith('spotify:album:') ? idOrUri : 'spotify:album:$idOrUri';

  Future<bool> isAlbumSaved(String albumIdOrUri) async {
    final uri = _albumUri(albumIdOrUri);
    final res = await savedContains([uri]);
    return res.isNotEmpty && res.first;
  }

  Future<void> saveAlbum(String albumIdOrUri) =>
      saveTracks([_albumUri(albumIdOrUri)]);

  Future<void> removeSavedAlbum(String albumIdOrUri) =>
      removeSavedTracks([_albumUri(albumIdOrUri)]);

  static String likedContextUri(String userId) => 'spotify:user:$userId:collection';

  Future<void> addToPlaylist(String id, List<String> uris) => _conRespaldoWeb(
        rest: () => _request('POST', '/playlists/$id/items', body: {'uris': uris}),
        pathfinder: () => _pathfinder.addToPlaylist(id, uris),
      );

  Future<void> removeFromPlaylist(String id, List<String> uris) =>
      _conRespaldoWeb(
        rest: () => _request(
          'DELETE',
          '/playlists/$id/items',
          body: {'tracks': [for (final u in uris) {'uri': u}]},
        ),
        pathfinder: () => _pathfinder.removeFromPlaylist(id, uris),
      );

  /// Usuario de la sesión web (necesario para editar la biblioteca vía spclient).
  Future<({String id, String nombre})> _usuarioWeb() async {
    final cached = _usuarioWebCache;
    if (cached != null) return cached;
    final perfil = await _pathfinder.meProfile();
    final id = perfil['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw ApiException(401, 'No se pudo identificar la cuenta de Spotify.');
    }
    return _usuarioWebCache = (
      id: id,
      nombre: perfil['display_name']?.toString() ?? id,
    );
  }

  ({String id, String nombre})? _usuarioWebCache;

  Future<Playlist> createPlaylist(String name, {bool public = false}) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _request('POST', '/me/playlists',
              body: {'name': name, 'public': public}) as Map<String, dynamic>;
          return Playlist.fromJson(j);
        },
        pathfinder: () async {
          final u = await _usuarioWeb();
          return _pathfinder.createPlaylist(
            name,
            username: u.id,
            ownerName: u.nombre,
          );
        },
      );

  Future<void> unfollowPlaylist(String id) => _conRespaldoWeb(
        rest: () => _request('DELETE', '/playlists/$id/followers'),
        pathfinder: () async => _pathfinder.unfollowPlaylist(
          id,
          username: (await _usuarioWeb()).id,
        ),
      );

  Future<void> followPlaylist(String id) => _conRespaldoWeb(
        rest: () => _request('PUT', '/playlists/$id/followers'),
        pathfinder: () async => _pathfinder.followPlaylist(
          id,
          username: (await _usuarioWeb()).id,
        ),
      );

  Future<bool> isFollowingPlaylist(String id, String userId) =>
      // Comprobación pasiva al abrir una lista: un 403 aquí no debe pedir
      // «Conectar sesión web» (p. ej. Premium con Client ID restringido).
      _conRespaldoWeb(
        requiereCuentaWebPara403: false,
        rest: () async {
          final j = await _request('GET', '/playlists/$id/followers/contains',
              query: {'ids': userId}) as List<dynamic>;
          return j.isNotEmpty && j.first == true;
        },
        pathfinder: () => _pathfinder.isFollowingPlaylist(id),
      );

  Future<({List<Artist> items, String? nextAfter})> followedArtists({
    int limit = 50,
    String? after,
  }) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _request(
            'GET',
            '/me/following',
            query: {
              'type': 'artist',
              'limit': '${limit.clamp(1, 50)}',
              if (after != null && after.isNotEmpty) 'after': after,
            },
          ) as Map<String, dynamic>;
          final artists = j['artists'] as Map<String, dynamic>?;
          final raw = (artists?['items'] as List<dynamic>?) ?? const [];
          final items = raw
              .map((a) => Artist.fromJson(a as Map<String, dynamic>?))
              .whereType<Artist>()
              .where((a) => a.id.isNotEmpty)
              .toList();
          final cursors = artists?['cursors'] as Map<String, dynamic>?;
          final cursorAfter = cursors?['after'] as String?;
          final tieneMas = artists?['next'] != null &&
              cursorAfter != null &&
              cursorAfter.isNotEmpty;
          return (items: items, nextAfter: tieneMas ? cursorAfter : null);
        },
        pathfinder: () =>
            _pathfinder.followedArtists(limit: limit, after: after),
      );

  static String _artistUri(String id) {
    final limpio = id.trim();
    return limpio.startsWith('spotify:artist:')
        ? limpio
        : 'spotify:artist:$limpio';
  }

  Future<void> followArtist(String id) => _conRespaldoWeb(
        rest: () => _request(
          'PUT',
          '/me/library',
          query: {'uris': _artistUri(id)},
        ),
        pathfinder: () => _pathfinder.addToLibrary([_artistUri(id)]),
      );

  Future<void> unfollowArtist(String id) => _conRespaldoWeb(
        rest: () => _request(
          'DELETE',
          '/me/library',
          query: {'uris': _artistUri(id)},
        ),
        pathfinder: () => _pathfinder.removeFromLibrary([_artistUri(id)]),
      );

  Future<List<bool>> isFollowingArtists(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final uris = [for (final id in ids) _artistUri(id)];
    return _conRespaldoWeb(
      rest: () async {
        final j = await _request(
          'GET',
          '/me/library/contains',
          query: {'uris': uris.join(',')},
        ) as List<dynamic>;
        return j.map((e) => e == true).toList();
      },
      pathfinder: () => _pathfinder.areEntitiesInLibrary(uris),
    );
  }

  Future<Map<String, dynamic>> _listaConTope(
    String path,
    int limit, [
    Map<String, String>? extra,
  ]) async {
    try {
      return await _mapaOVacio(path, limit, extra);
    } on ApiException catch (e) {
      if (e.status != 400) rethrow;
      return await _mapaOVacio(path, 10, extra);
    }
  }

  /// recently-played responde 204 (cuerpo vacío) si no hay historial; el resto
  /// de listas siempre trae JSON. Un cast a Map sobre null tumba toda la
  /// portada con un TypeError ilegible.
  Future<Map<String, dynamic>> _mapaOVacio(
    String path,
    int limit,
    Map<String, String>? extra,
  ) async {
    final raw = await _request('GET', path,
        query: {'limit': '$limit', ...?extra});
    if (raw is Map<String, dynamic>) return raw;
    return const {};
  }

  Future<List<Track>> topTracks({
    String timeRange = 'short_term',
    int limit = 20,
  }) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _listaConTope(
              '/me/top/tracks', limit, {'time_range': timeRange});
          final items = ((j['items'] as List<dynamic>?) ?? const [])
              .map((t) => Track.fromJson(t as Map<String, dynamic>?))
              .whereType<Track>()
              .toList();
          catalog.registrarTodas(items);
          return items;
        },
        pathfinder: () async {
          // "Lo que más escuchas" no puede ser la misma lista que "Recientes"
          // (que sale de Inicio): se usan los Me gusta más recientes.
          final fav = await _pathfinder.savedTracks(limit: limit, offset: 0);
          catalog.registrarTodas(fav.items);
          if (fav.items.isNotEmpty) return fav.items;
          return const <Track>[];
        },
      );

  Future<List<Artist>> topArtists({
    String timeRange = 'short_term',
    int limit = 20,
  }) =>
      _conRespaldoWeb(
        rest: () async {
          final j = await _listaConTope(
              '/me/top/artists', limit, {'time_range': timeRange});
          return ((j['items'] as List<dynamic>?) ?? const [])
              .map((a) => Artist.fromJson(a as Map<String, dynamic>?))
              .whereType<Artist>()
              .toList();
        },
        pathfinder: () async {
          final h = await _obtenerHomePathfinder();
          if (h.artists.isNotEmpty) return h.artists.take(limit).toList();
          final seg = await _pathfinder.followedArtists(limit: limit);
          return seg.items;
        },
      );

  Future<Artist> artist(String id) {
    final artistId = id.startsWith('spotify:artist:') ? id.substring(15) : id;
    return _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () async {
        final j =
            await _request('GET', '/artists/$artistId') as Map<String, dynamic>;
        return Artist.fromJson(j) ??
            Artist(
              id: artistId,
              uri: 'spotify:artist:$artistId',
              name: '',
              art: null,
            );
      },
      pathfinder: () async {
        final res = await _perfilDeArtista(artistId);
        return res.artist ??
            Artist(
              id: artistId,
              uri: 'spotify:artist:$artistId',
              name: '',
              art: null,
            );
      },
    );
  }

  Future<List<Album>> artistAlbums(
    String id, {
    String includeGroups = 'album',
    int max = 20,
  }) {
    final artistId = id.startsWith('spotify:artist:') ? id.substring(15) : id;
    return _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () async {
        final salida = <Album>[];
        var offset = 0;
        while (salida.length < max) {
          final j = await _listaConTope('/artists/$artistId/albums', 10, {
            'include_groups': includeGroups,
            'offset': '$offset',
          });
          final crudos = (j['items'] as List<dynamic>?) ?? const [];
          if (crudos.isEmpty) break;
          for (final raw in crudos) {
            if (raw is! Map<String, dynamic>) continue;
            final album = Album.fromJson(raw);
            if (album == null || album.id.isEmpty) continue;
            if (salida.any((a) => a.id == album.id)) continue;
            salida.add(album);
            if (salida.length >= max) break;
          }
          offset += crudos.length;
          if (j['next'] == null) break;
        }
        return salida;
      },
      pathfinder: () async {
        final res = await _perfilDeArtista(artistId);
        final wanted = includeGroups.split(',').toSet();
        if (wanted.contains('appears_on') && wanted.length == 1) {
          return res.apareceEn.take(max).toList();
        }
        // En el catálogo web los EP vienen como "ep": cuentan como single.
        final filtrados = [
          for (final a in res.albums)
            if (a.albumGroup.isEmpty ||
                wanted.contains(a.albumGroup) ||
                (a.albumGroup == 'ep' && wanted.contains('single')))
              a,
          if (wanted.contains('appears_on')) ...res.apareceEn,
        ];
        return filtrados.take(max).toList();
      },
    );
  }

  Future<List<Artist>> relatedArtists(String id) async {
    final artistId = id.startsWith('spotify:artist:') ? id.substring(15) : id;
    if (_usarWebDirecto) {
      try {
        return (await _perfilDeArtista(artistId)).relacionados;
      } on SpotifyPathfinderException {
        return const [];
      }
    }
    try {
      final j = await _request('GET', '/artists/$artistId/related-artists')
          as Map<String, dynamic>;
      return ((j['artists'] as List<dynamic>?) ?? const [])
          .map((a) => Artist.fromJson(a as Map<String, dynamic>?))
          .whereType<Artist>()
          .toList();
    } on ApiException catch (e) {
      if (e.isForbidden || e.status == 404) {
        // Sin /related-artists (Modo Desarrollo): sale del catálogo web.
        if (e.isForbidden && (auth.hasWebCatalog)) {
          try {
            return (await _perfilDeArtista(artistId)).relacionados;
          } on SpotifyPathfinderException {
            return const [];
          }
        }
        return const [];
      }
      rethrow;
    }
  }

  Future<List<Track>> artistTopTracks(String id, {int discosDeRespaldo = 6}) async {
    Future<List<Track>> viaPathfinder() async {
      final res = await _perfilDeArtista(id);
      catalog.registrarTodas(res.topTracks);
      return res.topTracks;
    }

    if (_usarWebDirecto) return viaPathfinder();
    try {
      final j = await _request(
        'GET',
        '/artists/$id/top-tracks',
        query: {'market': 'from_token'},
      ) as Map<String, dynamic>;
      final pistas = ((j['tracks'] as List<dynamic>?) ?? const [])
          .map((t) => Track.fromJson(t as Map<String, dynamic>?))
          .whereType<Track>()
          .toList();
      if (pistas.isNotEmpty || discosDeRespaldo <= 0) return pistas;
    } on ApiException catch (e) {
      if (!e.isForbidden) rethrow;
      if (auth.hasWebCatalog) {
        auth.markWebCatalogRequired(false);
        return viaPathfinder();
      }
      if (discosDeRespaldo <= 0) rethrow;
    }
    return pistasDeSusDiscos(id, maxDiscos: discosDeRespaldo);
  }

  Future<List<Track>> pistasDeSusDiscos(
    String id, {
    int maxDiscos = 6,
    int maxPistas = 40,
  }) async {
    final artistId = id.startsWith('spotify:artist:') ? id.substring(15) : id;
    final j = await _listaConTope('/artists/$artistId/albums', 10,
        {'include_groups': 'album,single'});

    final discos = <String>[];
    for (final raw in (j['items'] as List<dynamic>?) ?? const []) {
      final albumId = (raw as Map<String, dynamic>)['id'] as String?;
      if (albumId == null || albumId.isEmpty || discos.contains(albumId)) continue;
      discos.add(albumId);
      if (discos.length >= maxDiscos) break;
    }
    if (discos.isEmpty) return const [];

    final listas = await Future.wait([
      for (final albumId in discos)
        albumTracks(albumId).catchError((_) => const <Track>[]),
    ]);

    final vistas = <String>{};
    final salida = <Track>[];
    for (final lista in listas) {
      for (final t in lista) {
        if (t.uri.isEmpty || !vistas.add(t.name.trim().toLowerCase())) continue;
        salida.add(t);
        if (salida.length >= maxPistas) return salida;
      }
    }
    return salida;
  }

  Future<List<Track>> tracks(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final idsLimpios = ids.map((id) => id.startsWith('spotify:track:') ? id.substring(14) : id).toList();
    final resultado = await _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () async {
        final out = <Track>[];
        for (var i = 0; i < idsLimpios.length; i += 50) {
          final lote = idsLimpios.sublist(i, i + 50 > idsLimpios.length ? idsLimpios.length : i + 50);
          final j = await _request('GET', '/tracks', query: {'ids': lote.join(',')}) as Map<String, dynamic>?;
          if (j == null) continue;
          final raw = (j['tracks'] as List<dynamic>?) ?? const [];
          for (final item in raw) {
            final t = Track.fromJson(item as Map<String, dynamic>?);
            if (t != null) out.add(t);
          }
        }
        return out;
      },
      pathfinder: () async {
        // Pathfinder resuelve de una en una: se limita la concurrencia.
        final out = <Track>[];
        const paralelo = 6;
        // La primera va sola: así el token de cliente se pide una única vez.
        try {
          final primera = await _pathfinder.trackDetails(idsLimpios.first);
          if (primera != null) out.add(primera.track);
        } on SpotifyPathfinderException catch (e) {
          // Un fallo puntual no aborta el lote; solo se propaga si pide login.
          if (e.requiereLoginWeb) rethrow;
        }
        for (var i = 1; i < idsLimpios.length; i += paralelo) {
          final lote = idsLimpios.skip(i).take(paralelo);
          final detalles = await Future.wait([
            for (final id in lote)
              _pathfinder.trackDetails(id).then<Track?>(
                    (d) => d?.track,
                    onError: (Object e) =>
                        e is SpotifyPathfinderException && e.requiereLoginWeb
                            ? throw e
                            : null,
                  ),
          ]);
          out.addAll(detalles.whereType<Track>());
        }
        return out;
      },
    );
    catalog.registrarTodas(resultado);
    return resultado;
  }

  /// Programa (`spotify:show:…`) de cada episodio ya visto en una ficha de
  /// pódcast: así se puede reproducir con su contexto sin otra petición.
  final Map<String, String> _programaPorEpisodio = {};

  void recordarProgramaDeEpisodios(String programaUri, Iterable<String> uris) {
    if (!programaUri.startsWith('spotify:show:')) return;
    for (final uri in uris) {
      if (uri.startsWith('spotify:episode:')) {
        _programaPorEpisodio[uri] = programaUri;
      }
    }
    // Tope para que una sesión larga no acumule miles de entradas.
    while (_programaPorEpisodio.length > 600) {
      _programaPorEpisodio.remove(_programaPorEpisodio.keys.first);
    }
  }

  /// URI del programa al que pertenece un episodio, o `null` si no se puede
  /// saber. Spotify rechaza con «Restriction violated» muchos episodios
  /// enviados como URI suelta; dentro de su programa sí los reproduce.
  Future<String?> programaDeEpisodio(String uri) async {
    if (!uri.startsWith('spotify:episode:')) return null;
    final conocido = _programaPorEpisodio[uri];
    if (conocido != null) return conocido;
    final id = uri.substring('spotify:episode:'.length);
    try {
      final programa = await _conRespaldoWeb<String?>(
        requiereCuentaWebPara403: false,
        rest: () async {
          final j = await _request(
            'GET',
            '/episodes/${Uri.encodeComponent(id)}',
          ) as Map<String, dynamic>?;
          final showUri = (j?['show'] as Map?)?['uri'];
          return showUri is String && showUri.startsWith('spotify:show:')
              ? showUri
              : null;
        },
        pathfinder: () => _pathfinder.programaDeEpisodio(id),
      );
      if (programa != null) _programaPorEpisodio[uri] = programa;
      return programa;
    } catch (_) {
      return null;
    }
  }

  /// Programa y fecha de los episodios vistos: con ellos se reconocen en
  /// YouTube y se sabe qué nombre poner debajo del título.
  late final FichasDeEpisodios fichas = FichasDeEpisodios(
    buscar: _pedirFichaDeEpisodio,
  );
  final Map<String, Future<Podcast?>> _fichasDePrograma = {};

  Future<FichaEpisodio?> _pedirFichaDeEpisodio(String uri) {
    if (!uri.startsWith('spotify:episode:')) return Future.value();
    final id = uri.substring('spotify:episode:'.length);
    return _conRespaldoWeb<FichaEpisodio?>(
      requiereCuentaWebPara403: false,
      rest: () async {
        final j = await _request(
          'GET',
          '/episodes/${Uri.encodeComponent(id)}',
        ) as Map<String, dynamic>?;
        final show = j?['show'];
        final track = j == null ? null : Track.fromJson(j);
        if (show is! Map<String, dynamic> || track == null) return null;
        return FichaEpisodio(
          track: track,
          programa: Podcast.fromJson(show),
          fecha: DateTime.tryParse(j!['release_date'] as String? ?? ''),
        );
      },
      pathfinder: () => _pathfinder.fichaDeEpisodio(id),
    );
  }

  /// Ficha con el editor y la descripción del programa, que es lo que permite
  /// saber si un canal de YouTube es el suyo.
  Future<FichaEpisodio?> fichaDeEpisodio(Track episodio) async {
    final ficha = await fichas.de(episodio.uri);
    final id =
        ficha?.programa.id ??
        (await programaDeEpisodio(episodio.uri))?.split(':').last;
    if (id == null || id.isEmpty) return ficha;
    if (ficha != null &&
        ficha.programa.publisher.isNotEmpty &&
        ficha.programa.description.isNotEmpty) {
      return ficha;
    }
    Podcast? programa;
    try {
      programa = await podcast(id);
    } catch (_) {
      // Con el nombre del programa basta para intentarlo.
    }
    if (programa == null) return ficha;
    fichas.anotar(FichaEpisodio(
      track: ficha?.track ?? episodio,
      programa: programa,
      fecha: ficha?.fecha,
    ));
    return fichas.conocida(episodio.uri);
  }

  /// Pódcasts que el usuario sigue en Spotify.
  Future<List<Podcast>> misProgramas() => _conRespaldoWeb(
        rest: () async {
          final salida = <Podcast>[];
          for (var desde = 0; desde < 500; desde += 50) {
            final j = await _request(
              'GET',
              '/me/shows',
              query: {'limit': '50', 'offset': '$desde'},
            ) as Map<String, dynamic>?;
            final filas = j?['items'] as List<dynamic>? ?? const [];
            for (final fila in filas) {
              final show = fila is Map ? fila['show'] : null;
              if (show is! Map<String, dynamic>) continue;
              final programa = Podcast.fromJson(show);
              if (programa.id.isNotEmpty) salida.add(programa);
            }
            if (j?['next'] == null || filas.isEmpty) break;
          }
          return salida;
        },
        pathfinder: () => _pathfinder.misProgramas(),
      );

  Future<({String album, String pista})?> contextoDePista(String uri) {
    if (!uri.startsWith('spotify:track:')) return Future.value(null);
    final id = uri.substring('spotify:track:'.length);
    return _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () async {
        final pista = await _request('GET', '/tracks/${Uri.encodeComponent(id)}')
            as Map<String, dynamic>?;
        if (pista == null || pista['is_playable'] == false) return null;
        final album = pista['album'] as Map<String, dynamic>?;
        final albumUri = album?['uri'];
        if (albumUri is! String || !albumUri.startsWith('spotify:album:')) {
          return null;
        }
        return (album: albumUri, pista: pista['uri'] as String? ?? uri);
      },
      pathfinder: () async {
        final d = await _pathfinder.trackDetails(id);
        final albumUri = d?.albumUri;
        if (d == null || albumUri == null) return null;
        catalog.registrar(d.track);
        return (album: albumUri, pista: d.track.uri);
      },
    );
  }

  Future<List<Track>> albumTracks(String id) {
    final albumId = id.startsWith('spotify:album:') ? id.substring(14) : id;
    return _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () async {
        final j =
            await _request('GET', '/albums/$albumId') as Map<String, dynamic>?;
        if (j == null) return const [];
        final images = j['images'] as List<dynamic>?;
        final albumName = (j['name'] as String?) ?? '';
        final artSmall = pickImage(images, 64);
        final artMedium = pickImage(images, 300);
        final tracksObj = j['tracks'] as Map<String, dynamic>?;
        final raw =
            (tracksObj?['items'] as List<dynamic>?) ??
            (j['items'] as List<dynamic>?) ??
            const [];
        final out = raw
            .map((t) {
              final track = Track.fromJson(t as Map<String, dynamic>?);
              if (track == null) return null;
              return track.copyWith(
                album: track.album.isEmpty ? albumName : track.album,
                artSmall: track.artSmall ?? artSmall,
                artMedium: track.artMedium ?? artMedium,
              );
            })
            .whereType<Track>()
            .toList();
        catalog.registrarTodas(out);
        return out;
      },
      pathfinder: () async {
        final res = await _pathfinder.albumDetails(albumId);
        catalog.registrarTodas(res.tracks);
        return res.tracks;
      },
    );
  }

  Future<List<Album>> newReleases({int limit = 20}) => _conRespaldoWeb(
        requiereCuentaWebPara403: false,
        rest: () async {
          final j = await _listaConTope('/browse/new-releases', limit);
          final albums = j['albums'] as Map<String, dynamic>?;
          return ((albums?['items'] as List<dynamic>?) ?? const [])
              .map((a) => Album.fromJson(a as Map<String, dynamic>?))
              .whereType<Album>()
              .toList();
        },
        pathfinder: () async {
          final h = await _obtenerHomePathfinder(allowAnonymousFallback: true);
          return _completarFechas(h.albums.take(limit).toList());
        },
      );

  final Map<String, String?> _fechasAlbum = {};

  /// `home` no trae la duración de las pistas: se completa con `getTrack`
  /// (en el catálogo si ya se conocía) para que no salgan como 0:00.
  Future<List<Track>> _completarDuraciones(List<Track> pistas) async {
    final salida = List<Track>.of(pistas);
    final pendientes = <int>[];
    for (var i = 0; i < salida.length; i++) {
      if (salida[i].durationMs > 0) continue;
      final conocida = catalog.buscarPorUri(salida[i].uri);
      if (conocida != null && conocida.durationMs > 0) {
        salida[i] = salida[i].copyWith(durationMs: conocida.durationMs);
      } else {
        pendientes.add(i);
      }
    }
    for (var k = 0; k < pendientes.length; k += 6) {
      await Future.wait([
        for (final i in pendientes.skip(k).take(6))
          () async {
            try {
              final d = await _pathfinder.trackDetails(salida[i].uri);
              final ms = d?.track.durationMs ?? 0;
              if (ms > 0) salida[i] = salida[i].copyWith(durationMs: ms);
            } catch (_) {}
          }(),
      ]);
    }
    catalog.registrarTodas(salida);
    return salida;
  }

  /// `home` tampoco manda la fecha de los álbumes: se pide una vez por álbum.
  Future<List<Album>> _completarFechas(List<Album> albumes) async {
    final salida = List<Album>.of(albumes);
    final pendientes = [
      for (var i = 0; i < salida.length; i++)
        if (salida[i].releaseDate == null) i,
    ];
    for (final i in pendientes) {
      if (_fechasAlbum.containsKey(salida[i].id)) {
        salida[i] = salida[i].conFecha(_fechasAlbum[salida[i].id]);
      }
    }
    final faltan = [
      for (final i in pendientes)
        if (!_fechasAlbum.containsKey(salida[i].id)) i,
    ];
    for (var k = 0; k < faltan.length; k += 6) {
      await Future.wait([
        for (final i in faltan.skip(k).take(6))
          () async {
            try {
              final d = await _pathfinder.albumDetails(salida[i].id, limit: 1);
              final fecha = d.album?.releaseDate;
              _fechasAlbum[salida[i].id] = fecha;
              if (fecha != null) salida[i] = salida[i].conFecha(fecha);
            } catch (_) {}
          }(),
      ]);
    }
    return salida;
  }

  Future<List<Track>> recentlyPlayed({int limit = 20}) => _conRespaldoWeb(
        rest: () async {
          final j = await _listaConTope('/me/player/recently-played', limit);
          final vistas = <String>{};
          final out = <Track>[];
          for (final it in ((j['items'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()) {
            final t = Track.fromJson(
                (it['track'] ?? it['item']) as Map<String, dynamic>?);
            if (t == null || !vistas.add(t.uri)) continue;
            out.add(t);
          }
          catalog.registrarTodas(out);
          return out;
        },
        pathfinder: () async {
          final h = await _obtenerHomePathfinder();
          if (h.tracks.isNotEmpty) {
            return _completarDuraciones(h.tracks.take(limit).toList());
          }
          // Si las secciones principales del usuario muestran playlists o mixes
          // recientes sin pistas sueltas, extraer de las primeras playlists.
          final out = <Track>[];
          final vistas = <String>{};
          for (final pl in h.playlists.take(2)) {
            try {
              final det = await _pathfinder.playlistDetails(pl.id, limit: limit);
              for (final t in det.tracks.items) {
                if (vistas.add(t.uri)) {
                  out.add(t);
                  if (out.length >= limit) break;
                }
              }
            } catch (_) {}
            if (out.length >= limit) break;
          }
          catalog.registrarTodas(out);
          return out;
        },
      );

  Future<SearchResults> search(
    String query, {
    List<String> types = const ['track', 'playlist'],
    int limit = 10,
    int offset = 0,
  }) async {
    if (query.trim().isEmpty || types.isEmpty) return const SearchResults.empty();
    return _conRespaldoWeb(
      requiereCuentaWebPara403: false,
      rest: () => _searchRest(query, types: types, limit: limit, offset: offset),
      pathfinder: () async {
        final res = await _pathfinder.searchDesktop(
          query,
          limit: limit,
          offset: offset,
        );
        catalog.registrarTodas(res.tracks.items);
        return res;
      },
    );
  }

  Future<SearchResults> _searchRest(
    String query, {
    required List<String> types,
    required int limit,
    required int offset,
  }) async {
    final j = await _request('GET', '/search', query: {
      'q': query,
      'type': types.join(','),
      'limit': '${limit.clamp(1, 10)}',
      'offset': '$offset',
      'locale': _localeEfectivo(),
    }) as Map<String, dynamic>;

    ApiPage<Track> trackPage = const ApiPage.empty();
    if (j.containsKey('tracks') && j['tracks'] is Map<String, dynamic>) {
      final tracks = j['tracks'] as Map<String, dynamic>;
      final raw = (tracks['items'] as List<dynamic>?) ?? const [];
      final items = raw
          .map((t) => Track.fromJson(t as Map<String, dynamic>?))
          .whereType<Track>()
          .toList();
      catalog.registrarTodas(items);
      trackPage = ApiPage(
        items: items,
        hasMore: tracks['next'] != null,
        rawCount: raw.length,
        total: (tracks['total'] as num?)?.toInt(),
      );
    }

    ApiPage<Playlist> playlistPage = const ApiPage.empty();
    if (j.containsKey('playlists') && j['playlists'] is Map<String, dynamic>) {
      final playlists = j['playlists'] as Map<String, dynamic>;
      final raw = (playlists['items'] as List<dynamic>?) ?? const [];
      playlistPage = ApiPage(
        items: raw
            .whereType<Map<String, dynamic>>()
            .map(Playlist.fromJson)
            .toList(),
        hasMore: playlists['next'] != null,
        rawCount: raw.length,
        total: (playlists['total'] as num?)?.toInt(),
      );
    }

    ApiPage<Artist> artistPage = const ApiPage.empty();
    if (j.containsKey('artists') && j['artists'] is Map<String, dynamic>) {
      final artists = j['artists'] as Map<String, dynamic>;
      final raw = (artists['items'] as List<dynamic>?) ?? const [];
      artistPage = ApiPage(
        items: raw
            .map((a) => Artist.fromJson(a as Map<String, dynamic>?))
            .whereType<Artist>()
            .where((a) => a.id.isNotEmpty)
            .toList(),
        hasMore: artists['next'] != null,
        rawCount: raw.length,
        total: (artists['total'] as num?)?.toInt(),
      );
    }

    ApiPage<Album> albumPage = const ApiPage.empty();
    if (j.containsKey('albums') && j['albums'] is Map<String, dynamic>) {
      final albums = j['albums'] as Map<String, dynamic>;
      final raw = (albums['items'] as List<dynamic>?) ?? const [];
      albumPage = ApiPage(
        items: raw
            .map((a) => Album.fromJson(a as Map<String, dynamic>?))
            .whereType<Album>()
            .where((a) => a.id.isNotEmpty)
            .toList(),
        hasMore: albums['next'] != null,
        rawCount: raw.length,
        total: (albums['total'] as num?)?.toInt(),
      );
    }

    final shows = j['shows'] as Map<String, dynamic>?;
    final rawShows = shows?['items'] as List<dynamic>? ?? const [];
    return SearchResults(
      tracks: trackPage,
      playlists: playlistPage,
      artists: artistPage,
      albums: albumPage,
      podcasts: ApiPage(
        items: rawShows
            .whereType<Map<String, dynamic>>()
            .map(Podcast.fromJson)
            .where((show) => show.id.isNotEmpty)
            .toList(),
        hasMore: shows?['next'] != null,
        rawCount: rawShows.length,
        total: (shows?['total'] as num?)?.toInt(),
      ),
    );
  }

  /// Ficha de un pódcast con su descripción.
  Future<Podcast?> podcast(String id) {
    final guardada = _fichasDePrograma[id];
    if (guardada != null) return guardada;
    final futura = _fichasDePrograma[id] = _pedirPodcast(id);
    futura.then(
      (p) {
        if (p == null) unawaited(_fichasDePrograma.remove(id));
      },
      onError: (Object _) {
        unawaited(_fichasDePrograma.remove(id));
      },
    );
    return futura;
  }

  Future<Podcast?> _pedirPodcast(String id) => _conRespaldoWeb(
        requiereCuentaWebPara403: false,
        rest: () async {
          final j = await _request('GET', '/shows/$id') as Map<String, dynamic>?;
          return j == null ? null : Podcast.fromJson(j);
        },
        pathfinder: () => _pathfinder.podcastMetadata(id),
      );

  Future<ApiPage<PodcastEpisode>> podcastEpisodes(
    String showId, {
    int offset = 0,
  }) async {
    final page = await _paginaDeEpisodios(showId, offset: offset);
    Podcast? programa;
    try {
      // Ya está pedida o en camino: la ficha del programa se ve a la vez.
      programa = await _fichasDePrograma[showId];
    } catch (_) {
      // Los episodios se ven igual sin la descripción.
    }
    final nombre = programa?.name ?? '';
    final episodios = [
      for (final e in page.items)
        PodcastEpisode(
          track: FichasDeEpisodios.conPrograma(e.track, nombre),
          releaseDate: e.releaseDate,
          description: e.description,
          playable: e.playable,
        ),
    ];
    catalog.registrarTodas(episodios.map((e) => e.track));
    fichas.anotarPagina(
      programa ??
          Podcast(
            id: showId,
            name: episodios.firstOrNull?.track.album ?? '',
            publisher: '',
            description: '',
            art: null,
          ),
      episodios,
    );
    return ApiPage(
      items: episodios,
      hasMore: page.hasMore,
      rawCount: page.rawCount,
      total: page.total,
    );
  }

  Future<ApiPage<PodcastEpisode>> _paginaDeEpisodios(
    String showId, {
    required int offset,
  }) =>
      _conRespaldoWeb(
        requiereCuentaWebPara403: false,
        rest: () async {
          final page =
              await _request(
                    'GET',
                    '/shows/$showId/episodes',
                    query: {'limit': '50', 'offset': '$offset'},
                  )
                  as Map<String, dynamic>;
          final raw = page['items'] as List<dynamic>? ?? const [];
          final eps = raw
              .whereType<Map<String, dynamic>>()
              .map(PodcastEpisode.fromJson)
              .where((episode) => episode.track.isEpisode)
              .toList();
          catalog.registrarTodas(eps.map((e) => e.track));
          recordarProgramaDeEpisodios(
            'spotify:show:$showId',
            eps.map((e) => e.track.uri),
          );
          return ApiPage(
            items: eps,
            hasMore: page['next'] != null && raw.isNotEmpty,
            rawCount: raw.length,
            total: (page['total'] as num?)?.toInt(),
          );
        },
        pathfinder: () async {
          final page = await _pathfinder.podcastEpisodes(
            showId,
            offset: offset,
            limit: 20,
          );
          catalog.registrarTodas(page.items.map((e) => e.track));
          recordarProgramaDeEpisodios(
            'spotify:show:$showId',
            page.items.map((e) => e.track.uri),
          );
          return page;
        },
      );
}

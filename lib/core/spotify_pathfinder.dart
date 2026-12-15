import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'models.dart';

/// Excepcion lanzada cuando una llamada Pathfinder requiere sesion Web de
/// usuario (`sp_dc` / token de `open.spotify.com`) para acceder a su biblioteca
/// privada o cuando el servidor responde 403.
class SpotifyPathfinderException implements Exception {
  SpotifyPathfinderException(
    this.status,
    this.message, {
    this.requiereLoginWeb = false,
  });

  final int status;
  final String message;
  final bool requiereLoginWeb;

  @override
  String toString() => 'SpotifyPathfinderException $status: $message';
}

/// Metadatos vivos del reproductor web de Spotify (`clientVersion`, secreto TOTP
/// para `/api/token` y hashes `persistedQuery` de Pathfinder).
///
/// Incluye valores verificados por defecto y puede actualizarse solo desde
/// `open.spotify.com` y su bundle JS si Spotify rota versiones o hashes.
class SpotifyWebMetadata {
  SpotifyWebMetadata({this.disableRemoteRefresh = false});

  static const String defaultClientVersion = '1.3.15.1719.g33c23d2630f2';
  static const String defaultClientId = 'd8a5ed958d274c2e8ee717e6a4b0971d';
  static const int defaultTotpVersion = 61;
  static const String defaultTotpRawSecret = r',7/*F("rLJ2oxaKL^f+E1xvP@N';

  static const String webUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static const Map<String, String> defaultHashes = {
    'libraryV3':
        '83c39c86ce0bd2f045ba068154ef1bf7a75483951fa1c7f1bf28a77b9540f38c',
    'fetchLibraryTracks':
        '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
    'fetchPlaylist':
        '9d10e82a075b6d371a5a8161fc8b1b802ca55971d52bb79d127a0251a432c57e',
    'home':
        'b15801631eddd11480e2ffff75f2e7e68678c3f2fa4e9893829ee6b7dff1ff0b',
    'searchDesktop':
        'dd4baf2c2759133c5422531bda654eadd8363589991778e0496abb8b9d9a40bc',
    'getAlbum':
        '0b6ce3511e1b02e4a40fa95440f992acbe85080eb308af9194322d708fc1914f',
    'queryArtistOverview':
        'eafb1620d783ece118e72fbfede2b0064483e029d3c1aafafa1c2de0e25a89e7',
    'profileAttributes':
        '08ffb4730af3746e04a8301396f20875dbbce10c75243803091a9274eacc8ac0',
    'areEntitiesInLibrary':
        '134337999233cc6fdd6b1e6dbf94841409f04a946c5c7b744b09ba0dfe5a85ed',
    'addToLibrary':
        '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    'removeFromLibrary':
        '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    'addToPlaylist':
        'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
    'removeFromPlaylist':
        'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
    'queryShowMetadataV2':
        '7bf63b90dd8f0390e0973bf9ad40ee340732153ee45d942d251183aaa35d4714',
    'queryPodcastEpisodes':
        '3539d746cf882f3909660de40b4ef472b3f5893a0761d617c282541de5d412c5',
  };

  final bool disableRemoteRefresh;

  String clientVersion = defaultClientVersion;
  String clientId = defaultClientId;
  int totpVersion = defaultTotpVersion;
  String totpRawSecret = defaultTotpRawSecret;
  final Map<String, String> hashes = Map<String, String>.from(defaultHashes);

  DateTime? _ultimoRefreshMeta;
  Future<void>? _refreshEnCurso;
  bool _cacheLeida = false;

  String hashFor(String opName) =>
      hashes[opName] ?? defaultHashes[opName] ?? '';

  /// Calcula un TOTP de 6 digitos usando el algoritmo XOR + HMAC-SHA1 del
  /// reproductor web de Spotify.
  static String generateTotp(
    String rawSecret,
    int unixSeconds, {
    int period = 30,
    int digits = 6,
  }) {
    final buf = StringBuffer();
    for (var i = 0; i < rawSecret.length; i++) {
      final transformed = rawSecret.codeUnitAt(i) ^ ((i % 33) + 9);
      buf.write(transformed);
    }
    final keyBytes = utf8.encode(buf.toString());
    final counter = unixSeconds ~/ period;
    final msg = ByteData(8)..setInt64(0, counter, Endian.big);
    final digest = Hmac(sha1, keyBytes).convert(msg.buffer.asUint8List()).bytes;
    final offset = digest.last & 0x0f;
    final binary =
        ((digest[offset] & 0x7f) << 24) |
        ((digest[offset + 1] & 0xff) << 16) |
        ((digest[offset + 2] & 0xff) << 8) |
        (digest[offset + 3] & 0xff);
    var mod = 1;
    for (var i = 0; i < digits; i++) {
      mod *= 10;
    }
    return (binary % mod).toString().padLeft(digits, '0');
  }

  /// Extrae `clientVersion` de `<script id="appServerConfig">...</script>`.
  static String? extractClientVersionFromHtml(String html) {
    final m = RegExp(
      r'<script\s+id="appServerConfig"[^>]*>([^<]+)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return null;
    try {
      final raw = m.group(1)!.trim();
      final jsonStr = utf8.decode(base64.decode(base64.normalize(raw)));
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        final v = decoded['clientVersion']?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
    } catch (_) {}
    return null;
  }

  /// Decodifica una literal JS entre comillas simples o dobles.
  static String _unescapeJsLiteral(String raw) {
    final out = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch == r'\' && i + 1 < raw.length) {
        final next = raw[i + 1];
        switch (next) {
          case r'\':
          case "'":
          case '"':
            out.write(next);
            i++;
            continue;
          case 'n':
            out.write('\n');
            i++;
            continue;
          case 'r':
            out.write('\r');
            i++;
            continue;
          case 't':
            out.write('\t');
            i++;
            continue;
        }
      }
      out.write(ch);
    }
    return out.toString();
  }

  /// Extrae la tabla TOTP (`{secret: '...', version: N}`) del bundle JS.
  static ({String secret, int version})? extractTotpFromBundleJs(String js) {
    final re = RegExp(
      r'''\{\s*secret\s*:\s*('(?:\\.|[^'])*'|"(?:\\.|[^"])*")\s*,\s*version\s*:\s*(\d+)\s*\}''',
    );
    ({String secret, int version})? best;
    for (final m in re.allMatches(js)) {
      final quoted = m.group(1)!;
      final ver = int.tryParse(m.group(2) ?? '');
      if (ver == null || quoted.length < 2) continue;
      final secret = _unescapeJsLiteral(
        quoted.substring(1, quoted.length - 1),
      );
      if (secret.isEmpty) continue;
      if (best == null || ver > best.version) {
        best = (secret: secret, version: ver);
      }
    }
    return best;
  }

  /// Extrae hashes de operaciones Pathfinder de un bundle o chunk JS.
  static Map<String, String> extractHashesFromBundleJs(String js) {
    final result = <String, String>{};
    final re = RegExp(
      r'''["']([A-Za-z0-9_]+)["']\s*,\s*["'](?:query|mutation)["']\s*,\s*["']([0-9a-f]{64})["']''',
    );
    for (final m in re.allMatches(js)) {
      final op = m.group(1)!;
      final hash = m.group(2)!;
      if (defaultHashes.containsKey(op)) {
        result[op] = hash;
      }
    }
    return result;
  }

  /// Encuentra el chunk de busqueda (`xpui-routes-search.<hash>.js`) dentro
  /// del bundle principal.
  static String? extractSearchChunkUrl(String mainJs) {
    final idMatch = RegExp(r'''(\d+)\s*:\s*["']xpui-routes-search["']''')
        .firstMatch(mainJs);
    if (idMatch == null) return null;
    final chunkId = idMatch.group(1)!;
    for (final m in RegExp(
      r'\b' + RegExp.escape(chunkId) + r'''\s*:\s*["']([0-9a-f]{8,16})["']''',
    ).allMatches(mainJs)) {
      final h = m.group(1)!;
      return 'https://open.spotifycdn.com/cdn/build/web-player/xpui-routes-search.$h.js';
    }
    return null;
  }

  Future<void> cargarCacheDiscoSiExiste() async {
    if (_cacheLeida || disableRemoteRefresh) return;
    _cacheLeida = true;
    try {
      final f = File(p.join(cacheDir().path, 'spotify_web_meta.json'));
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      final cv = raw['clientVersion']?.toString();
      if (cv != null && cv.isNotEmpty) clientVersion = cv;
      final tv = (raw['totpVersion'] as num?)?.toInt();
      final ts = raw['totpRawSecret']?.toString();
      if (tv != null && ts != null && ts.isNotEmpty) {
        totpVersion = tv;
        totpRawSecret = ts;
      }
      final map = raw['hashes'];
      if (map is Map) {
        for (final entry in map.entries) {
          final k = entry.key.toString();
          final v = entry.value.toString();
          if (v.length == 64) hashes[k] = v;
        }
      }
    } catch (_) {}
  }

  Future<void> _guardarCacheDisco() async {
    if (disableRemoteRefresh) return;
    try {
      final dir = cacheDir();
      await dir.create(recursive: true);
      final f = File(p.join(dir.path, 'spotify_web_meta.json'));
      await f.writeAsString(
        jsonEncode({
          'clientVersion': clientVersion,
          'totpVersion': totpVersion,
          'totpRawSecret': totpRawSecret,
          'hashes': hashes,
          'updatedAt': DateTime.now().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  /// Descarga `open.spotify.com` y `web-player.*.js` para actualizar
  /// `clientVersion`, secreto TOTP y hashes Pathfinder cuando haga falta.
  Future<void> refreshFromWeb(
    http.Client client, {
    bool force = false,
  }) async {
    if (disableRemoteRefresh) return;
    await cargarCacheDiscoSiExiste();
    if (!force &&
        _ultimoRefreshMeta != null &&
        DateTime.now().difference(_ultimoRefreshMeta!) <
            const Duration(hours: 6)) {
      return;
    }
    final inFlight = _refreshEnCurso;
    if (inFlight != null) return inFlight;

    final task = () async {
      try {
        final page = await client
            .get(
              Uri.https('open.spotify.com', '/'),
              headers: const {
                'User-Agent': webUserAgent,
                'Accept': 'text/html',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (page.statusCode != 200) return;

        final cv = extractClientVersionFromHtml(page.body);
        if (cv != null) clientVersion = cv;

        final scriptMatch = RegExp(
          r'src="(https://open\.spotifycdn\.com/cdn/build/web-player/web-player\.[0-9a-f]+\.js)"',
        ).firstMatch(page.body);
        if (scriptMatch != null) {
          final jsRes = await client
              .get(
                Uri.parse(scriptMatch.group(1)!),
                headers: const {'User-Agent': webUserAgent},
              )
              .timeout(const Duration(seconds: 15));
          if (jsRes.statusCode == 200) {
            final totp = extractTotpFromBundleJs(jsRes.body);
            if (totp != null) {
              totpRawSecret = totp.secret;
              totpVersion = totp.version;
            }
            hashes.addAll(extractHashesFromBundleJs(jsRes.body));

            final searchUrl = extractSearchChunkUrl(jsRes.body);
            if (searchUrl != null) {
              try {
                final sRes = await client
                    .get(
                      Uri.parse(searchUrl),
                      headers: const {'User-Agent': webUserAgent},
                    )
                    .timeout(const Duration(seconds: 10));
                if (sRes.statusCode == 200) {
                  hashes.addAll(extractHashesFromBundleJs(sRes.body));
                }
              } catch (_) {}
            }
          }
        }
        _ultimoRefreshMeta = DateTime.now();
        await _guardarCacheDisco();
      } catch (_) {}
    }();

    _refreshEnCurso = task;
    try {
      await task;
    } finally {
      if (identical(_refreshEnCurso, task)) {
        _refreshEnCurso = null;
      }
    }
  }

  /// Obtiene la hora del servidor de Spotify o usa el reloj local como respaldo.
  Future<int> fetchServerTimeSeconds(http.Client client) async {
    final localSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      final res = await client
          .get(
            Uri.https('open.spotify.com', '/api/server-time'),
            headers: const {'User-Agent': webUserAgent},
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        if (body is Map) {
          final st = (body['serverTime'] as num?)?.toInt();
          if (st != null && st > 1000000000) return st;
        }
      }
    } catch (_) {}
    return localSec;
  }

  /// Construye la URL firmada con TOTP para `GET /api/token` en `open.spotify.com`.
  Uri buildApiTokenUri({int? overrideServerSec}) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final serverSec = overrideServerSec ?? nowSec;
    final totpLocal = generateTotp(totpRawSecret, nowSec);
    final totpServer = generateTotp(totpRawSecret, serverSec);
    return Uri.https('open.spotify.com', '/api/token', {
      'reason': 'init',
      'productType': 'web-player',
      'totp': totpLocal,
      'totpServer': totpServer,
      'totpVer': '$totpVersion',
    });
  }

  /// Solicita un `accessToken` a `/api/token` usando TOTP vigente y `sp_dc`
  /// opcional. Si el `sp_dc` estaba caducado o la sesion es anonima cuando
  /// `requireAuthenticated` es true, devuelve estado anonimo controlado.
  Future<({Map<String, dynamic>? json, int statusCode, String rawBody})>
      requestApiToken(
    http.Client client, {
    String? spDc,
  }) async {
    await cargarCacheDiscoSiExiste();

    Future<({Map<String, dynamic>? json, int statusCode, String rawBody})>
        callOnce({int? overrideServerSec}) async {
      final uri = buildApiTokenUri(overrideServerSec: overrideServerSec);
      final headers = <String, String>{
        'User-Agent': webUserAgent,
        'Accept': 'application/json',
        'Referer': 'https://open.spotify.com/',
        'Origin': 'https://open.spotify.com',
        if (spDc != null && spDc.trim().isNotEmpty)
          'Cookie': 'sp_dc=${spDc.trim()}',
      };
      final res = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      Map<String, dynamic>? decoded;
      try {
        final raw = jsonDecode(res.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        } else if (raw is Map) {
          decoded = raw.cast<String, dynamic>();
        }
      } catch (_) {}
      return (json: decoded, statusCode: res.statusCode, rawBody: res.body);
    }

    var first = await callOnce();
    final totpExpired =
        first.json != null && first.json!['totpVerExpired'] != null;
    if (!disableRemoteRefresh &&
        (first.statusCode == 400 || totpExpired)) {
      await refreshFromWeb(client, force: true);
      final serverSec = await fetchServerTimeSeconds(client);
      first = await callOnce(overrideServerSec: serverSec);
    }
    return first;
  }

  /// Intercambia `clientId` + `clientVersion` por un `client-token` valido
  /// para las peticiones `api-partner.spotify.com/pathfinder/v2/query`.
  Future<({String token, DateTime? expiresAt})?> fetchClientToken(
    http.Client client, {
    String? overrideClientId,
    String? overrideClientVersion,
  }) async {
    final cid = (overrideClientId != null && overrideClientId.trim().isNotEmpty)
        ? overrideClientId.trim()
        : clientId;
    final cver =
        (overrideClientVersion != null &&
            overrideClientVersion.trim().isNotEmpty)
        ? overrideClientVersion.trim()
        : clientVersion;

    final body = jsonEncode({
      'client_data': {
        'client_version': cver,
        'client_id': cid,
        'js_sdk_data': const {
          'device_brand': 'unknown',
          'device_model': 'unknown',
          'os': 'linux',
          'os_version': 'unknown',
          'device_id': '11111111111111111111111111111111',
          'device_type': 'computer',
        },
      },
    });
    final res = await client
        .post(
          Uri.https('clienttoken.spotify.com', '/v1/clienttoken'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'User-Agent': webUserAgent,
          },
          body: body,
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return null;
      final granted = decoded['granted_token'];
      if (granted is! Map) return null;
      final tok = granted['token']?.toString().trim() ?? '';
      if (tok.isEmpty) return null;
      final refreshAfter = (granted['refresh_after_seconds'] as num?)?.toInt();
      final exp = refreshAfter != null && refreshAfter > 0
          ? DateTime.now().add(Duration(seconds: refreshAfter))
          : DateTime.now().add(const Duration(hours: 6));
      return (token: tok, expiresAt: exp);
    } catch (_) {
      return null;
    }
  }
}

/// Cliente GraphQL Pathfinder v2 (`api-partner.spotify.com`) para sesiones
/// WebPlayer y cuentas Spotify Free que sufren HTTP 403 en `api.spotify.com/v1/*`.
class SpotifyPathfinderClient {
  SpotifyPathfinderClient({
    required this.client,
    required this.getUserWebToken,
    required this.getClientToken,
    required this.getClientTokenExpiresAt,
    required this.saveClientToken,
    this.getClientId,
    this.getClientVersion,
    SpotifyWebMetadata? metadata,
    this.autoAnonymousForPublic = true,
  }) : metadata = metadata ?? SpotifyWebMetadata();

  final http.Client client;
  final Future<String?> Function({bool forceRefresh}) getUserWebToken;
  final String? Function() getClientToken;
  final DateTime? Function() getClientTokenExpiresAt;
  final void Function(String token, DateTime? expiresAt) saveClientToken;
  final String? Function()? getClientId;
  final String? Function()? getClientVersion;
  final SpotifyWebMetadata metadata;
  final bool autoAnonymousForPublic;

  String? _anonAccessToken;
  DateTime? _anonExpiresAt;
  String? _anonClientId;

  String get _effectiveClientVersion {
    final v = getClientVersion?.call();
    if (v != null && v.trim().isNotEmpty) return v.trim();
    return metadata.clientVersion;
  }

  String get _effectiveClientId {
    final cid = getClientId?.call();
    if (cid != null && cid.trim().isNotEmpty) return cid.trim();
    if (_anonClientId != null && _anonClientId!.isNotEmpty) {
      return _anonClientId!;
    }
    return metadata.clientId;
  }

  Future<String?> _ensureClientToken({bool forceRefresh = false}) async {
    final current = getClientToken();
    final exp = getClientTokenExpiresAt();
    if (!forceRefresh &&
        current != null &&
        current.isNotEmpty &&
        (exp == null ||
            DateTime.now().isBefore(exp.subtract(const Duration(minutes: 2))))) {
      return current;
    }
    final fresh = await metadata.fetchClientToken(
      client,
      overrideClientId: _effectiveClientId,
      overrideClientVersion: _effectiveClientVersion,
    );
    if (fresh != null) {
      saveClientToken(fresh.token, fresh.expiresAt);
      return fresh.token;
    }
    return forceRefresh ? null : current;
  }

  Future<String?> _ensureAnonToken({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _anonAccessToken != null &&
        _anonExpiresAt != null &&
        DateTime.now().isBefore(
          _anonExpiresAt!.subtract(const Duration(minutes: 2)),
        )) {
      return _anonAccessToken;
    }
    final tok = await metadata.requestApiToken(client);
    final j = tok.json;
    if (tok.statusCode == 200 && j != null) {
      final at = j['accessToken']?.toString().trim() ?? '';
      if (at.isNotEmpty) {
        _anonAccessToken = at;
        final cid = j['clientId']?.toString().trim();
        if (cid != null && cid.isNotEmpty) _anonClientId = cid;
        final expMs = (j['accessTokenExpirationTimestampMs'] as num?)?.toInt();
        _anonExpiresAt = expMs != null && expMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(expMs)
            : DateTime.now().add(const Duration(minutes: 45));
        return _anonAccessToken;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> query(
    String operationName,
    Map<String, dynamic> variables, {
    bool allowAnonymousFallback = false,
  }) async {
    var userToken = await getUserWebToken(forceRefresh: false);
    var usingAnonymous = false;
    if (userToken == null || userToken.isEmpty) {
      if (!allowAnonymousFallback || !autoAnonymousForPublic) {
        throw SpotifyPathfinderException(
          403,
          'Se requiere sesion web de Spotify para leer tu biblioteca.',
          requiereLoginWeb: true,
        );
      }
      userToken = await _ensureAnonToken();
      usingAnonymous = true;
      if (userToken == null || userToken.isEmpty) {
        throw SpotifyPathfinderException(
          403,
          'No se pudo obtener token web de catalogo.',
          requiereLoginWeb: true,
        );
      }
    }

    var clientToken = await _ensureClientToken();
    var retriedAuth = false;
    var retriedClientToken = false;
    var retriedHash = false;

    while (true) {
      final hash = metadata.hashFor(operationName);
      if (hash.isEmpty) {
        throw SpotifyPathfinderException(
          500,
          'Operacion Pathfinder desconocida: $operationName',
        );
      }
      final payload = jsonEncode({
        'variables': variables,
        'operationName': operationName,
        'extensions': {
          'persistedQuery': {'version': 1, 'sha256Hash': hash},
        },
      });
      final headers = <String, String>{
        'Authorization': 'Bearer $userToken',
        'app-platform': 'WebPlayer',
        'spotify-app-version': _effectiveClientVersion,
        'Content-Type': 'application/json;charset=UTF-8',
        'Accept': 'application/json',
        'User-Agent': SpotifyWebMetadata.webUserAgent,
        if (clientToken != null && clientToken.isNotEmpty)
          'client-token': clientToken,
      };
      final res = await client
          .post(
            Uri.https('api-partner.spotify.com', '/pathfinder/v2/query'),
            headers: headers,
            body: payload,
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 401 && !retriedAuth) {
        retriedAuth = true;
        final refreshed = usingAnonymous
            ? await _ensureAnonToken(forceRefresh: true)
            : await getUserWebToken(forceRefresh: true);
        if (refreshed != null && refreshed.isNotEmpty) {
          userToken = refreshed;
          continue;
        }
      }

      if ((res.statusCode == 403 || res.statusCode == 401) &&
          !retriedClientToken) {
        retriedClientToken = true;
        final freshCt = await _ensureClientToken(forceRefresh: true);
        if (freshCt != null && freshCt.isNotEmpty) {
          clientToken = freshCt;
          continue;
        }
      }

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw SpotifyPathfinderException(
          res.statusCode,
          res.body.isNotEmpty ? res.body : 'HTTP ${res.statusCode}',
          requiereLoginWeb: res.statusCode == 401 || res.statusCode == 403,
        );
      }

      final decoded = jsonDecode(res.body);
      if (decoded is! Map) {
        throw SpotifyPathfinderException(502, 'Respuesta Pathfinder invalida.');
      }
      final map = decoded.cast<String, dynamic>();
      final errors = map['errors'];
      final rawData = map['data'];
      if (errors is List && errors.isNotEmpty) {
        final firstErr = errors.first;
        final errMsg = firstErr is Map
            ? (firstErr['message']?.toString() ?? '')
            : '$firstErr';
        final errCode = firstErr is Map && firstErr['extensions'] is Map
            ? (firstErr['extensions'] as Map)['code']?.toString() ?? ''
            : '';
        if (!retriedHash &&
            !metadata.disableRemoteRefresh &&
            (errMsg.contains('PersistedQueryNotFound') ||
                errCode == 'PERSISTED_QUERY_NOT_FOUND')) {
          retriedHash = true;
          await metadata.refreshFromWeb(client, force: true);
          continue;
        }
        final esAuthErr = _esErrorAuthGraphQl(errMsg, errCode);
        final dataInvalida = rawData == null ||
            (rawData is Map &&
                (rawData.isEmpty ||
                    (rawData.containsKey('me') && rawData['me'] == null)));
        if (esAuthErr || dataInvalida) {
          throw SpotifyPathfinderException(
            esAuthErr ? 401 : 403,
            errMsg.isNotEmpty ? errMsg : 'Error GraphQL en Pathfinder',
            requiereLoginWeb:
                !usingAnonymous && (esAuthErr || dataInvalida),
          );
        }
      }

      if (rawData == null) {
        throw SpotifyPathfinderException(
          502,
          'Pathfinder no devolvio datos.',
          requiereLoginWeb: !usingAnonymous,
        );
      }
      if (rawData is Map<String, dynamic>) return rawData;
      if (rawData is Map) return rawData.cast<String, dynamic>();
      return const {};
    }
  }

  static bool _esErrorAuthGraphQl(String msg, String code) {
    final lower = msg.toLowerCase();
    final upperCode = code.toUpperCase();
    return upperCode == 'UNAUTHENTICATED' ||
        upperCode == 'UNAUTHORIZED' ||
        upperCode == 'FORBIDDEN' ||
        lower.contains('unauthenticated') ||
        lower.contains('unauthorized') ||
        lower.contains('not authenticated') ||
        lower.contains('not logged in') ||
        lower.contains('forbidden') ||
        lower.contains('access token') ||
        lower.contains('token expired');
  }

  // ── Perfil y biblioteca ──────────────────────────────────────────────────

  Map<String, dynamic> _requireMeMap(Map<String, dynamic> data) {
    final me = data['me'];
    if (me is Map<String, dynamic>) return me;
    if (me is Map) return me.cast<String, dynamic>();
    throw SpotifyPathfinderException(
      401,
      'La sesion web no devolvio datos de cuenta.',
      requiereLoginWeb: true,
    );
  }

  Future<Map<String, dynamic>> meProfile() async {
    final data = await query('profileAttributes', const {});
    final me = _requireMeMap(data);
    final rawProfile = me['profile'];
    if (rawProfile is! Map) {
      throw SpotifyPathfinderException(
        401,
        'Perfil web no disponible; la sesion puede haber caducado.',
        requiereLoginWeb: true,
      );
    }
    final profile = rawProfile.cast<String, dynamic>();
    final uri = profile['uri']?.toString() ?? '';
    final username = profile['username']?.toString() ?? '';
    final name = profile['name']?.toString() ?? username;
    final avatarSources =
        (profile['avatar'] as Map?)?['sources'] as List<dynamic>? ?? const [];
    return {
      'id': username.isNotEmpty ? username : idDeSpotify(uri),
      'display_name': name.isNotEmpty ? name : username,
      'product': 'free',
      'uri': uri,
      'images': avatarSources,
    };
  }

  Map<String, dynamic> _requireLibraryV3(Map<String, dynamic> data) {
    final me = _requireMeMap(data);
    final lib = me['libraryV3'];
    if (lib is! Map) {
      throw SpotifyPathfinderException(
        401,
        'Biblioteca web no disponible en este momento.',
        requiereLoginWeb: true,
      );
    }
    final map = lib.cast<String, dynamic>();
    final typename = map['__typename']?.toString() ?? '';
    if (typename.contains('Error')) {
      throw SpotifyPathfinderException(
        403,
        map['message']?.toString() ?? typename,
      );
    }
    return map;
  }

  Future<ApiPage<Playlist>> myPlaylists({int limit = 50, int offset = 0}) async {
    final data = await query('libraryV3', {
      'filters': const ['Playlists'],
      'order': null,
      'textFilter': null,
      'features': const ['LIKED_SONGS', 'YOUR_EPISODES_V2'],
      'limit': limit,
      'offset': offset,
      'flatten': true,
      'expandedFolders': null,
      'folderUri': null,
      'includeFoldersWhenFlattening': true,
    });
    final lib = _requireLibraryV3(data);
    final rawItems = lib['items'] as List<dynamic>? ?? const [];
    final playlists = <Playlist>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final item = raw['item'];
      if (item is! Map) continue;
      final typename = item['__typename']?.toString() ?? '';
      if (typename != 'PlaylistResponseWrapper') continue;
      final plData = item['data'];
      if (plData is! Map || plData['__typename'] != 'Playlist') continue;
      final pl = _parsePlaylist(plData.cast<String, dynamic>());
      if (pl != null && pl.id.isNotEmpty) {
        playlists.add(pl);
      }
    }
    final total = (lib['totalCount'] as num?)?.toInt();
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null
            ? (offset + rawItems.length < total)
            : rawItems.length >= limit);
    return ApiPage(
      items: playlists,
      hasMore: hasMore,
      rawCount: rawItems.length,
      total: total,
    );
  }

  Future<ApiPage<Album>> myAlbums({int limit = 50, int offset = 0}) async {
    final data = await query('libraryV3', {
      'filters': const ['Albums'],
      'order': null,
      'textFilter': null,
      'features': const ['LIKED_SONGS', 'YOUR_EPISODES_V2'],
      'limit': limit,
      'offset': offset,
      'flatten': true,
      'expandedFolders': null,
      'folderUri': null,
      'includeFoldersWhenFlattening': true,
    });
    final lib = _requireLibraryV3(data);
    final rawItems = lib['items'] as List<dynamic>? ?? const [];
    final albums = <Album>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final item = raw['item'];
      if (item is! Map) continue;
      if (item['__typename'] != 'AlbumResponseWrapper') continue;
      final alData = item['data'];
      if (alData is! Map || alData['__typename'] != 'Album') continue;
      final album = _parseAlbum(alData.cast<String, dynamic>());
      if (album != null && album.id.isNotEmpty) albums.add(album);
    }
    final total = (lib['totalCount'] as num?)?.toInt();
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null
            ? (offset + rawItems.length < total)
            : rawItems.length >= limit);
    return ApiPage(
      items: albums,
      hasMore: hasMore,
      rawCount: rawItems.length,
      total: total,
    );
  }

  Future<({List<Artist> items, String? nextAfter})> followedArtists({
    int limit = 50,
    String? after,
  }) async {
    final offset = _parseOffsetCursor(after);
    final data = await query('libraryV3', {
      'filters': const ['Artists'],
      'order': null,
      'textFilter': null,
      'features': const ['LIKED_SONGS', 'YOUR_EPISODES_V2'],
      'limit': limit,
      'offset': offset,
      'flatten': true,
      'expandedFolders': null,
      'folderUri': null,
      'includeFoldersWhenFlattening': true,
    });
    final lib = _requireLibraryV3(data);
    final rawItems = lib['items'] as List<dynamic>? ?? const [];
    final artists = <Artist>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final item = raw['item'];
      if (item is! Map) continue;
      if (item['__typename'] != 'ArtistResponseWrapper') continue;
      final arData = item['data'];
      if (arData is! Map || arData['__typename'] != 'Artist') continue;
      final ar = _parseArtist(
        arData.cast<String, dynamic>(),
        fallbackUri: item['_uri']?.toString(),
      );
      if (ar != null && ar.id.isNotEmpty) artists.add(ar);
    }
    final total = (lib['totalCount'] as num?)?.toInt();
    final nextOffset = offset + rawItems.length;
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null ? nextOffset < total : rawItems.length >= limit);
    return (
      items: artists,
      nextAfter: hasMore ? 'offset:$nextOffset' : null,
    );
  }

  Future<ApiPage<Track>> savedTracks({int limit = 50, int offset = 0}) async {
    final data = await query('fetchLibraryTracks', {
      'offset': offset,
      'limit': limit,
    });
    final me = _requireMeMap(data);
    final lib = me['library'];
    final tracksRaw = lib is Map ? lib['tracks'] : null;
    if (tracksRaw is! Map) {
      throw SpotifyPathfinderException(
        401,
        'Tus canciones guardadas no estan disponibles en la sesion web.',
        requiereLoginWeb: true,
      );
    }
    final tracksNode = tracksRaw.cast<String, dynamic>();
    final rawItems = tracksNode['items'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final wrapper = raw['track'] as Map? ?? raw;
      final fallbackUri = wrapper['_uri']?.toString();
      final tData =
          wrapper['data'] as Map? ?? (wrapper['name'] != null ? wrapper : null);
      if (tData is! Map) continue;
      final track = _parseTrack(
        tData.cast<String, dynamic>(),
        fallbackUri: fallbackUri,
      );
      if (track != null) tracks.add(track);
    }
    final total = (tracksNode['totalCount'] as num?)?.toInt();
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null
            ? (offset + rawItems.length < total)
            : rawItems.length >= limit);
    return ApiPage(
      items: tracks,
      hasMore: hasMore,
      rawCount: rawItems.length,
      total: total,
    );
  }

  Future<({Playlist? playlist, ApiPage<Track> tracks})> playlistDetails(
    String id, {
    int limit = 100,
    int offset = 0,
  }) async {
    final data = await query('fetchPlaylist', {
      'uri': 'spotify:playlist:$id',
      'offset': offset,
      'limit': limit,
      'enableWatchFeedEntrypoint': false,
    }, allowAnonymousFallback: true);
    final pl = data['playlistV2'] as Map<String, dynamic>?;
    if (pl == null) {
      return (playlist: null, tracks: const ApiPage<Track>.empty());
    }
    final meta = _parsePlaylist(pl, fallbackId: id);
    final content = pl['content'] as Map<String, dynamic>? ?? const {};
    final rawItems = content['items'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final itemV2 = raw['itemV2'] as Map?;
      if (itemV2 == null) continue;
      final tData = itemV2['data'];
      if (tData is! Map) continue;
      final t = _parseTrack(
        tData.cast<String, dynamic>(),
        fallbackUri: itemV2['_uri']?.toString(),
      );
      if (t != null) tracks.add(t);
    }
    final total = (content['totalCount'] as num?)?.toInt();
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null
            ? (offset + rawItems.length < total)
            : rawItems.length >= limit);
    return (
      playlist: meta,
      tracks: ApiPage(
        items: tracks,
        hasMore: hasMore,
        rawCount: rawItems.length,
        total: total,
      ),
    );
  }

  Future<({Album? album, List<Track> tracks})> albumDetails(
    String id, {
    int limit = 100,
    int offset = 0,
  }) async {
    final data = await query('getAlbum', {
      'uri': 'spotify:album:$id',
      'locale': '',
      'offset': offset,
      'limit': limit,
    }, allowAnonymousFallback: true);
    final union = data['albumUnion'] as Map<String, dynamic>?;
    if (union == null || union['__typename'] != 'Album') {
      return (album: null, tracks: const <Track>[]);
    }
    final album = _parseAlbum(union, fallbackId: id);
    final tracksV2 = union['tracksV2'] as Map<String, dynamic>? ?? const {};
    final rawItems = tracksV2['items'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final tData = (raw['track'] as Map?) ?? raw['data'] as Map? ?? raw;
      final t = _parseTrack(
        tData.cast<String, dynamic>(),
        fallbackAlbumName: album?.name,
        fallbackAlbumArtSources:
            (union['coverArt'] as Map?)?['sources'] as List<dynamic>?,
      );
      if (t != null) tracks.add(t);
    }
    return (album: album, tracks: tracks);
  }

  Future<({Artist? artist, List<Track> topTracks, List<Album> albums})>
      artistOverview(String id) async {
    final data = await query('queryArtistOverview', {
      'uri': 'spotify:artist:$id',
      'locale': '',
    }, allowAnonymousFallback: true);
    final union = data['artistUnion'] as Map<String, dynamic>?;
    if (union == null || union['__typename'] != 'Artist') {
      return (
        artist: null,
        topTracks: const <Track>[],
        albums: const <Album>[],
      );
    }
    final artist = _parseArtist(union, fallbackUri: 'spotify:artist:$id');
    final disc = union['discography'] as Map<String, dynamic>? ?? const {};

    final topRaw =
        (disc['topTracks'] as Map?)?['items'] as List<dynamic>? ?? const [];
    final topTracks = <Track>[];
    for (final raw in topRaw) {
      if (raw is! Map) continue;
      final tData = (raw['track'] as Map?) ?? raw;
      final t = _parseTrack(tData.cast<String, dynamic>());
      if (t != null) topTracks.add(t);
    }

    final albums = <Album>[];
    final vistos = <String>{};
    void addReleasesFromGroup(String key, String fallbackGroup) {
      final groupItems =
          (disc[key] as Map?)?['items'] as List<dynamic>? ?? const [];
      for (final raw in groupItems) {
        if (raw is! Map) continue;
        final releases =
            (raw['releases'] as Map?)?['items'] as List<dynamic>? ?? const [];
        for (final rel in releases) {
          if (rel is! Map) continue;
          final al = _parseAlbum(
            rel.cast<String, dynamic>(),
            fallbackGroup: fallbackGroup,
            fallbackArtists: artist == null
                ? const []
                : [
                    ArtistaDePista(
                      id: artist.id,
                      uri: artist.uri,
                      name: artist.name,
                    ),
                  ],
          );
          if (al != null && al.id.isNotEmpty && vistos.add(al.id)) {
            albums.add(al);
          }
        }
      }
    }

    addReleasesFromGroup('albums', 'album');
    addReleasesFromGroup('singles', 'single');
    addReleasesFromGroup('compilations', 'compilation');

    return (artist: artist, topTracks: topTracks, albums: albums);
  }

  /// Obtiene secciones de la portada Inicio (`home`) y las descompone en pistas,
  /// albumes, artistas y URIs de playlists recomendadas para nutrir `HomeStore`.
  Future<
    ({
      List<Track> tracks,
      List<Album> albums,
      List<Artist> artists,
      List<Playlist> playlists,
    })
  > homeSections({
    String timeZone = '',
    int sectionItemsLimit = 10,
    bool allowAnonymousFallback = false,
  }) async {
    final data = await query('home', {
      'timeZone': timeZone,
      'sp_t': '',
      'facet': '',
      'sectionItemsLimit': sectionItemsLimit,
      'homeEndUserIntegration': 'INTEGRATION_WEB_PLAYER',
      'includeHomeChapterVideoCards': false,
      'includeEpisodeContentRatingsV2': false,
    }, allowAnonymousFallback: allowAnonymousFallback);
    final home = data['home'] as Map<String, dynamic>? ?? const {};
    final sc = home['sectionContainer'] as Map<String, dynamic>? ?? const {};
    final sections =
        (sc['sections'] as Map?)?['items'] as List<dynamic>? ?? const [];

    final tracks = <Track>[];
    final albums = <Album>[];
    final artists = <Artist>[];
    final playlists = <Playlist>[];
    final seenTracks = <String>{};
    final seenAlbums = <String>{};
    final seenArtists = <String>{};
    final seenPlaylists = <String>{};

    for (final sec in sections) {
      if (sec is! Map) continue;
      final sItems =
          (sec['sectionItems'] as Map?)?['items'] as List<dynamic>? ?? const [];
      for (final entry in sItems) {
        if (entry is! Map) continue;
        final content = entry['content'] as Map<String, dynamic>?;
        if (content == null) continue;
        final type = content['__typename']?.toString() ?? '';
        final inner = content['data'];
        if (inner is! Map) continue;
        final map = inner.cast<String, dynamic>();
        if (type == 'TrackResponseWrapper' || map['__typename'] == 'Track') {
          final t = _parseTrack(map);
          if (t != null && seenTracks.add(t.uri)) tracks.add(t);
        } else if (type == 'AlbumResponseWrapper' ||
            map['__typename'] == 'Album') {
          final al = _parseAlbum(map);
          if (al != null && al.id.isNotEmpty && seenAlbums.add(al.id)) {
            albums.add(al);
          }
        } else if (type == 'ArtistResponseWrapper' ||
            map['__typename'] == 'Artist') {
          final ar = _parseArtist(map);
          if (ar != null && ar.id.isNotEmpty && seenArtists.add(ar.id)) {
            artists.add(ar);
          }
        } else if (type == 'PlaylistResponseWrapper' ||
            map['__typename'] == 'Playlist') {
          final pl = _parsePlaylist(map);
          if (pl != null && pl.id.isNotEmpty && seenPlaylists.add(pl.id)) {
            playlists.add(pl);
          }
        }
      }
    }

    return (
      tracks: tracks,
      albums: albums,
      artists: artists,
      playlists: playlists,
    );
  }

  Future<SearchResults> searchDesktop(
    String q, {
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await query('searchDesktop', {
      'searchTerm': q,
      'offset': offset,
      'limit': limit,
      'numberOfTopResults': 5,
      'includeAudiobooks': false,
      'includeArtistHasConcertsField': false,
      'includePreReleases': false,
      'includeLocalConcertsField': false,
      'includeAuthors': false,
    }, allowAnonymousFallback: true);
    final sv2 = data['searchV2'] as Map<String, dynamic>? ?? const {};

    // Canciones
    final tNode = sv2['tracksV2'] as Map<String, dynamic>? ?? const {};
    final tRaw = tNode['items'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];
    for (final raw in tRaw) {
      if (raw is! Map) continue;
      final wrapper = raw['item'] as Map?;
      final tData = wrapper?['data'];
      if (tData is! Map) continue;
      final t = _parseTrack(
        tData.cast<String, dynamic>(),
        fallbackUri: wrapper?['_uri']?.toString(),
      );
      if (t != null) tracks.add(t);
    }

    // Playlists
    final pNode = sv2['playlists'] as Map<String, dynamic>? ?? const {};
    final pRaw = pNode['items'] as List<dynamic>? ?? const [];
    final playlists = <Playlist>[];
    for (final raw in pRaw) {
      if (raw is! Map) continue;
      final pData = raw['data'];
      if (pData is! Map) continue;
      final pl = _parsePlaylist(pData.cast<String, dynamic>());
      if (pl != null && pl.id.isNotEmpty) playlists.add(pl);
    }

    // Artistas
    final arNode = sv2['artists'] as Map<String, dynamic>? ?? const {};
    final arRaw = arNode['items'] as List<dynamic>? ?? const [];
    final artists = <Artist>[];
    for (final raw in arRaw) {
      if (raw is! Map) continue;
      final aData = raw['data'];
      if (aData is! Map) continue;
      final ar = _parseArtist(aData.cast<String, dynamic>());
      if (ar != null && ar.id.isNotEmpty) artists.add(ar);
    }

    // Albumes
    final alNode = sv2['albumsV2'] as Map<String, dynamic>? ?? const {};
    final alRaw = alNode['items'] as List<dynamic>? ?? const [];
    final albums = <Album>[];
    for (final raw in alRaw) {
      if (raw is! Map) continue;
      final aData = raw['data'];
      if (aData is! Map) continue;
      final al = _parseAlbum(aData.cast<String, dynamic>());
      if (al != null && al.id.isNotEmpty) albums.add(al);
    }

    // Podcasts
    final poNode = sv2['podcasts'] as Map<String, dynamic>? ?? const {};
    final poRaw = poNode['items'] as List<dynamic>? ?? const [];
    final podcasts = <Podcast>[];
    for (final raw in poRaw) {
      if (raw is! Map) continue;
      final poData = raw['data'];
      if (poData is! Map) continue;
      final uri = poData['uri']?.toString() ?? '';
      final id = idDeSpotify(uri);
      final name = poData['name']?.toString() ?? '';
      if (id.isEmpty || name.isEmpty) continue;
      final publisher =
          (poData['publisher'] as Map?)?['name']?.toString() ?? '';
      final sources =
          (poData['coverArt'] as Map?)?['sources'] as List<dynamic>?;
      podcasts.add(
        Podcast(
          id: id,
          name: name,
          publisher: publisher,
          description: '',
          art: _pickSource(sources, small: false),
        ),
      );
    }

    bool moreFor(Map<String, dynamic> node, int count) {
      final total = (node['totalCount'] as num?)?.toInt();
      if (total != null) return offset + count < total && count > 0;
      final paging = node['pagingInfo'] as Map?;
      return paging?['nextOffset'] != null && count > 0;
    }

    return SearchResults(
      tracks: ApiPage(
        items: tracks,
        hasMore: moreFor(tNode, tRaw.length),
        rawCount: tRaw.length,
        total: (tNode['totalCount'] as num?)?.toInt(),
      ),
      playlists: ApiPage(
        items: playlists,
        hasMore: moreFor(pNode, pRaw.length),
        rawCount: pRaw.length,
        total: (pNode['totalCount'] as num?)?.toInt(),
      ),
      artists: ApiPage(
        items: artists,
        hasMore: moreFor(arNode, arRaw.length),
        rawCount: arRaw.length,
        total: (arNode['totalCount'] as num?)?.toInt(),
      ),
      albums: ApiPage(
        items: albums,
        hasMore: moreFor(alNode, alRaw.length),
        rawCount: alRaw.length,
        total: (alNode['totalCount'] as num?)?.toInt(),
      ),
      podcasts: ApiPage(
        items: podcasts,
        hasMore: moreFor(poNode, poRaw.length),
        rawCount: poRaw.length,
        total: (poNode['totalCount'] as num?)?.toInt(),
      ),
    );
  }

  Future<List<bool>> areEntitiesInLibrary(List<String> uris) async {
    if (uris.isEmpty) return const [];
    final data = await query('areEntitiesInLibrary', {'uris': uris});
    final lookup = data['lookup'] as List<dynamic>? ?? const [];
    return [
      for (var i = 0; i < uris.length; i++)
        i < lookup.length &&
            lookup[i] is Map &&
            ((lookup[i] as Map)['data'] as Map?)?['saved'] == true,
    ];
  }

  Future<void> addToLibrary(List<String> uris) async {
    if (uris.isEmpty) return;
    await query('addToLibrary', {
      'libraryItemUris': uris,
      'interactionId': null,
    });
  }

  Future<void> removeFromLibrary(List<String> uris) async {
    if (uris.isEmpty) return;
    await query('removeFromLibrary', {'libraryItemUris': uris});
  }

  Future<void> addToPlaylist(String playlistId, List<String> uris) async {
    if (uris.isEmpty) return;
    await query('addToPlaylist', {
      'playlistUri': 'spotify:playlist:$playlistId',
      'playlistItemUris': uris,
      'newPosition': const {'moveType': 'BOTTOM_OF_PLAYLIST', 'fromUid': null},
      'interactionId': null,
    });
  }

  Future<void> removeFromPlaylist(String playlistId, List<String> uris) async {
    if (uris.isEmpty) return;
    // Busca los uids reales de los items en la playlist antes de mutar.
    final data = await query('fetchPlaylist', {
      'uri': 'spotify:playlist:$playlistId',
      'offset': 0,
      'limit': 250,
      'enableWatchFeedEntrypoint': false,
    });
    final rawItems =
        ((data['playlistV2'] as Map?)?['content'] as Map?)?['items']
            as List<dynamic>? ??
        const [];
    final targets = uris.toSet();
    final uids = <String>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final uid = raw['uid']?.toString() ?? '';
      if (uid.isEmpty) continue;
      final itemV2 = raw['itemV2'] as Map?;
      final tUri =
          ((itemV2?['data'] as Map?)?['uri'] ?? itemV2?['_uri'])?.toString() ??
          '';
      if (targets.contains(tUri)) uids.add(uid);
    }
    if (uids.isEmpty) return;
    await query('removeFromPlaylist', {
      'playlistUri': 'spotify:playlist:$playlistId',
      'uids': uids,
    });
  }

  Future<ApiPage<PodcastEpisode>> podcastEpisodes(
    String showId, {
    int offset = 0,
    int limit = 20,
  }) async {
    final data = await query('queryPodcastEpisodes', {
      'uri': 'spotify:show:$showId',
      'offset': offset,
      'limit': limit,
      'includeEpisodeContentRatingsV2': false,
    }, allowAnonymousFallback: true);
    final epNode =
        ((data['podcastUnionV2'] as Map?)?['episodesV2'])
            as Map<String, dynamic>? ??
        const {};
    final rawItems = epNode['items'] as List<dynamic>? ?? const [];
    final eps = <PodcastEpisode>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final eData = (raw['entity'] as Map?)?['data'] as Map? ?? raw;
      final uri = eData['uri']?.toString() ?? '';
      final id = idDeSpotify(uri);
      final name = eData['name']?.toString() ?? '';
      if (id.isEmpty || name.isEmpty) continue;
      final showName =
          ((eData['podcastV2'] as Map?)?['data'] as Map?)?['name']
              ?.toString() ??
          '';
      final sources =
          (eData['coverArt'] as Map?)?['sources'] as List<dynamic>?;
      final durMs =
          ((eData['duration'] as Map?)?['totalMilliseconds'] as num?)
              ?.toInt() ??
          0;
      final relDate =
          ((eData['releaseDate'] as Map?)?['isoString']?.toString() ?? '')
              .split('T')
              .first;
      eps.add(
        PodcastEpisode(
          track: Track(
            id: id,
            uri: uri,
            name: name,
            artists: showName,
            album: showName,
            artSmall: _pickSource(sources, small: true),
            artMedium: _pickSource(sources, small: false),
            durationMs: durMs,
            isLocal: false,
          ),
          releaseDate: relDate,
          description: eData['description']?.toString() ?? '',
          playable: (eData['playability'] as Map?)?['playable'] != false,
        ),
      );
    }
    final total = (epNode['totalCount'] as num?)?.toInt();
    final hasMore =
        rawItems.isNotEmpty &&
        (total != null
            ? (offset + rawItems.length < total)
            : rawItems.length >= limit);
    return ApiPage(
      items: eps,
      hasMore: hasMore,
      rawCount: rawItems.length,
      total: total,
    );
  }

  // ── Mappers defensivos de objetos Pathfinder ─────────────────────────────

  static int _parseOffsetCursor(String? cursor) {
    if (cursor == null || cursor.isEmpty) return 0;
    if (cursor.startsWith('offset:')) {
      return int.tryParse(cursor.substring(7)) ?? 0;
    }
    return int.tryParse(cursor) ?? 0;
  }

  static String? _pickSource(List<dynamic>? sources, {required bool small}) {
    if (sources == null || sources.isEmpty) return null;
    final maps = [
      for (final s in sources)
        if (s is Map && (s['url']?.toString().isNotEmpty ?? false)) s,
    ];
    if (maps.isEmpty) return null;
    if (small) {
      Map? smallest;
      for (final m in maps) {
        final w = (m['width'] as num?)?.toInt() ?? 99999;
        final sw = (smallest?['width'] as num?)?.toInt() ?? 99999;
        if (smallest == null || w < sw) smallest = m;
      }
      return smallest?['url']?.toString();
    }
    Map? preferred;
    for (final m in maps) {
      final w = (m['width'] as num?)?.toInt() ?? 0;
      if (w >= 250 && w <= 400) {
        preferred = m;
        break;
      }
    }
    preferred ??= maps.reduce((a, b) {
      final wa = (a['width'] as num?)?.toInt() ?? 0;
      final wb = (b['width'] as num?)?.toInt() ?? 0;
      return wb > wa ? b : a;
    });
    return preferred['url']?.toString();
  }

  static List<ArtistaDePista> _parseTrackArtists(Map<String, dynamic> map) {
    final container = map['artists'] ?? map['firstArtist'];
    final items = container is Map
        ? container['items'] as List<dynamic>?
        : container as List<dynamic>?;
    final list = <ArtistaDePista>[];
    for (final raw in items ?? const []) {
      if (raw is! Map) continue;
      final uri = raw['uri']?.toString() ?? '';
      final id = idDeSpotify(uri);
      final name =
          (raw['profile'] as Map?)?['name']?.toString() ??
          raw['name']?.toString() ??
          '';
      if (id.isEmpty && name.isEmpty) continue;
      list.add(
        ArtistaDePista(
          id: id,
          uri: uri.isNotEmpty ? uri : (id.isEmpty ? '' : 'spotify:artist:$id'),
          name: name,
        ),
      );
    }
    if (list.isEmpty && map['firstArtist'] is Map) {
      final firstItems =
          (map['firstArtist'] as Map)['items'] as List<dynamic>? ?? const [];
      for (final raw in firstItems) {
        if (raw is! Map) continue;
        final uri = raw['uri']?.toString() ?? '';
        final id = idDeSpotify(uri);
        final name = (raw['profile'] as Map?)?['name']?.toString() ?? '';
        if (id.isEmpty && name.isEmpty) continue;
        list.add(
          ArtistaDePista(
            id: id,
            uri: uri.isNotEmpty ? uri : 'spotify:artist:$id',
            name: name,
          ),
        );
      }
    }
    return list;
  }

  static Track? _parseTrack(
    Map<String, dynamic> map, {
    String? fallbackUri,
    String? fallbackAlbumName,
    List<dynamic>? fallbackAlbumArtSources,
  }) {
    final uri = (map['uri']?.toString().isNotEmpty ?? false)
        ? map['uri'].toString()
        : (fallbackUri ?? '');
    if (uri.isEmpty) return null;
    final id = idDeSpotify(uri);
    final name = map['name']?.toString() ?? '';
    if (id.isEmpty || name.isEmpty) return null;

    final artistsList = _parseTrackArtists(map);
    final albumNode = map['albumOfTrack'] as Map<String, dynamic>?;
    final albumName = albumNode?['name']?.toString() ?? fallbackAlbumName ?? '';
    final sources =
        (albumNode?['coverArt'] as Map?)?['sources'] as List<dynamic>? ??
        fallbackAlbumArtSources;
    final durMs =
        ((map['duration'] as Map?)?['totalMilliseconds'] as num?)?.toInt() ??
        ((map['trackDuration'] as Map?)?['totalMilliseconds'] as num?)
            ?.toInt() ??
        0;

    return Track(
      id: id,
      uri: uri,
      name: name,
      artists: artistsList.map((a) => a.name).join(', '),
      listaDeArtistas: artistsList,
      album: albumName,
      artSmall: _pickSource(sources, small: true),
      artMedium: _pickSource(sources, small: false),
      durationMs: durMs,
      isLocal: false,
    );
  }

  static Playlist? _parsePlaylist(
    Map<String, dynamic> map, {
    String? fallbackId,
  }) {
    final uri = map['uri']?.toString() ?? '';
    final id = idDeSpotify(uri).isNotEmpty
        ? idDeSpotify(uri)
        : (fallbackId ?? '');
    if (id.isEmpty) return null;
    final resolvedUri = uri.isNotEmpty ? uri : 'spotify:playlist:$id';
    final name = map['name']?.toString() ?? '';
    if (name.isEmpty) return null;

    final ownerData = (map['ownerV2'] as Map?)?['data'] as Map? ?? const {};
    final ownerName = ownerData['name']?.toString() ?? '';
    final ownerUri = ownerData['uri']?.toString() ?? '';
    final ownerId = ownerData['username']?.toString().isNotEmpty == true
        ? ownerData['username'].toString()
        : idDeSpotify(ownerUri);

    List<dynamic>? sources;
    final imagesNode = map['images'];
    if (imagesNode is Map) {
      final items = imagesNode['items'] as List<dynamic>?;
      if (items != null && items.isNotEmpty && items.first is Map) {
        sources = (items.first as Map)['sources'] as List<dynamic>?;
      }
      sources ??= imagesNode['sources'] as List<dynamic>?;
    }

    final totalCount =
        ((map['content'] as Map?)?['totalCount'] as num?)?.toInt() ?? 0;

    return Playlist(
      id: id,
      uri: resolvedUri,
      name: name,
      owner: ownerName,
      ownerId: ownerId,
      art: _pickSource(sources, small: true) ??
          _pickSource(sources, small: false),
      trackCount: totalCount,
    );
  }

  static Album? _parseAlbum(
    Map<String, dynamic> map, {
    String? fallbackId,
    String? fallbackGroup,
    List<ArtistaDePista>? fallbackArtists,
  }) {
    final uri = map['uri']?.toString() ?? '';
    final id = idDeSpotify(uri).isNotEmpty
        ? idDeSpotify(uri)
        : (fallbackId ?? '');
    if (id.isEmpty) return null;
    final name = map['name']?.toString() ?? '';
    if (name.isEmpty) return null;

    var artistList = _parseTrackArtists(map);
    if (artistList.isEmpty && fallbackArtists != null) {
      artistList = fallbackArtists;
    }

    final sources = (map['coverArt'] as Map?)?['sources'] as List<dynamic>?;
    final dateNode = map['date'] as Map?;
    String? releaseDate = dateNode?['isoString']?.toString();
    if (releaseDate != null && releaseDate.contains('T')) {
      releaseDate = releaseDate.split('T').first;
    } else if (releaseDate == null && dateNode?['year'] != null) {
      releaseDate = '${dateNode!['year']}';
    }

    final rawType = (map['type']?.toString() ?? fallbackGroup ?? '')
        .toLowerCase();
    final tracksTotal =
        ((map['tracksV2'] as Map?)?['totalCount'] as num?)?.toInt() ??
        ((map['tracks'] as Map?)?['totalCount'] as num?)?.toInt() ??
        0;

    return Album(
      id: id,
      uri: uri.isNotEmpty ? uri : 'spotify:album:$id',
      name: name,
      artists: artistList.map((a) => a.name).join(', '),
      listaDeArtistas: artistList,
      art: _pickSource(sources, small: false),
      releaseDate: releaseDate,
      albumGroup: rawType,
      totalTracks: tracksTotal,
    );
  }

  static Artist? _parseArtist(
    Map<String, dynamic> map, {
    String? fallbackUri,
  }) {
    final uri = (map['uri']?.toString().isNotEmpty ?? false)
        ? map['uri'].toString()
        : (fallbackUri ?? '');
    final id = idDeSpotify(uri);
    if (id.isEmpty) return null;
    final name =
        (map['profile'] as Map?)?['name']?.toString() ??
        map['name']?.toString() ??
        '';
    if (name.isEmpty) return null;

    var sources =
        ((map['visuals'] as Map?)?['avatarImage'] as Map?)?['sources']
            as List<dynamic>?;
    sources ??=
        (((map['visualIdentity'] as Map?)?['squareCoverImage'] as Map?)?['image']
                as Map?)?['sources']
            as List<dynamic>?;
    final followers =
        ((map['stats'] as Map?)?['followers'] as num?)?.toInt() ?? 0;

    return Artist(
      id: id,
      uri: uri.isNotEmpty ? uri : 'spotify:artist:$id',
      name: name,
      art: _pickSource(sources, small: true) ??
          _pickSource(sources, small: false),
      artGrande: _pickSource(sources, small: false),
      followers: followers,
    );
  }
}

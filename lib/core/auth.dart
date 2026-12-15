import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'spotify_web_auth.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

class SpotifyAuth {
  SpotifyAuth(
    this.config, {
    http.Client? cliente,
    Future<void> Function(Duration)? esperar,
    this.directorio,
  })  : _http = cliente ?? http.Client(),
        _httpPropio = cliente == null,
        _esperar = esperar ?? Future<void>.delayed;

  final AppConfig config;
  final http.Client _http;
  final bool _httpPropio;
  final Future<void> Function(Duration) _esperar;
  final Directory? directorio;

  void close() {
    if (_httpPropio) _http.close();
  }

  String? _accessToken;
  DateTime _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _refreshToken;
  String _mode = 'pkce';
  String? _spDc;
  String? _webClientId;
  String? _clientToken;
  Set<String> _grantedScopes = const {};
  Future<void>? _refreshEnCurso;
  int _generacion = 0;

  static const _esperasTransitorias = [
    Duration(milliseconds: 250),
    Duration(milliseconds: 700),
    Duration(milliseconds: 1500),
  ];

  bool get isWebSession => _mode == 'web';
  String? get clientToken => _clientToken;
  bool get isLoggedIn =>
      _mode == 'web' ? (_accessToken != null || _spDc != null) : _refreshToken != null;

  bool hasScope(String scope) =>
      _mode == 'web' || _grantedScopes.contains(scope);

  bool _tokenVigente() =>
      _accessToken != null &&
      DateTime.now().isBefore(_expiresAt.subtract(const Duration(seconds: 60)));

  File get _tokenFile =>
      File(p.join((directorio ?? appDataDir()).path, 'tokens.json'));

  Future<void> loadStored() async {
    try {
      final f = _tokenFile;
      if (!await f.exists()) return;
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _mode = map['mode'] == 'web' ? 'web' : 'pkce';
      _refreshToken = map['refresh_token'] as String?;
      _spDc = map['sp_dc'] as String?;
      _webClientId = map['client_id'] as String?;
      _clientToken = map['client_token'] as String?;
      final cachedAccess = map['access_token'] as String?;
      final expMs = (map['expires_at'] as num?)?.toInt();
      if (_mode == 'web' && cachedAccess != null && cachedAccess.isNotEmpty) {
        _accessToken = cachedAccess;
        if (expMs != null) {
          _expiresAt = DateTime.fromMillisecondsSinceEpoch(expMs);
        }
      }
      final scopes = map['scope'] as String?;
      _grantedScopes = scopes == null ? const {} : scopes.split(' ').toSet();
    } catch (_) {
      _mode = 'pkce';
      _refreshToken = null;
      _accessToken = null;
      _spDc = null;
      _webClientId = null;
      _clientToken = null;
      _grantedScopes = const {};
    }
  }

  Future<void> _persist() async {
    if (!isLoggedIn) return;
    await _tokenFile.writeAsString(jsonEncode({
      'mode': _mode,
      if (_refreshToken != null) 'refresh_token': _refreshToken,
      if (_mode == 'web' && _accessToken != null) 'access_token': _accessToken,
      if (_mode == 'web') 'expires_at': _expiresAt.millisecondsSinceEpoch,
      if (_spDc != null) 'sp_dc': _spDc,
      if (_webClientId != null) 'client_id': _webClientId,
      if (_clientToken != null) 'client_token': _clientToken,
      'scope': _grantedScopes.join(' '),
    }));
  }

  Future<void> logout() async {
    _generacion++;
    _mode = 'pkce';
    _accessToken = null;
    _refreshToken = null;
    _spDc = null;
    _webClientId = null;
    _clientToken = null;
    _grantedScopes = const {};
    _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
    final f = _tokenFile;
    if (await f.exists()) await f.delete();
  }

  Future<String> accessToken() async {
    if (_tokenVigente()) return _accessToken!;
    if (!isLoggedIn) {
      throw AuthException('No hay sesión iniciada.');
    }
    await _asegurarRefresh();
    final token = _accessToken;
    if (token == null) {
      throw AuthException('No hay sesión iniciada.');
    }
    return token;
  }

  Future<void> forceRefresh({String? tokenFallido}) async {
    if (!isLoggedIn) throw AuthException('No hay sesión iniciada.');
    if (tokenFallido != null &&
        _accessToken != null &&
        _accessToken != tokenFallido &&
        _tokenVigente()) {
      return;
    }
    await _asegurarRefresh(ignorarCache: true, tokenFallido: tokenFallido);
  }

  Future<void> _asegurarRefresh({
    bool ignorarCache = false,
    String? tokenFallido,
  }) async {
    if (!ignorarCache && _tokenVigente()) return;
    if (tokenFallido != null &&
        _accessToken != null &&
        _accessToken != tokenFallido &&
        _tokenVigente()) {
      return;
    }

    final enCurso = _refreshEnCurso;
    if (enCurso != null) {
      await enCurso;
      if (!ignorarCache && _tokenVigente()) return;
      if (tokenFallido != null &&
          _accessToken != null &&
          _accessToken != tokenFallido &&
          _tokenVigente()) {
        return;
      }
      if (ignorarCache && isLoggedIn) {
        return _asegurarRefresh(
          ignorarCache: ignorarCache,
          tokenFallido: tokenFallido,
        );
      }
      return;
    }

    final gen = _generacion;
    final futuro = _refreshConReintentos(gen);
    _refreshEnCurso = futuro;
    try {
      await futuro;
    } finally {
      if (identical(_refreshEnCurso, futuro)) _refreshEnCurso = null;
    }
  }

  static bool _esEstadoTransitorio(int status) =>
      status == 408 || (status >= 500 && status < 600);

  Duration _esperaDeReintento(http.Response res, int intento) {
    final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
    if (retryAfter != null && retryAfter >= 0 && retryAfter <= 10) {
      return Duration(seconds: retryAfter + 1);
    }
    return _esperasTransitorias[intento];
  }

  Future<void> _refreshConReintentos(int gen) async {
    if (_mode == 'web') {
      await _refrescarSesionWeb(gen);
      return;
    }
    for (var intento = 0; ; intento++) {
      final refreshToken = _refreshToken;
      if (refreshToken == null || gen != _generacion) {
        throw AuthException('No hay sesión iniciada.');
      }

      final http.Response res;
      try {
        res = await _http
            .post(
              Uri.parse('https://accounts.spotify.com/api/token'),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {
                'grant_type': 'refresh_token',
                'refresh_token': refreshToken,
                'client_id': config.clientId,
              },
            )
            .timeout(const Duration(seconds: 15));
      } on Exception catch (e) {
        final esTransitorio = e is TimeoutException ||
            e is SocketException ||
            e is http.ClientException;
        if (esTransitorio &&
            intento < _esperasTransitorias.length &&
            gen == _generacion) {
          await _esperar(_esperasTransitorias[intento]);
          continue;
        }
        if (e is TimeoutException) {
          throw AuthException('Tiempo agotado renovando la sesión: $e');
        }
        if (e is SocketException || e is http.ClientException) {
          throw AuthException('Error de red al renovar la sesión: $e');
        }
        rethrow;
      }

      if (gen != _generacion || _refreshToken == null) {
        throw AuthException('No hay sesión iniciada.');
      }

      if (res.statusCode == 200) {
        _applyTokenResponse(jsonDecode(res.body) as Map<String, dynamic>);
        await _persist();
        return;
      }

      final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
      final puedeReintentar429 =
          res.statusCode == 429 && retryAfter != null && retryAfter <= 10;
      if ((_esEstadoTransitorio(res.statusCode) || puedeReintentar429) &&
          intento < _esperasTransitorias.length) {
        await _esperar(_esperaDeReintento(res, intento));
        continue;
      }

      if (res.statusCode == 400 && gen == _generacion) await logout();
      throw AuthException(
        'No se pudo renovar la sesión (${res.statusCode}): ${res.body}',
      );
    }
  }

  void _applyTokenResponse(Map<String, dynamic> body) {
    _accessToken = body['access_token'] as String;
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn));
    final newRefresh = body['refresh_token'] as String?;
    if (newRefresh != null) _refreshToken = newRefresh;
    final scope = body['scope'] as String?;
    if (scope != null) _grantedScopes = scope.split(' ').toSet();
  }

  Future<void> _refrescarSesionWeb(int gen) async {
    for (var intento = 0; ; intento++) {
      final spDc = _spDc;
      if (spDc == null || spDc.isEmpty || gen != _generacion) {
        if (gen == _generacion) await logout();
        throw AuthException(
          'Tu sesión web de Spotify ha caducado. Vuelve a iniciar sesión.',
        );
      }

      final SpotifyWebSession? renovada;
      try {
        renovada = await SpotifyWebAuth.refreshWithSpDc(_http, spDc);
      } on Exception catch (e) {
        final esTransitorio = e is TimeoutException ||
            e is SocketException ||
            e is http.ClientException ||
            e is HttpException;
        if (esTransitorio &&
            intento < _esperasTransitorias.length &&
            gen == _generacion) {
          await _esperar(_esperasTransitorias[intento]);
          continue;
        }
        if (e is TimeoutException) {
          throw AuthException('Tiempo agotado renovando la sesión web: $e');
        }
        if (e is SocketException ||
            e is http.ClientException ||
            e is HttpException) {
          throw AuthException('Error de red al renovar la sesión web: $e');
        }
        rethrow;
      }

      if (gen != _generacion) {
        throw AuthException('No hay sesión iniciada.');
      }
      if (renovada == null) {
        await logout();
        throw AuthException(
          'Tu sesión web de Spotify ha caducado. Vuelve a iniciar sesión.',
        );
      }

      _accessToken = renovada.accessToken;
      _expiresAt = renovada.expiresAt;
      _webClientId = renovada.clientId ?? _webClientId;
      _clientToken = renovada.clientToken ?? _clientToken;
      _spDc = renovada.spDc ?? _spDc;
      await _persist();
      return;
    }
  }

  /// Inicia sesion web interactiva sobre `open.spotify.com` sin Client ID.
  Future<void> loginWithWeb({
    SpotifyWebAuth? webAuth,
    Future<SpotifyWebSession> Function()? capturarWeb,
  }) async {
    final sesion = capturarWeb != null
        ? await capturarWeb()
        : await (webAuth ?? SpotifyWebAuth()).capturarSesion();
    _generacion++;
    _mode = 'web';
    _refreshToken = null;
    _accessToken = sesion.accessToken;
    _expiresAt = sesion.expiresAt;
    _webClientId = sesion.clientId;
    _clientToken = sesion.clientToken;
    _spDc = sesion.spDc;
    _grantedScopes = const {};
    await _persist();
  }

  Future<void> login() async {
    _mode = 'pkce';
    _spDc = null;
    _webClientId = null;
    _clientToken = null;
    final verifier = _randomVerifier();
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _randomVerifier().substring(0, 16);
    final redirectUri = 'http://127.0.0.1:$kRedirectPort/callback';

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, kRedirectPort);
    final completer = Completer<String>();

    unawaited(() async {
      await for (final req in server) {
        if (req.uri.path != '/callback') {
          req.response.statusCode = 404;
          await req.response.close();
          continue;
        }
        final error = req.uri.queryParameters['error'];
        final code = req.uri.queryParameters['code'];
        final gotState = req.uri.queryParameters['state'];

        final ok = error == null && code != null && gotState == state;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write(_resultPage(ok, error));
        await req.response.close();

        if (completer.isCompleted) continue;
        if (error != null) {
          completer.completeError(AuthException('Spotify rechazó el login: $error'));
        } else if (gotState != state) {
          completer.completeError(AuthException('El parámetro state no coincide.'));
        } else if (code != null) {
          completer.complete(code);
        }
      }
    }());

    try {
      final authUrl = Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': config.clientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'code_challenge_method': 'S256',
        'code_challenge': challenge,
        'state': state,
        'scope': kScopes.join(' '),
      });
      if (!await launchUrl(authUrl, mode: LaunchMode.externalApplication)) {
        throw AuthException('No se pudo abrir el navegador.');
      }

      final code = await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw AuthException('Se agotó el tiempo esperando el login.'),
      );

      final res = await _http.post(
        Uri.parse('https://accounts.spotify.com/api/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirectUri,
          'client_id': config.clientId,
          'code_verifier': verifier,
        },
      );
      if (res.statusCode != 200) {
        throw AuthException(_explainTokenError(res.statusCode, res.body));
      }
      _generacion++;
      _applyTokenResponse(jsonDecode(res.body) as Map<String, dynamic>);
      await _persist();
    } finally {
      await server.close(force: true);
    }
  }

  String _explainTokenError(int status, String body) {
    if (body.contains('redirect_uri') || body.contains('INVALID_CLIENT')) {
      return 'Spotify rechazó el Redirect URI. Comprueba que en el Dashboard '
          '(Settings → Redirect URIs) está exactamente:\n\n'
          '  http://127.0.0.1:$kRedirectPort/callback\n\n'
          'Con 127.0.0.1 literal (no "localhost") y sin barra final.';
    }
    return 'No se pudo canjear el código ($status): $body';
  }

  String _randomVerifier() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rnd = Random.secure();
    return List.generate(64, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  String _resultPage(bool ok, String? error) {
    final title = ok ? 'Sesión iniciada' : 'Algo ha fallado';
    final msg = ok
        ? 'Ya puedes cerrar esta pestaña y volver a NeoFy.'
        : 'Spotify devolvió: ${error ?? "respuesta inesperada"}';
    return '''
<!doctype html><html lang="es"><head><meta charset="utf-8">
<title>$title</title>
<style>
  body{font-family:system-ui,-apple-system,Segoe UI,sans-serif;background:#121212;color:#fff;
       display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
  .c{text-align:center;max-width:32rem;padding:2rem}
  h1{color:#1DB954;font-size:1.5rem;margin:0 0 .5rem}
  p{color:#b3b3b3;line-height:1.5}
</style></head>
<body><div class="c"><h1>$title</h1><p>$msg</p></div></body></html>''';
  }
}

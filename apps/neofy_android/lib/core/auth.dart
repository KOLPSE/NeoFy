import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'idioma.dart';
import 'motor.dart';

class AuthException implements Exception {
  AuthException(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Primera autorizacion: OAuth con PKCE en el navegador del sistema (la misma
/// que usa `librespot --enable-oauth` en Desktop). No hay WebView ni pagina
/// alojada por NeoFy: solo se abre `accounts.spotify.com` fuera de la app y se
/// escucha el retorno en 127.0.0.1. Despues la sesion queda guardada en
/// almacenamiento privado y no se vuelve a pedir.
class SpotifyAuth {
  SpotifyAuth(this.motor, {http.Client? cliente})
    : _http = cliente ?? http.Client();

  final Motor motor;
  final http.Client _http;

  // Mismo cliente y retorno que librespot (el unico registrado para 8898).
  static const clientId = '65b708073fc0480ea92a077233ca87bd';
  static const puerto = 8898;
  static const redirect = 'http://127.0.0.1:$puerto/login';
  static const scopes = [
    'app-remote-control',
    'playlist-modify',
    'playlist-modify-private',
    'playlist-modify-public',
    'playlist-read',
    'playlist-read-collaborative',
    'playlist-read-private',
    'streaming',
    'ugc-image-upload',
    'user-follow-modify',
    'user-follow-read',
    'user-library-modify',
    'user-library-read',
    'user-modify',
    'user-modify-playback-state',
    'user-modify-private',
    'user-personalized',
    'user-read-birthdate',
    'user-read-currently-playing',
    'user-read-email',
    'user-read-play-history',
    'user-read-playback-position',
    'user-read-playback-state',
    'user-read-private',
    'user-read-recently-played',
  ];

  static String aleatorio(int n) {
    const alfabeto =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(n, (_) => alfabeto[r.nextInt(alfabeto.length)]).join();
  }

  static String desafio(String verificador) => base64Url
      .encode(sha256.convert(utf8.encode(verificador)).bytes)
      .replaceAll('=', '');

  static Uri urlAutorizacion(String desafio, String estado) =>
      Uri.https('accounts.spotify.com', '/authorize', {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirect,
        'code_challenge_method': 'S256',
        'code_challenge': desafio,
        'state': estado,
        'scope': scopes.join(' '),
      });

  /// Devuelve el token de acceso inicial para abrir la sesion nativa.
  Future<String> iniciarSesion() async {
    final verificador = aleatorio(96);
    final estado = aleatorio(16);
    HttpServer servidor;
    try {
      servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, puerto);
    } on SocketException {
      throw AuthException(
        tr('El puerto {n} está ocupado. Cierra otra autorización e inténtalo de nuevo.', {'n': puerto}),
      );
    }
    final codigo = Completer<String>();
    final sub = servidor.listen((req) async {
      final q = req.uri.queryParameters;
      final ok = req.uri.path == '/login' && q['state'] == estado;
      req.response
        ..headers.contentType = ContentType.html
        ..write(
          ok && q.containsKey('code')
              ? '<meta charset=utf-8><body style="font-family:sans-serif;background:#121212;color:#fff;text-align:center;padding:3em">'
                    '<h2>${tr('NeoFy autorizado')}</h2><p>${tr('Ya puedes volver a NeoFy.')}</p>'
              : '<meta charset=utf-8><p>${tr('Autorización cancelada.')}</p>',
        );
      await req.response.close();
      if (codigo.isCompleted) return;
      if (ok && q.containsKey('code')) {
        codigo.complete(q['code']!);
      } else if (req.uri.path == '/login') {
        codigo.completeError(
          AuthException('${tr('Autorización rechazada')} (${q['error'] ?? '?'}).'),
        );
      }
    });
    try {
      await motor.abrirUrl(urlAutorizacion(desafio(verificador), estado).toString());
      final c = await codigo.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw AuthException(tr('Se agotó el tiempo de autorización.')),
      );
      // El navegador esta delante y Android puede cortar la red a una app en
      // segundo plano: se canjea el codigo al volver a NeoFy.
      await esperarPrimerPlano();
      return await canjear(c, verificador);
    } finally {
      await sub.cancel();
      await servidor.close(force: true);
    }
  }

  /// Espera a que la app este en primer plano (o devuelve ya si lo esta).
  @visibleForTesting
  static Future<void> esperarPrimerPlano() async {
    final estado = WidgetsBinding.instance.lifecycleState;
    if (estado == null || estado == AppLifecycleState.resumed) return;
    final listo = Completer<void>();
    final oyente = AppLifecycleListener(onResume: () {
      if (!listo.isCompleted) listo.complete();
    });
    try {
      await listo.future.timeout(const Duration(minutes: 3));
    } on TimeoutException {
      throw AuthException(tr('Vuelve a NeoFy para terminar la autorización.'));
    } finally {
      oyente.dispose();
    }
  }

  /// Canjea el codigo por un token. Reintenta los fallos de red (DNS, red
  /// recien recuperada) con espera creciente; un rechazo de Spotify no se reintenta.
  @visibleForTesting
  Future<String> canjear(
    String codigo,
    String verificador, {
    List<Duration> esperas = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
  }) async {
    for (var i = 0;; i++) {
      try {
        return await _canjearUnaVez(codigo, verificador);
      } on AuthException {
        rethrow;
      } catch (e) {
        if (i >= esperas.length) {
          throw AuthException(
            tr(
              'Sin conexión con accounts.spotify.com ({error}). Comprueba la red del móvil y que NeoFy tenga permitidos los datos en segundo plano.',
              {'error': e},
            ),
          );
        }
        await Future<void>.delayed(esperas[i]);
      }
    }
  }

  Future<String> _canjearUnaVez(String codigo, String verificador) async {
    final res = await _http
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'authorization_code',
            'code': codigo,
            'redirect_uri': redirect,
            'client_id': clientId,
            'code_verifier': verificador,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw AuthException('Spotify rechazó el código (${res.statusCode}).');
    }
    final token = (jsonDecode(res.body) as Map<String, dynamic>)['access_token'];
    if (token is! String || token.isEmpty) {
      throw AuthException(tr('Respuesta de autorización sin token.'));
    }
    return token;
  }
}

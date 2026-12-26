import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'clave.dart';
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
  SpotifyAuth(this.motor, {this.clave, http.Client? cliente})
    : _http = cliente ?? http.Client();

  final Motor motor;
  final ClaveSpotify? clave;
  final http.Client _http;

  // Mismo cliente y retorno que librespot (el unico registrado para 8898).
  static const clientId = '65b708073fc0480ea92a077233ca87bd';
  static const puerto = 8898;
  static const redirect = 'http://127.0.0.1:$puerto/login';

  /// El de la app de cada uno. Es el mismo que pide NeoFy en escritorio, asi que
  /// una app ya creada sirve aqui sin tocar nada.
  static const redirectPropio = 'http://127.0.0.1:$puerto/callback';
  static const scopesPropios = [
    'user-read-private',
    'user-read-playback-state',
    'user-modify-playback-state',
    'user-read-currently-playing',
    'playlist-read-private',
    'playlist-read-collaborative',
    'playlist-modify-private',
    'playlist-modify-public',
    'user-library-read',
    'user-library-modify',
    'user-follow-read',
    'user-follow-modify',
    'user-top-read',
    'user-read-recently-played',
  ];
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

  static Uri urlAutorizacion(
    String desafio,
    String estado, {
    String cliente = clientId,
    String retorno = redirect,
    List<String> permisos = scopes,
  }) =>
      Uri.https('accounts.spotify.com', '/authorize', {
        'response_type': 'code',
        'client_id': cliente,
        'redirect_uri': retorno,
        'code_challenge_method': 'S256',
        'code_challenge': desafio,
        'state': estado,
        'scope': permisos.join(' '),
      });

  /// La vuelta del navegador que se esta esperando, si hay una.
  Completer<void>? _vuelta;

  /// Se vuelve a la app sin terminar en el navegador.
  void cancelar() {
    if (_vuelta case final v? when !v.isCompleted) {
      v.completeError(AuthException(tr('Autorización cancelada.')));
    }
  }

  /// Autoriza en el navegador, en un solo paseo, lo que haga falta:
  /// - [clientId]: la app de Spotify del usuario, para la API oficial. Se guarda.
  /// - [musica]: la sesion con la que suena la musica. Devuelve su token.
  Future<String?> iniciarSesion({String? clientId, bool musica = true}) async {
    final propia = clientId == null
        ? null
        : _Permiso(cliente: clientId, retorno: redirectPropio, permisos: scopesPropios);
    final sesion = musica ? _Permiso(cliente: SpotifyAuth.clientId, retorno: redirect, permisos: scopes) : null;
    final permisos = [?propia, ?sesion];
    HttpServer servidor;
    try {
      servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, puerto);
    } on SocketException {
      throw AuthException(
        tr('El puerto {n} está ocupado. Cierra otra autorización e inténtalo de nuevo.', {'n': puerto}),
      );
    }
    final vuelta = _vuelta = Completer<void>();
    final sub = servidor.listen((req) async {
      final q = req.uri.queryParameters;
      final p = permisos.where((p) => Uri.parse(p.retorno).path == req.uri.path).firstOrNull;
      if (p == null) {
        req.response.statusCode = 404; // el icono de la pagina
        await req.response.close();
        return;
      }
      final ok = q['state'] == p.estado && q.containsKey('code');
      if (ok) p.codigo = q['code'];
      final siguiente = ok ? permisos.where((p) => p.codigo == null).firstOrNull : null;
      if (siguiente != null) {
        // Sin salir del navegador: Android no deja abrirlo otra vez desde atras.
        await req.response.redirect(siguiente.url);
        return;
      }
      req.response
        ..headers.contentType = ContentType.html
        ..write(
          ok
              ? '<meta charset=utf-8><body style="font-family:sans-serif;background:#121212;color:#fff;text-align:center;padding:3em">'
                    '<h2>${tr('NeoFy autorizado')}</h2><p>${tr('Ya puedes volver a NeoFy.')}</p>'
              : '<meta charset=utf-8><p>${tr('Autorización cancelada.')}</p>',
        );
      await req.response.close();
      if (vuelta.isCompleted) return;
      if (ok) {
        vuelta.complete();
      } else {
        vuelta.completeError(AuthException('${tr('Autorización rechazada')} (${q['error'] ?? '?'}).'));
      }
    });
    try {
      await motor.abrirUrl(permisos.first.url.toString());
      await vuelta.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw AuthException(tr('Se agotó el tiempo de autorización.')),
      );
      // El navegador esta delante y Android puede cortar la red a una app en
      // segundo plano: se canjea el codigo al volver a NeoFy.
      await esperarPrimerPlano();
      if (propia != null) {
        await clave!.guardar(clientId!, await _canjear(propia));
      }
      return sesion == null ? null : _acceso(await _canjear(sesion));
    } finally {
      _vuelta = null;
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
  Future<String> canjear(String codigo, String verificador, {List<Duration>? esperas}) async => _acceso(
    await _canjear(
      _Permiso(cliente: clientId, retorno: redirect, permisos: scopes, verificador: verificador)..codigo = codigo,
      esperas: esperas,
    ),
  );

  static const _esperas = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 4), Duration(seconds: 8)];

  Future<Map<String, dynamic>> _canjear(_Permiso p, {List<Duration>? esperas}) async {
    final pausas = esperas ?? _esperas;
    for (var i = 0;; i++) {
      try {
        return await _canjearUnaVez(p);
      } on AuthException {
        rethrow;
      } catch (e) {
        if (i >= pausas.length) {
          throw AuthException(
            tr(
              'Sin conexión con accounts.spotify.com ({error}). Comprueba la red del móvil y que NeoFy tenga permitidos los datos en segundo plano.',
              {'error': e},
            ),
          );
        }
        await Future<void>.delayed(pausas[i]);
      }
    }
  }

  Future<Map<String, dynamic>> _canjearUnaVez(_Permiso p) async {
    final res = await _http
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'authorization_code',
            'code': p.codigo!,
            'redirect_uri': p.retorno,
            'client_id': p.cliente,
            'code_verifier': p.verificador,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw AuthException(tr('Spotify rechazó el código ({n}).', {'n': res.statusCode}));
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  String _acceso(Map<String, dynamic> respuesta) {
    final token = respuesta['access_token'];
    if (token is! String || token.isEmpty) {
      throw AuthException(tr('Respuesta de autorización sin token.'));
    }
    return token;
  }
}

/// Una autorizacion pedida en el navegador.
class _Permiso {
  _Permiso({required this.cliente, required this.retorno, required this.permisos, String? verificador})
    : verificador = verificador ?? SpotifyAuth.aleatorio(96);

  final String cliente;
  final String retorno;
  final List<String> permisos;
  final String verificador;
  final String estado = SpotifyAuth.aleatorio(16);
  String? codigo;

  Uri get url => SpotifyAuth.urlAutorizacion(
    SpotifyAuth.desafio(verificador),
    estado,
    cliente: cliente,
    retorno: retorno,
    permisos: permisos,
  );
}

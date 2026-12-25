import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/spotify_pathfinder.dart';
import 'package:neofy/core/spotify_web_auth.dart';

class _FakeWebviewCookies extends Fake implements Webview {
  bool cerrada = false;

  @override
  Future<void> get onClose => Future<void>.delayed(const Duration(seconds: 10));

  @override
  void addScriptToExecuteOnDocumentCreated(String javaScript) {}

  @override
  Future<void> launch(String url, {bool triggerOnUrlRequestEvent = true}) async {}

  @override
  Future<String?> evaluateJavaScript(String javaScript) async {
    if (javaScript == SpotifyWebAuth.jsCapturaScript) {
      return jsonEncode({
        'host': 'open.spotify.com',
        'href': 'https://open.spotify.com/',
        'headerBearer': 'tok_tardio',
        'clientToken': 'ct_ok',
      });
    }
    return null;
  }

  // getAllCookies cae al Fake.noSuchMethod, forzando la ruta rawCookieReader.

  @override
  void close() {
    cerrada = true;
  }
}

class _Cookies extends Fake implements Webview {
  bool cerrada = false;

  @override
  void close() => cerrada = true;
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('neofy_sesion_web_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'refreshWithSpDc no devuelve null cuando /api/token da 400 y /get_access_token da 403',
    () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/token') {
          return http.Response('{"error":"bad_request"}', 400);
        }
        if (req.url.path == '/get_access_token') {
          return http.Response('403 URL Blocked (54113)', 403);
        }
        return http.Response('<html><body>sin session</body></html>', 200);
      });

      await expectLater(
        () => SpotifyWebAuth.refreshWithSpDc(
          client,
          'sp_dc_valido',
          metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        ),
        throwsA(isA<HttpException>()),
      );
    },
  );

  test(
    'SpotifyAuth conserva sp_dc y tokens.json ante fallo transitorio de /api/token + 403 legacy',
    () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/token') {
          return http.Response('{"error":"bad_request"}', 400);
        }
        if (req.url.path == '/get_access_token') {
          return http.Response('403 URL Blocked', 403);
        }
        return http.Response('<html></html>', 200);
      });

      final auth = SpotifyAuth(
        AppConfig(),
        cliente: client,
        esperar: (_) async {},
        directorio: tempDir,
        webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );
      await auth.loginWithWeb(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'tok_inicial',
          expiresAt: DateTime.now().add(const Duration(minutes: 40)),
          spDc: 'sp_dc_persistente',
        ),
      );

      final tokensFile = File('${tempDir.path}/tokens.json');
      expect(tokensFile.existsSync(), isTrue);
      expect(File('${tempDir.path}/tokens.json.tmp').existsSync(), isFalse);

      await expectLater(
        () => auth.forceRefresh(tokenFallido: 'tok_inicial'),
        throwsA(isA<AuthException>()),
      );
      expect(auth.isLoggedIn, isTrue);

      final saved =
          jsonDecode(tokensFile.readAsStringSync()) as Map<String, dynamic>;
      expect(saved['sp_dc'], 'sp_dc_persistente');
    },
  );

  test('refreshWithSpDc devuelve null cuando /api/token responde 401', () async {
    final client = MockClient((req) async {
      return http.Response('{"error":"unauthorized"}', 401);
    });
    final res = await SpotifyWebAuth.refreshWithSpDc(
      client,
      'sp_dc_expirado',
      metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
    );
    expect(res, isNull);
  });

  test(
    'capturarSesion espera unos ciclos por sp_dc antes de cerrar la ventana',
    () async {
      final webview = _FakeWebviewCookies();
      var llamadasCookie = 0;
      final httpMock = MockClient((req) async {
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({
              'granted_token': {'token': 'ct_ok', 'refresh_after_seconds': 3600},
            }),
            200,
          );
        }
        if (req.url.host == 'api-partner.spotify.com') {
          return http.Response(
            jsonEncode({
              'data': {
                'me': {
                  'profile': {
                    'uri': 'spotify:user:test_user',
                    'username': 'test_user',
                    'name': 'Test User',
                  },
                },
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final sesion = await SpotifyWebAuth().capturarSesion(
        timeout: const Duration(seconds: 5),
        httpClient: httpMock,
        metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        webviewFactory: (_) async => webview,
        rawCookieReader: (_) async {
          llamadasCookie++;
          if (llamadasCookie < 3) return const <Map<String, dynamic>>[];
          return const <Map<String, dynamic>>[
            {
              'name': 'sp_dc',
              'value': 'sp_dc_en_tick_3',
              'domain': '.spotify.com',
              'path': '/',
              'secure': true,
              'httpOnly': true,
              'sessionOnly': false,
            },
          ];
        },
        pollInterval: const Duration(milliseconds: 15),
        activeFetchCooldown: const Duration(seconds: 30),
      );

      expect(sesion.accessToken, 'tok_tardio');
      expect(sesion.spDc, 'sp_dc_en_tick_3');
      expect(webview.cerrada, isTrue);
    },
  );

  test('sp_dc se reconoce con el nulo final que añade WebView2', () {
    expect(
      SpotifyWebAuth.extraerSpDcDeRaw(const [
        {'name': 'sp_t\u0000', 'value': 'x\u0000', 'domain': '.spotify.com\u0000'},
        {
          'name': 'sp_dc\u0000',
          'value': 'cookie\u0000',
          'domain': '.spotify.com\u0000',
        },
      ]),
      'cookie',
    );
  });

  test('recuperarSpDcGuardada no crea nada si no hay perfil y cierra la ventana',
      () async {
    final ventana = _Cookies();
    var creadas = 0;
    Future<Webview> crear(CreateConfiguration c) async {
      creadas++;
      expect(c.openHidden, isTrue);
      return ventana;
    }

    expect(
      await SpotifyWebAuth.recuperarSpDcGuardada(
        webviewFactory: crear,
        perfil: Directory('${tempDir.path}/no_existe'),
      ),
      isNull,
    );
    expect(creadas, 0);
    await SpotifyWebAuth.recuperarSpDcGuardada(webviewFactory: crear, perfil: tempDir);
    expect(creadas, 1);
    expect(ventana.cerrada, isTrue);
  });

  test('una biblioteca guardada sin sp_dc se renueva con la del perfil', () async {
    File('${tempDir.path}/tokens.json').writeAsStringSync(jsonEncode({
      'mode': 'pkce',
      'modo_free': true,
      'refresh_token': 'r',
      'web_access_token': 'caducado',
      'web_expires_at': 1,
      'scope': '',
    }));
    var lecturas = 0;
    final cookies = <String?>[];
    final auth = SpotifyAuth(
      AppConfig(),
      directorio: tempDir,
      cliente: MockClient((req) async {
        cookies.add(req.headers['Cookie']);
        return http.Response(
          jsonEncode({
            'accessToken': 'nuevo',
            'isAnonymous': false,
            'accessTokenExpirationTimestampMs': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
          }),
          200,
        );
      }),
      recuperarSpDc: () async {
        lecturas++;
        return 'guardada';
      },
    );
    await auth.loadStored();
    expect(await auth.webCatalogAccessToken(), 'nuevo');
    expect(await auth.webCatalogAccessToken(), 'nuevo');
    expect(lecturas, 1);
    expect(cookies, contains('sp_dc=guardada'));
    await auth.esperarEscriturasPendientes();
    final guardado = jsonDecode(File('${tempDir.path}/tokens.json').readAsStringSync());
    expect(guardado['sp_dc'], 'guardada');
    expect(guardado['modo_free'], isTrue);
  });
}

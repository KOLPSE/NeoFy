import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/spotify_web_auth.dart';
import 'package:neofy/ui/login_screen.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/traducciones_ui.dart';
import 'package:neofy/ui/fila_biblioteca_spotify.dart';
import 'package:neofy/ui/onda_de_progreso.dart';

import 'soporte/free_web.dart';

class _SinCredenciales extends LibrespotManager {
  _SinCredenciales() : super(AppConfig());

  @override
  bool get hasCredentials => false;
}

class _LoginCancelado extends SpotifyAuth {
  _LoginCancelado() : super(AppConfig());

  int ventanas = 0;
  final cierre = Completer<void>();

  @override
  Future<void> loginWithWeb({
    SpotifyWebAuth? webAuth,
    Future<SpotifyWebSession> Function()? capturarWeb,
  }) async {
    ventanas++;
    await cierre.future;
    throw SpotifyWebAuthException('Ventana cerrada');
  }
}

void main() {
  testWidgets('Free abre una ventana por acción y muestra el cierre sin Client ID', (tester) async {
    final auth = _LoginCancelado();
    addTearDown(auth.close);
    await tester.pumpWidget(MaterialApp(
      home: LoginScreen(
        auth: auth,
        config: auth.config,
        onLoggedIn: () async => fail('No se completó el inicio de sesión'),
      ),
    ));
    expect(auth.ventanas, 0);
    final boton = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Entrar con Spotify Free (sin Client ID)'),
      matching: find.bySubtype<OutlinedButton>(),
    ));
    boton.onPressed!();
    boton.onPressed!();
    await tester.pump();
    expect(auth.ventanas, 1);
    auth.cierre.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ventana cerrada'), findsOneWidget);
  });

  test('el inicio automático sin credenciales no lanza OAuth ni reintenta', () async {
    final motor = _SinCredenciales();
    addTearDown(motor.dispose);
    final estados = <LibrespotStatus>[];
    motor.addListener(() => estados.add(motor.status));
    await motor.start();
    await motor.reiniciar();
    expect(estados, isNot(contains(LibrespotStatus.starting)));
    expect(motor.pid, isNull);
    expect(motor.lastError, contains('Ajustes'));
  });

  group('Biblioteca Free', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('neofy_desktop_'));
    // saveClientToken puede seguir escribiendo cuando acaba la petición.
    // Cerrar el archivo antes de borrar la carpeta temporal en Windows.
    tearDown(() async => tmp.delete(recursive: true));

    test('listas públicas y privadas, con URI en la envoltura o la lista', () async {
      final env = await EntornoFree.crear(tmp, (op, vars) {
        expect(op, 'libraryV3');
        return {
          'data': {
            'me': {
              'libraryV3': {
                'totalCount': 4,
                'items': [
                  {'item': {'data': pfPlaylist('a', 'Pública')}},
                  {'item': {'__typename': 'Folder', 'name': 'Carpeta'}},
                  {
                    'itemV2': {
                      '_uri': 'spotify:playlist:b',
                      'data': {'name': 'Privada', '__typename': 'Playlist'},
                    },
                  },
                ],
              },
            },
          },
        };
      });
      addTearDown(env.auth.esperarEscriturasPendientes);
      final page = await env.api.myPlaylists();
      expect(page.items.map((p) => p.id), ['a', 'b']);
      expect(page.items.last.uri, 'spotify:playlist:b');
      expect(page.rawCount, 3);
      expect(page.hasMore, isTrue);
      expect(env.auth.webCatalogRequired.value, isFalse);
    });

    test('una lectura 503 se recupera y comparte el token con favoritos', () async {
      var tokens = 0;
      var lecturas = 0;
      final env = await EntornoFree.crear(tmp, (op, vars) {
        final page = {
          'totalCount': 3,
          'items': [
            {'item': pfTrack('uno', 'A', 'X')},
            {'itemV2': {'data': null}},
            {'track': {'data': pfTrack('dos', 'B', 'X')}},
          ],
        };
        return {
          'data': op == 'fetchPlaylist'
              ? {'playlistV2': {'content': page}}
              : {'me': {'library': {'tracks': page}}},
        };
      }, extra: (req) {
        if (req.url.host == 'clienttoken.spotify.com') tokens++;
        if (req.url.host == 'api-partner.spotify.com' &&
            jsonDecode(req.body)['operationName'] == 'fetchPlaylist' &&
            ++lecturas == 1) {
          return http.Response('', 503);
        }
        return null;
      });
      addTearDown(env.auth.esperarEscriturasPendientes);
      final pages = await Future.wait([
        env.api.playlistItems('privada'),
        env.api.savedTracks(),
      ]);
      for (final page in pages) {
        expect(page.items.map((t) => t.id), ['uno', 'dos']);
        expect(page.rawCount, 3);
        expect(page.hasMore, isFalse);
      }
      expect(lecturas, 2);
      expect(tokens, 1);
      expect(env.auth.webCatalogRequired.value, isFalse);
    });

    test('una playlist ausente no se presenta como una lista vacía', () async {
      final env = await EntornoFree.crear(tmp, (op, vars) => {
        'data': {'playlistV2': null},
      });
      addTearDown(env.auth.esperarEscriturasPendientes);
      await expectLater(env.api.playlistItems('ausente'), throwsA(isA<ApiException>()));
      expect(env.otras.single, contains('/embed/playlist/ausente'));
      expect(env.auth.webCatalogRequired.value, isFalse);
    });
  });

  test('el instalador conserva todas las claves y los marcadores de cada idioma', () {
    final lines = File('installer/neofy.iss').readAsLinesSync();
    Map<String, String> mensajes(String lang) => {
      for (final line in lines.where((s) => s.startsWith('$lang.')))
        line.split('=').first.substring(3): line.substring(line.indexOf('=') + 1),
    };
    final base = mensajes('es');
    expect(base, hasLength(24));
    final marcas = RegExp(r'\[name(?:/ver)?\]|%1|%n');
    for (final lang in ['en', 'fr', 'de', 'it', 'pt']) {
      expect(lines.any((s) => s.startsWith('Name: "$lang";')), isTrue);
      final textos = mensajes(lang);
      expect(textos.keys, unorderedEquals(base.keys));
      for (final key in base.keys) {
        expect(textos[key], isNotEmpty);
        expect(marcas.allMatches(textos[key]!).map((m) => m[0]),
            marcas.allMatches(base[key]!).map((m) => m[0]), reason: '$lang.$key');
      }
      for (final key in [
        'Tu app de Spotify',
        'Abrir el panel',
        'Guardar y continuar',
        'Olvidar el Client ID guardado',
        'Entrar con Spotify Free (sin Client ID)',
        'Iniciar sesión en Spotify · NeoFy',
      ]) {
        expect(buscarTraduccionUiFijada(lang, key), isNotNull, reason: '$lang $key');
      }
    }
  });

  testWidgets('el cursor cambia sobre biblioteca y progreso y vuelve al salir', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          FilaBibliotecaSpotify(
            portada: (_) => const SizedBox.square(dimension: 48),
            titulo: 'Lista',
            subtitulo: 'Pistas',
            onTap: () {},
          ),
          BarraDeProgreso(
            valor: 10,
            maximo: 60,
            enMarcha: false,
            onCambio: (_) {},
            onFinDelCambio: (_) {},
          ),
        ]),
      ),
    ));
    final mouse = TestPointer(1, PointerDeviceKind.mouse, 42);
    await tester.sendEventToBinding(mouse.addPointer(location: const Offset(50, 450)));
    for (final tipo in [FilaBibliotecaSpotify, BarraDeProgreso]) {
      await tester.sendEventToBinding(mouse.hover(tester.getCenter(find.byType(tipo))));
      await tester.pump();
      expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(42),
          SystemMouseCursors.click, reason: '$tipo');
    }
    await tester.sendEventToBinding(mouse.hover(const Offset(50, 450)));
    await tester.pump();
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(42),
        SystemMouseCursors.basic);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:neofy_android/core/despensa.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy_android/core/inicio_store.dart';
import 'package:neofy_android/core/idioma.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/paginador.dart';
import 'package:neofy_android/core/web_api.dart';

/// Spotify limita la API publica: la app tiene que funcionar igual.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ordenes = <(String, String)>[];
  var conToken = true;

  setUp(() {
    idioma.value = 'es';
    ordenes.clear();
    conToken = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('neofy/engine'),
      (m) async {
        if (m.method == 'comando') ordenes.add((m.arguments['cmd'] as String, m.arguments['arg'] as String));
        return switch (m.method) {
          'token' => 'sesion',
          'tokenCliente' => conToken ? 'cliente' : '',
          'cuenta' => jsonEncode({
            'devices': [
              {'id': 'pc', 'name': 'PC', 'type': 'computer', 'is_active': true},
            ],
            'siguientes': ['spotify:track:t1'],
          }),
          _ => '',
        };
      },
    );
  });

  final pista = {
    '__typename': 'Track',
    'uri': 'spotify:track:t1',
    'name': 'Marea',
    'duration': {'totalMilliseconds': 1000},
    'artists': {
      'items': [
        {'uri': 'spotify:artist:a1', 'profile': {'name': 'Nora'}},
      ],
    },
    'albumOfTrack': {'uri': 'spotify:album:d1', 'name': 'Costa'},
  };

  late Motor motor;
  (WebApi, List<http.Request>) crear({bool conInterna = true, bool conectado = true}) {
    final vistas = <http.Request>[];
    motor = Motor();
    if (conectado) motor.procesar({'t': 'conectado', 'usuario': 'yo', 'dispositivo': 'movil'});
    final api = WebApi(
      motor,
      conInterna: conInterna,
      cliente: MockClient((r) async {
        vistas.add(r);
        if (r.url.host == 'api.spotify.com') return http.Response('', 429, headers: {'retry-after': '3600'});
        if (r.url.host != 'api-partner.spotify.com') return http.Response('', 404);
        final data = switch (jsonDecode(r.body)['operationName']) {
          'home' => {
            'home': {
              'sectionContainer': {
                'sections': {
                  'items': [
                    {
                      'data': {'title': {'transformedLabel': 'Hecho para ti'}},
                      'sectionItems': {
                        'items': [
                          {'content': {'data': pista}},
                        ],
                      },
                    },
                  ],
                },
              },
            },
          },
          'getTrack' => {'trackUnion': pista},
          'libraryV3' => {
            'me': {'libraryV3': {'__typename': 'LibraryPage', 'items': <Object>[], 'totalCount': 0}},
          },
          _ => <String, Object>{},
        };
        return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
      }),
    );
    return (api, vistas);
  }

  test('al abrir, Inicio se llena sin tocar la API limitada', () async {
    final (api, vistas) = crear();
    final inicio = InicioStore(api);
    await inicio.cargar();
    expect(inicio.error, isNull);
    expect(inicio.secciones.single.$1, 'Hecho para ti');
    expect(inicio.secciones.single.$2.single.nombre, 'Marea');
    expect(vistas.where((r) => r.url.host == 'api.spotify.com'), isEmpty);
    final r = vistas.firstWhere((r) => r.url.host == 'api-partner.spotify.com');
    expect(r.headers['Authorization'], 'Bearer sesion');
    expect(r.headers['client-token'], 'cliente');
  });

  test('una caché de Inicio incompatible no impide conectar ni repoblar las secciones', () async {
    final dir = Directory.systemTemp.createTempSync('inicio');
    addTearDown(() => dir.deleteSync(recursive: true));
    final despensa = Despensa(dir);
    await despensa.poner('inicio', {'secciones': [{'t': 7, 'i': 'antigua'}]});
    final (api, _) = crear();
    final inicio = InicioStore(api, despensa: despensa);
    await inicio.verGuardado();
    expect(inicio.vacio, isTrue);
    await inicio.cargar();
    expect(inicio.secciones.single.$1, 'Hecho para ti');
  });

  test('sin red, Inicio avisa del fallo en vez de quedarse cargando', () async {
    final motor = Motor()..procesar({'t': 'conectado', 'usuario': 'yo', 'dispositivo': 'movil'});
    final inicio = InicioStore(
      WebApi(motor, cliente: MockClient((_) async => throw http.ClientException('sin red'))),
    );
    await inicio.cargar();
    expect(inicio.cargando, isFalse);
    expect(inicio.error, contains('sin red'));
  });

  test('limitada una vez, no se insiste hasta que pase el plazo', () async {
    final (api, vistas) = crear(conInterna: false);
    for (var i = 0; i < 4; i++) {
      await expectLater(api.misPlaylists(0), throwsA(isA<ApiException>()));
    }
    expect(vistas.where((r) => r.url.host == 'api.spotify.com').length, 1);
  });

  test('abrir la app antes de que conecte no gasta la API ni deja las listas en error', () async {
    conToken = false; // la sesion guardada aun esta entrando
    final (api, vistas) = crear(conectado: false);
    final listas = Paginador(api.misPlaylists);
    await listas.mas();
    expect('${listas.error}', contains('Sin conexión'));
    expect(vistas, isEmpty);

    conToken = true;
    motor.procesar({'t': 'conectado', 'usuario': 'yo', 'dispositivo': 'movil'});
    await listas.reintentar();
    expect(listas.error, isNull);
    expect(vistas.map((r) => r.url.host).toSet(), {'api-partner.spotify.com'});
  });

  test('conectado pero sin token de cliente, tampoco se va a la API limitada', () async {
    conToken = false;
    final (api, vistas) = crear();
    await api.misPlaylists(0);
    expect(vistas.where((r) => r.url.host == 'api.spotify.com'), isEmpty);
  });

  test('dispositivos, traspaso y cola siguen por Connect', () async {
    final (api, _) = crear();
    final d = (await api.dispositivos()).single;
    expect((d.id, d.nombre, d.activo), ('pc', 'PC', true));
    await api.transferir('pc', sonar: true);
    await api.anadirACola('spotify:track:t1');
    expect(ordenes, [('transferir', 'pc'), ('encolar', 'spotify:track:t1')]);
    final cola = await api.cola();
    expect(cola.single.nombre, 'Marea');
    expect(cola.single.albumId, 'd1');
  });
}

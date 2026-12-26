import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy_android/core/auth.dart';
import 'package:neofy_android/core/clave.dart';
import 'package:neofy_android/core/despensa.dart';
import 'package:neofy_android/core/idioma.dart';
import 'package:neofy_android/core/inicio_store.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/paginador.dart';
import 'package:neofy_android/core/web_api.dart';

const _id = '0123456789abcdef0123456789abcdef';
const _permiso = {'access_token': 'mio', 'refresh_token': 'r1', 'expires_in': 3600};

http.Response _json(Object o, [int codigo = 200]) =>
    http.Response(jsonEncode(o), codigo, headers: {'content-type': 'application/json'});

Map<String, Object?> _lista(String id) => {
  'uri': 'spotify:playlist:$id', 'id': id, 'type': 'playlist', 'name': id, 'owner': {'id': 'yo', 'display_name': 'Yo'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final abiertas = <Uri>[];

  setUp(() {
    HttpOverrides.global = null;
    idioma.value = 'es';
    abiertas.clear();
    dir = Directory.systemTemp.createTempSync('clave');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('neofy/engine'),
      (m) async {
        if (m.method == 'abrirUrl') abiertas.add(Uri.parse(m.arguments['url'] as String));
        return switch (m.method) {
          'token' => 'sesion',
          'tokenCliente' => 'cliente',
          _ => '',
        };
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Motor conectado() => Motor()..procesar({'t': 'conectado', 'usuario': 'yo', 'dispositivo': 'movil'});

  Future<ClaveSpotify> conPermiso([http.Client? c]) async {
    final k = await ClaveSpotify.abrir(dir.path, cliente: c);
    await k.guardar(_id, _permiso);
    return k;
  }

  test('con API key las listas salen de la API oficial sin esperar a la musica', () async {
    final vistas = <http.Request>[];
    final c = MockClient((r) async {
      vistas.add(r);
      return _json({'items': [_lista('a')], 'total': 1, 'next': null});
    });
    final api = WebApi(Motor(), cliente: c, clave: await conPermiso());
    expect((await api.misPlaylists(0)).items.single.nombre, 'a');
    expect(vistas.single.url.host, 'api.spotify.com');
    expect(vistas.single.headers['Authorization'], 'Bearer mio');
  });

  test('lo que la API oficial no da a esa app sale por la via interna, y se recuerda', () async {
    final sitios = <String>[];
    final c = MockClient((r) async {
      sitios.add(r.url.host);
      if (r.url.host == 'api.spotify.com') return _json({}, 403);
      return _json({
        'data': {
          'playlistV2': {
            '__typename': 'Playlist', 'uri': 'spotify:playlist:p', 'name': 'p',
            'content': {'items': <Object>[], 'totalCount': 0},
          },
        },
      });
    });
    final api = WebApi(conectado(), cliente: c, clave: await conPermiso());
    await api.pistasDePlaylist('p', 0);
    await api.pistasDePlaylist('p', 0);
    expect(sitios, ['api.spotify.com', 'api-partner.spotify.com', 'api-partner.spotify.com']);
  });

  test('un cambio que pudo aplicarse no se repite por otra via', () async {
    var veces = 0;
    final c = MockClient((r) async {
      veces++;
      return _json({}, 502);
    });
    final api = WebApi(conectado(), cliente: c, clave: await conPermiso());
    await expectLater(api.anadirAPlaylist('p', ['spotify:track:t']), throwsA(isA<ApiException>()));
    expect(veces, 1);
  });

  test('renueva una sola vez y guarda el permiso nuevo', () async {
    var veces = 0;
    final c = MockClient((r) async {
      veces++;
      expect(r.bodyFields, {'grant_type': 'refresh_token', 'refresh_token': 'r1', 'client_id': _id});
      return _json({'access_token': 'nuevo', 'refresh_token': 'r2', 'expires_in': 3600});
    });
    final k = await conPermiso(c);
    expect(await Future.wait([k.token(forzar: true), k.token(forzar: true)]), ['nuevo', 'nuevo']);
    expect(veces, 1);
    expect(File('${dir.path}/clave.json').readAsStringSync(), contains('r2'));
  });

  test('si Spotify retira el permiso se sigue sin la clave, y conserva el Client ID', () async {
    final k = await conPermiso(MockClient((_) async => _json({'error': 'invalid_grant'}, 400)));
    await expectLater(k.token(forzar: true), throwsA(isA<ClaveRechazada>()));
    final otra = await ClaveSpotify.abrir(dir.path);
    expect((otra.activa, otra.rechazada, otra.clientId), (false, true, _id));
  });

  test('un solo paseo por el navegador autoriza la clave y la musica', () async {
    final canjes = <Map<String, String>>[];
    final c = MockClient((r) async {
      canjes.add(r.bodyFields);
      return _json(r.bodyFields['client_id'] == _id ? _permiso : {'access_token': 'musica'});
    });
    final k = await ClaveSpotify.abrir(dir.path);
    final auth = SpotifyAuth(Motor(), clave: k, cliente: c);
    final fin = auth.iniciarSesion(clientId: _id);
    while (abiertas.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final primera = abiertas.single.queryParameters;
    expect((primera['client_id'], primera['redirect_uri']), (_id, 'http://127.0.0.1:8898/callback'));

    final web = HttpClient();
    Future<HttpClientResponse> ir(String url) async =>
        ((await web.getUrl(Uri.parse(url)))..followRedirects = false).close();
    final r = await ir('http://127.0.0.1:8898/callback?code=uno&state=${Uri.encodeQueryComponent(primera['state']!)}');
    final segunda = Uri.parse(r.headers.value('location')!).queryParameters;
    expect((segunda['client_id'], segunda['redirect_uri']), (SpotifyAuth.clientId, SpotifyAuth.redirect));
    await ir('http://127.0.0.1:8898/login?code=dos&state=${Uri.encodeQueryComponent(segunda['state']!)}');
    web.close(force: true);

    expect(await fin, 'musica');
    expect(k.activa, isTrue);
    expect(canjes.map((c) => c['code']), ['uno', 'dos']);
    expect(canjes.first['code_verifier'], isNot(canjes.last['code_verifier']));
  });

  test('se puede cancelar sin esperar a que caduque', () async {
    final auth = SpotifyAuth(Motor(), clave: await ClaveSpotify.abrir(dir.path));
    final fin = expectLater(auth.iniciarSesion(clientId: _id, musica: false), throwsA(isA<AuthException>()));
    while (abiertas.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    auth.cancelar();
    await fin;
  });

  group('al volver a abrir', () {
    Pagina pagina(String n) =>
        Pagina([Item(uri: 'spotify:track:$n', id: n, tipo: 'track', nombre: n, duracionMs: 5)], 1, false, crudos: 1);

    test('la lista se ve con lo ultimo guardado y luego se pone al dia', () async {
      final d = Despensa(Directory('${dir.path}/listas'));
      await Paginador((_) async => pagina('vieja'), despensa: d, clave: 'x').mas();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final vistos = <String>[];
      final p = Paginador((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return pagina('nueva');
      }, despensa: d, clave: 'x');
      p.addListener(() => vistos.addAll(p.items.map((i) => '${i.nombre} ${i.duracionMs}')));
      await p.mas();
      expect(vistos.toSet().toList(), ['vieja 5', 'nueva 5']);
      expect(p.items.length, 1);
    });

    test('sin red se queda lo guardado, y al reintentar no se duplica', () async {
      final d = Despensa(Directory('${dir.path}/listas'));
      await Paginador((_) async => pagina('vieja'), despensa: d, clave: 'x').mas();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      var hayRed = false;
      final p = Paginador(
        (_) async => hayRed ? pagina('nueva') : throw const SocketException('sin red'),
        despensa: d,
        clave: 'x',
      );
      await p.mas();
      expect(p.items.single.nombre, 'vieja');
      expect(p.error, isNotNull);
      hayRed = true;
      await p.reintentar();
      expect((p.items.single.nombre, p.error), ('nueva', null));
    });

    test('Inicio abre con lo de la ultima vez y nada queda al cerrar la sesion', () async {
      final d = Despensa(Directory('${dir.path}/listas'));
      final c = MockClient((r) async => _json({'items': [_lista('a')], 'total': 1, 'next': null}));
      final api = WebApi(Motor(), cliente: c, clave: await conPermiso(), conInterna: false);
      await InicioStore(api, despensa: d).cargar();

      final otro = InicioStore(api, despensa: d);
      await otro.verGuardado();
      expect(otro.playlists.single.nombre, 'a');

      await d.vaciar();
      final vacio = InicioStore(api, despensa: d);
      await vacio.verGuardado();
      expect(vacio.vacio, isTrue);
    });
  });

  test('la cancion tocada se ve al momento y, si no se puede, vuelve la de antes', () async {
    final m = conectado()
      ..procesar({'t': 'pista', 'uri': 'spotify:track:a', 'nombre': 'A', 'dur': 1000})
      ..procesar({'t': 'estado', 's': 'playing', 'pos': 10});
    var fallo = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('neofy/engine'), (_) async => fallo);
    const b = Item(uri: 'spotify:track:b', id: 'b', tipo: 'track', nombre: 'B');
    final orden = m.reproducirPistas([b.uri], primera: b.comoPista);
    expect((m.pista?.nombre, m.estado), ('B', EstadoReproduccion.cargando));
    await orden;
    m.procesar({'t': 'estado', 's': 'playing', 'pos': 0});
    expect(m.registro.last, contains('suena a los'));

    fallo = 'no se pudo';
    const c = Item(uri: 'spotify:track:c', id: 'c', tipo: 'track', nombre: 'C');
    await m.reproducirPistas([c.uri], primera: c.comoPista);
    expect((m.pista?.nombre, m.estado), ('B', EstadoReproduccion.sonando));
  });
}

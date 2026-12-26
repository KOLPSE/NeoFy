import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neofy_android/core/almacen.dart';
import 'package:neofy_android/core/auth.dart';
import 'package:neofy_android/core/canal.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/updater.dart';
import 'package:neofy_android/core/web_api.dart';
import 'package:neofy_core/novedades.dart';

Map<String, dynamic> release(String tag, {List<String> enlaces = const []}) => {
  'tag_name': tag,
  'description': 'notas $tag',
  'assets': {
    'links': [
      for (final u in enlaces) {'url': u},
    ],
  },
};

void main() {
  test('al actualizar sin cuenta ni ajustes se ven las novedades una sola vez', () async {
    final dir = Directory.systemTemp.createTempSync('neofy-anterior');
    addTearDown(() => dir.deleteSync(recursive: true));
    Future<Novedades?> leer() => Novedades.pendientes(
      directorio: dir,
      version: '1.7.3.136',
      compilacion: 'prueba',
      archivosPrevios: const ['ajustes.json'],
      instalacionActualizada: true,
      leerNotas: () async => '## Fixes\n- Inicio',
    );
    final aviso = (await leer())!;
    expect(aviso.correcciones, ['Inicio']);
    await aviso.marcarVistas();
    expect(await leer(), isNull);
  });
  test('migra AutoMix de una actualización conservando segundos, idioma y favoritos', () async {
    final dir = Directory.systemTemp.createTempSync('neofy-transiciones');
    addTearDown(() => dir.deleteSync(recursive: true));
    final anterior = File('${dir.path}/ajustes.json');
    final motor = File('${dir.path}/transiciones');
    await anterior.writeAsString(jsonEncode({
      'transicion': 'automix', 'segundos': 9, 'idioma': 'es',
      'fijados': ['spotify:playlist:1'], 'canal': 'preview',
    }));
    await motor.writeAsString('automix 9\n');
    final a = await Ajustes.abrir(dir.path, CanalActualizacion.preview);
    expect(a.transicion, 'crossfade');
    expect(a.segundosTransicion, 9);
    expect(await motor.readAsString(), 'crossfade 9\n');
    final guardado = jsonDecode(await anterior.readAsString()) as Map;
    expect(guardado['transicion'], 'crossfade');
    expect(guardado['idioma'], 'es');
    expect(guardado['fijados'], ['spotify:playlist:1']);
    await a.fijarTransicion('automix', 30);
    expect(await motor.readAsString(), 'crossfade 12\n');
    await a.fijarTransicion('desactivado', 9);
    final b = await Ajustes.abrir(dir.path, CanalActualizacion.preview);
    expect(b.transicion, 'desactivado');
    expect(await motor.readAsString(), 'desactivado 9\n');
  });
  mainReintentos();
  group('versiones (mismas reglas que Desktop)', () {
    test('esMasNueva compara tramo a tramo', () {
      expect(esMasNueva('1.7.3.120', '1.7.3.119'), isTrue);
      expect(esMasNueva('1.7.4', '1.7.3.119'), isTrue);
      expect(esMasNueva('1.7.3', '1.7.3.119'), isFalse);
      expect(esMasNueva('1.7.3.119', '1.7.3.119'), isFalse);
    });

    test('el canal sale de la forma de la version', () {
      expect(canalDeVersion('1.7.3.119'), CanalActualizacion.preview);
      expect(canalDeVersion('1.7.3'), CanalActualizacion.estable);
    });
  });

  group('actualizador', () {
    final lista = [
      release('v1.7.2'),
      release('v1.7.3.118'),
      release(
        'v1.7.3.120',
        enlaces: [
          'https://git.neogex.xyz/apps/neofy/-/packages/x/NeoFy-1.7.3.120-setup.exe',
          'https://git.neogex.xyz/apps/neofy/-/packages/x/NeoFy-1.7.3.120-android-arm64.apk',
        ],
      ),
    ];

    test('elige la release mas nueva del canal', () {
      expect(
        Updater.seleccionarRelease(lista, CanalActualizacion.preview)!['tag_name'],
        'v1.7.3.120',
      );
      expect(
        Updater.seleccionarRelease(lista, CanalActualizacion.estable)!['tag_name'],
        'v1.7.2',
      );
    });

    test('solo acepta el APK de https del host de confianza', () {
      expect(Updater.urlApk(lista[2]), endsWith('-android-arm64.apk'));
      expect(Updater.urlApk(release('v1', enlaces: ['http://git.neogex.xyz/a.apk'])), isNull);
      expect(Updater.urlApk(release('v1', enlaces: ['https://otro.example/a.apk'])), isNull);
      expect(Updater.urlApk(release('v1', enlaces: ['https://git.neogex.xyz/a.exe'])), isNull);
    });

    test('omite las releases de escritorio y elige el último APK del canal', () async {
      final u = Updater(
        motor: Motor(),
        cliente: _ClienteFalso([
          jsonEncode([for (var i = 0; i < 20; i++) release('v1.7.3.${150-i}')]),
          jsonEncode([
            release('v1.7.3.130'),
            release('v1.7.3.126', enlaces: ['https://git.neogex.xyz/x/NeoFy-126.apk']),
          ]),
        ]),
        versionActual: '1.7.3.120',
      );
      addTearDown(u.dispose);
      await u.buscar();
      expect(u.estado, EstadoActualizacion.disponible);
      expect(u.versionDisponible, '1.7.3.126');
    });

    test('la consulta usa %2F sin volver a escapar', () {
      expect(Updater.uriReleases().toString(), contains('apps%2Fneofy/releases'));
    });
  });

  group('misma version, otra compilacion', () {
    Future<Updater> buscar(String url, String instalada) async {
      final u = Updater(
        motor: Motor(),
        cliente: _ClienteFalso([
          jsonEncode([release('v1.7.3.119', enlaces: [url])]),
        ]),
        versionActual: '1.7.3.119',
        compilacionActual: instalada,
      );
      await u.buscar();
      return u;
    }

    const base = 'https://git.neogex.xyz/x/NeoFy-1.7.3.119-android-arm64';
    test('avisa solo si la publicada es posterior', () async {
      final nueva = await buscar('$base-20261222-0900.apk', '20261221-2210');
      expect(nueva.estado, EstadoActualizacion.disponible);
      expect(nueva.versionDisponible, '1.7.3.119 · 20261222-0900');
      for (final instalada in ['20261222-0900', '20261223-0000', 'local']) {
        final u = await buscar('$base-20261222-0900.apk', instalada);
        expect(u.estado, EstadoActualizacion.alDia, reason: instalada);
      }
      expect((await buscar('$base.apk', '20261221-2210')).estado, EstadoActualizacion.alDia);
    });
  });

  group('autorizacion', () {
    test('PKCE S256 con el vector del RFC 7636', () {
      expect(
        SpotifyAuth.desafio('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('la URL lleva cliente, retorno 127.0.0.1 y desafio', () {
      final u = SpotifyAuth.urlAutorizacion('abc', 'est');
      expect(u.host, 'accounts.spotify.com');
      expect(u.queryParameters['redirect_uri'], 'http://127.0.0.1:8898/login');
      expect(u.queryParameters['code_challenge_method'], 'S256');
      expect(u.queryParameters['scope'], contains('streaming'));
    });
  });

  group('motor', () {
    test('los eventos actualizan el estado', () {
      final m = Motor();
      m.procesar({'t': 'conectado', 'usuario': 'u', 'dispositivo': 'd'});
      m.procesar({
        't': 'pista',
        'uri': 'spotify:track:1',
        'nombre': 'N',
        'artistas': 'A',
        'album': 'B',
        'dur': 1000,
      });
      m.procesar({'t': 'estado', 's': 'playing', 'pos': 400});
      expect(m.conectado, isTrue);
      expect(m.pista!.nombre, 'N');
      expect(m.estado, EstadoReproduccion.sonando);
      expect(m.posicionMs, inInclusiveRange(400, 1000));
      m.procesar({'t': 'estado', 's': 'paused', 'pos': 500});
      expect(m.posicionMs, 500);
      m.sesionCerrada();
      expect(m.conectado, isFalse);
      expect(m.estado, EstadoReproduccion.parado);
    });

    test('un corte conserva pista y posicion; cerrar sesion no', () {
      final m = Motor();
      m.procesar({'t': 'conectado', 'usuario': 'u'});
      m.procesar({'t': 'contexto', 'uri': 'spotify:album:1', 'nombre': 'Disco'});
      m.procesar({'t': 'pista', 'uri': 'spotify:track:1', 'dur': 100000});
      m.procesar({'t': 'estado', 's': 'playing', 'pos': 5000});
      m.procesar({'t': 'reconectando'});
      expect(m.conCuenta, isTrue);
      expect(m.conectado, isFalse);
      expect(m.pista!.uri, 'spotify:track:1');
      expect(m.contextoNombre, 'Disco');
      expect(m.posicionMs, inInclusiveRange(5000, 6000));
      m.sesionCerrada();
      expect(m.conCuenta, isFalse);
      expect(m.pista, isNull);
    });
  });

  group('catalogo y carpetas', () {
    test('Item.desdeApi elige una miniatura suficiente', () {
      final it = Item.desdeApi({
        'uri': 'spotify:playlist:1',
        'id': '1',
        'type': 'playlist',
        'name': 'Lista',
        'owner': {'display_name': 'yo'},
        'images': [
          {'url': 'grande', 'width': 640},
          {'url': 'media', 'width': 300},
          {'url': 'pequena', 'width': 64},
        ],
      })!;
      expect(it.imagen, 'media');
      expect(it.subtitulo, 'yo');
    });

    test('carpetas: sin duplicados y persistencia', () async {
      final dir = await Directory.systemTemp.createTemp('neofy_test');
      addTearDown(() => dir.delete(recursive: true));
      final s = await CarpetasStore.abrir(dir.path);
      final c = await s.crear('Mis listas');
      const item = Item(uri: 'spotify:playlist:1', id: '1', tipo: 'playlist', nombre: 'L');
      expect(await s.agregar(c, item), isTrue);
      expect(await s.agregar(c, item), isFalse);
      final otra = await CarpetasStore.abrir(dir.path);
      expect(otra.carpetas.single.items.single.uri, item.uri);
      expect(
        jsonDecode(await File('${dir.path}/carpetas.json').readAsString()),
        isA<List<dynamic>>(),
      );
    });

    test('un carpetas.json danado no impide arrancar', () async {
      final dir = await Directory.systemTemp.createTemp('neofy_test');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/carpetas.json').writeAsString('{no es json');
      final s = await CarpetasStore.abrir(dir.path);
      expect(s.carpetas, isEmpty);
    });
  });
}

class _ClienteFalso extends http.BaseClient {
  _ClienteFalso(this.respuestas);
  final List<Object> respuestas; // excepcion o cuerpo
  int llamadas = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = respuestas[llamadas++];
    if (r is Exception) throw r;
    return http.StreamedResponse(Stream.value(utf8.encode(r as String)), 200);
  }
}

void mainReintentos() {
  group('canje del codigo', () {
    test('reintenta cuando falla la red y acaba obteniendo el token', () async {
      final c = _ClienteFalso([
        const SocketException('Failed host lookup: accounts.spotify.com'),
        const SocketException('Failed host lookup: accounts.spotify.com'),
        '{"access_token":"tok"}',
      ]);
      final auth = SpotifyAuth(Motor(), cliente: c);
      final t = await auth.canjear('c', 'v', esperas: const [Duration.zero, Duration.zero, Duration.zero]);
      expect(t, 'tok');
      expect(c.llamadas, 3);
    });

    test('si la red no vuelve, explica el motivo', () async {
      final c = _ClienteFalso([
        for (var i = 0; i < 3; i++) const SocketException('sin dns'),
      ]);
      final auth = SpotifyAuth(Motor(), cliente: c);
      expect(
        auth.canjear('c', 'v', esperas: const [Duration.zero, Duration.zero]),
        throwsA(isA<AuthException>().having((e) => e.mensaje, 'mensaje', contains('accounts.spotify.com'))),
      );
    });
  });
}

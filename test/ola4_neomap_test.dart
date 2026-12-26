import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/diagnostico_audio.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/paneles_neofy.dart';
import 'package:neofy/ui/track_tile.dart';

Track _pista(int n, {DateTime? addedAt}) => Track(
  id: 'id$n',
  uri: 'spotify:track:id$n',
  name: 'Canción $n',
  artists: 'Artista',
  album: 'Álbum',
  artSmall: null,
  artMedium: null,
  durationMs: 180000,
  isLocal: false,
  addedAt: addedAt,
);

Widget _experimental(Widget child, {double ancho = 1100}) => MaterialApp(
  theme: construirThemeData(temaNeoFyExperimental),
  home: Scaffold(
    body: Center(child: SizedBox(width: ancho, child: child)),
  ),
);

class _AuthFalsa extends SpotifyAuth {
  _AuthFalsa() : super(AppConfig());

  @override
  bool hasScope(String scope) => true;
}

class _ConfigMemoria extends AppConfig {
  _ConfigMemoria() : super(initialVolume: 60);

  @override
  Future<void> save() async {}
}

class _AuthConToken extends SpotifyAuth {
  _AuthConToken(super.config);

  @override
  Future<String> accessToken() async => 'token-de-prueba';
}

const _restriccion =
    '{"error":{"message":"Player command failed: Restriction violated"}}';

const _episodio = Track(
  id: 'ep1',
  uri: 'spotify:episode:ep1',
  name: 'Episodio',
  artists: 'Programa',
  album: 'Programa',
  artSmall: null,
  artMedium: null,
  durationMs: 3600000,
  isLocal: false,
);

class _ApiFechas extends SpotifyApi {
  _ApiFechas(super.auth);

  int cargas = 0;

  @override
  Future<ApiPage<Track>> savedTracks({int limit = 50, int offset = 0}) async {
    cargas++;
    final pistas = [
      _pista(1, addedAt: DateTime.utc(2024, 3, 9)),
      _pista(2, addedAt: DateTime.utc(2023, 1, 2)),
    ];
    return ApiPage(
      items: pistas,
      hasMore: false,
      rawCount: pistas.length,
      total: pistas.length,
    );
  }
}

void main() {
  group('Columna «#» con listas largas', () {
    test('dos cifras conservan el ancho de Spotify', () {
      expect(MedidasTablaPistas.anchoNumeroPara(null), 24);
      expect(MedidasTablaPistas.anchoNumeroPara(99), 24);
      expect(MedidasTablaPistas.anchoNumeroPara(99, compacto: true), 20);
      expect(MedidasTablaPistas.anchoNumeroClasicoPara(42), 28);
    });

    test('tres y cuatro cifras ensanchan la columna', () {
      final tres = MedidasTablaPistas.anchoNumeroPara(150);
      final cuatro = MedidasTablaPistas.anchoNumeroPara(2299);
      expect(tres, greaterThan(24));
      expect(cuatro, greaterThan(tres));
      expect(
        MedidasTablaPistas.anchoNumeroPara(2299, compacto: true),
        greaterThan(20),
      );
      expect(
        MedidasTablaPistas.anchoNumeroClasicoPara(2299),
        greaterThan(28),
      );
    });

    testWidgets('la fila 2150 muestra las cuatro cifras sin recortarse', (
      tester,
    ) async {
      await tester.pumpWidget(
        _experimental(
          TrackTile(
            track: _pista(2150),
            actions: const TrackActions(),
            leadingNumber: 2150,
            totalFilas: 2299,
          ),
        ),
      );
      final numero = find.text('2150');
      expect(numero, findsOneWidget);
      final caja = tester.getSize(
        find.ancestor(of: numero, matching: find.byType(SizedBox)).first,
      );
      expect(caja.width, MedidasTablaPistas.anchoNumeroPara(2299));
      final texto = tester.renderObject<RenderParagraph>(numero);
      expect(texto.didExceedMaxLines, isFalse);
    });
  });

  group('Barra «Buscar en esta lista» en Experimental', () {
    testWidgets('pinta el mismo negro que la cabecera de columnas', (
      tester,
    ) async {
      final controlador = TextEditingController();
      addTearDown(controlador.dispose);
      await tester.pumpWidget(
        _experimental(
          BarraFiltroYOrdenPistas(
            controlador: controlador,
            total: 10,
            visibles: 10,
            orden: OrdenPistas.defecto,
            onCambiarConsulta: (_) {},
            onRestablecerOrden: () {},
          ),
        ),
      );
      final fondo = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('fondo-barra-filtro-pistas')),
      );
      final contexto = tester.element(find.byType(BarraFiltroYOrdenPistas));
      expect(fondo.color, Theme.of(contexto).colorScheme.surface);
    });
  });

  group('Fecha de adición', () {
    test('descarta la fecha vacía de Spotify y acepta milisegundos', () {
      expect(parsearFechaIso('1970-01-01T00:00:00Z'), isNull);
      expect(parsearFechaIso(0), isNull);
      expect(parsearFechaIso(''), isNull);
      expect(
        parsearFechaIso(1700000000000),
        DateTime.utc(2023, 11, 14, 22, 13, 20),
      );
      expect(
        parsearFechaIso({'isoString': '2024-05-01T10:00:00Z'}),
        DateTime.utc(2024, 5, 1, 10),
      );
      expect(
        parsearFechaIso({'timestamp': '1700000000000'}),
        DateTime.utc(2023, 11, 14, 22, 13, 20),
      );
      final pista = Track.fromJson({
        'id': 'x',
        'uri': 'spotify:track:x',
        'name': 'X',
        'duration_ms': 1000,
        'artists': const [],
        'album': const {'name': 'A', 'images': []},
        'added_at': '2022-02-02T00:00:00Z',
      });
      expect(pista?.addedAt, DateTime.utc(2022, 2, 2));
    });

    testWidgets('una pista sin fecha muestra un guion en la columna', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _experimental(
          TrackTile(
            track: _pista(1),
            actions: const TrackActions(),
            leadingNumber: 1,
            mostrarFecha: true,
          ),
        ),
      );
      expect(find.byKey(const ValueKey('fecha-desconocida')), findsOneWidget);
    });

    test('una caché antigua sin fechas se completa una vez sin vaciarse', () async {
      final dir = Directory(
        '${Directory.systemTemp.path}/neofy_ola4_${DateTime.now().microsecondsSinceEpoch}',
      )..createSync(recursive: true);
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/biblioteca.json').writeAsStringSync(
        jsonEncode({
          'total': 2,
          'pistas': [_pista(1).aLocal(), _pista(2).aLocal()],
        }),
      );
      final api = _ApiFechas(_AuthFalsa());
      final likes = LikedStore(api: api, auth: _AuthFalsa(), directorio: dir);
      addTearDown(likes.dispose);

      await likes.cargarBiblioteca();
      expect(likes.biblioteca, hasLength(2));
      await likes.completarFechasDeCache();
      expect(likes.biblioteca.first.addedAt, DateTime.utc(2024, 3, 9));
      expect(api.cargas, 1);

      // La caché reescrita ya es versión 2: no se vuelve a pedir.
      final guardada = jsonDecode(
        File('${dir.path}/biblioteca.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(guardada['version'], LikedStore.versionCache);
      final otra = LikedStore(api: api, auth: _AuthFalsa(), directorio: dir);
      addTearDown(otra.dispose);
      await otra.cargarBiblioteca();
      expect(api.cargas, 1);
      expect(otra.biblioteca.first.addedAt, isNotNull);
    });
  });

  group('Episodios de pódcast con «Restriction violated»', () {
    test('desde la ficha del pódcast se envía el programa como contexto', () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final config = _ConfigMemoria();
      final reproductor = PlayerController(
        SpotifyApi(_AuthConToken(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playEpisodio(
        _episodio,
        programaUri: 'spotify:show:prog',
      );

      expect(peticiones.map((p) => p.url.path), ['/v1/me/player/play']);
      expect(jsonDecode(peticiones.single.body), {
        'context_uri': 'spotify:show:prog',
        'offset': {'uri': 'spotify:episode:ep1'},
      });
      expect(reproductor.lastError, isNull);
    });

    test('desde Inicio se busca el programa y se reintenta con él', () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        if (peticion.method == 'GET') {
          return http.Response(
            '{"uri":"spotify:episode:ep1","show":{"uri":"spotify:show:prog"}}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        if (peticiones.length == 1) return http.Response(_restriccion, 403);
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final config = _ConfigMemoria();
      final reproductor = PlayerController(
        SpotifyApi(_AuthConToken(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playLista(const ['spotify:episode:ep1']);

      expect(peticiones.map((p) => p.url.path), [
        '/v1/me/player/play',
        '/v1/episodes/ep1',
        '/v1/me/player/play',
      ]);
      expect(jsonDecode(peticiones.last.body), {
        'context_uri': 'spotify:show:prog',
        'offset': {'uri': 'spotify:episode:ep1'},
      });
      expect(reproductor.lastError, isNull);
      expect(reproductor.episodioRestringido.value, isNull);
    });

    test('si Spotify lo sigue bloqueando avisa y ofrece abrirlo fuera', () async {
      final cliente = MockClient((peticion) async {
        if (peticion.method == 'GET') {
          return http.Response(
            '{"show":{"uri":"spotify:show:prog"}}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response(_restriccion, 403);
      });
      addTearDown(cliente.close);
      final config = _ConfigMemoria();
      final reproductor = PlayerController(
        SpotifyApi(_AuthConToken(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playEpisodio(
        _episodio,
        programaUri: 'spotify:show:prog',
      );

      expect(reproductor.episodioRestringido.value, 'spotify:episode:ep1');
      expect(reproductor.lastError, PlayerController.avisoEpisodioRestringido);
    });
  });

  group('Cambios rápidos de canción', () {
    test('varios clics seguidos: solo el primero y el último llegan a Spotify', () async {
      final cuerpos = <Object?>[];
      final primera = Completer<void>();
      var llamadas = 0;
      final cliente = MockClient((peticion) async {
        if (peticion.url.path != '/v1/me/player/play') {
          return http.Response('', 204);
        }
        llamadas++;
        cuerpos.add(jsonDecode(peticion.body));
        if (llamadas == 1) await primera.future;
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final config = _ConfigMemoria();
      final reproductor = PlayerController(
        SpotifyApi(_AuthConToken(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      final a = reproductor.playLista(const ['spotify:track:a']);
      await Future<void>.delayed(Duration.zero);
      final b = reproductor.playLista(const ['spotify:track:b']);
      final c = reproductor.playLista(const ['spotify:track:c']);
      final d = reproductor.playLista(const ['spotify:track:d']);
      primera.complete();
      await Future.wait([a, b, c, d]);

      expect(cuerpos, [
        {'uris': ['spotify:track:a']},
        {'uris': ['spotify:track:d']},
      ]);
      expect(reproductor.hayOrdenesEnCurso, isFalse);
    });

    test('siguiente pulsado en ráfaga se envía en serie y con tope', () async {
      final orden = <String>[];
      var enVuelo = 0;
      var maxEnVuelo = 0;
      final cliente = MockClient((peticion) async {
        if (peticion.method == 'POST' &&
            peticion.url.path == '/v1/me/player/next') {
          enVuelo++;
          maxEnVuelo = enVuelo > maxEnVuelo ? enVuelo : maxEnVuelo;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          orden.add('next');
          enVuelo--;
        }
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final config = _ConfigMemoria();
      final reproductor = PlayerController(
        SpotifyApi(_AuthConToken(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);
      reproductor.state = Playback.empty.copyWith(
        track: _pista(1),
        isPlaying: true,
        canSkipNext: true,
      );

      await Future.wait([
        for (var i = 0; i < 9; i++) reproductor.next(),
      ]);

      expect(maxEnVuelo, 1);
      expect(orden.length, 1 + PlayerController.maxSaltosEncadenados);
    });

    test('un 429 en /me/player no se reintenta más tarde', () async {
      var peticiones = 0;
      final cliente = MockClient((peticion) async {
        peticiones++;
        return http.Response(
          '',
          429,
          headers: const {'retry-after': '3'},
        );
      });
      addTearDown(cliente.close);
      final api = SpotifyApi(_AuthConToken(_ConfigMemoria()), cliente: cliente);

      await expectLater(
        api.next(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'mensaje',
            SpotifyApi.avisoFrenoReproduccion,
          ),
        ),
      );
      expect(peticiones, 1);
      expect(api.frenoCortoDe('/me/player'), isNotNull);
      // Mientras dura el freno no se manda nada más ni se anuncia la cuota.
      await expectLater(api.next(), throwsA(isA<ApiException>()));
      expect(peticiones, 1);
      expect(api.avisoDeCuota, isNull);
    });
  });

  group('Premium lento o sin sonido en equipos modestos', () {
    test('detecta el dispositivo invalidado aunque no diga ERROR', () {
      expect(
        esFalloDeAudio(
          '[WARN librespot_playback::audio_backend::rodio] '
          'AUDCLNT_E_DEVICE_INVALIDATED',
        ),
        isTrue,
      );
      expect(
        esFalloDeAudio('[WARN rodio] stream error: device lost'),
        isTrue,
      );
      expect(esFalloDeAudio('[WARN rodio] volume clamped'), isFalse);
      expect(esFalloDeAudio('[INFO librespot] Loading <Canción>'), isFalse);
    });

    test('el diagnóstico recomienda bajar calidad y revisar MMCSS', () {
      const datos = DatosDiagnosticoAudio(
        sistema: 'windows 10.0.17763',
        nucleos: 4,
        bitrate: 320,
        modoRendimiento: true,
        estadoLibrespot: LibrespotStatus.running,
        mmcss: 'STOPPED',
        errorReproductor: 'Authorization: Bearer secreto',
        log: [
          '{"refresh_token": "secreto"}',
          'Cookie: sp_dc=secreto; sp_key=secreto',
          'GET https://x?access_token=secreto&otra=1',
          '[ERROR rodio] underrun',
        ],
      );
      final consejos = recomendacionesAudio(datos);
      expect(consejos.any((c) => c.contains('MMCSS')), isTrue);
      expect(consejos.any((c) => c.contains('160 kbit/s')), isTrue);
      expect(consejos.any((c) => c.contains('driver')), isTrue);
      final texto = textoDiagnosticoAudio(datos);
      expect(texto, contains('Modo rendimiento: sí'));
      expect(texto, isNot(contains('secreto')));
    });
  });

  group('Menús y diálogos propios de NeoFy', () {
    const listas = [
      Playlist(id: '1', uri: 'spotify:playlist:1', name: 'Rock Clásico', art: null, owner: 'yo', ownerId: 'u1', trackCount: 10),
      Playlist(id: '2', uri: 'spotify:playlist:2', name: 'Jazz Nocturno', art: null, owner: 'yo', ownerId: 'u1', trackCount: 8),
      Playlist(id: '3', uri: 'spotify:playlist:3', name: 'Jazz de Mañana', art: null, owner: 'yo', ownerId: 'u1', trackCount: 3),
    ];

    Future<BuildContext> montar(WidgetTester t) async {
      late BuildContext ctx;
      await t.pumpWidget(
        _experimental(
          Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox(width: 40, height: 40);
            },
          ),
        ),
      );
      return ctx;
    }

    testWidgets('el selector de playlist se maneja con filtro, flechas e Intro', (
      t,
    ) async {
      final ctx = await montar(t);
      final futuro = pickPlaylist(ctx, listas);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SimpleDialog), findsNothing);
      await t.enterText(find.byKey(const ValueKey('buscar-playlist-picker')), 'jazz');
      await t.pump();
      expect(find.text('Rock Clásico'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect((await futuro)?.name, 'Jazz de Mañana');
    });

    testWidgets('Esc cierra el selector sin elegir nada', (t) async {
      final ctx = await montar(t);
      final futuro = pickPlaylist(ctx, listas);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(await futuro, isNull);
      expect(find.text('Rock Clásico'), findsNothing);
    });

    testWidgets('el menú propio se recorre con flechas y salta las cabeceras', (
      t,
    ) async {
      final ctx = await montar(t);
      final futuro = mostrarMenuNeoFy<String>(
        ctx,
        punto: const Offset(20, 20),
        entradas: const [
          EntradaMenuNeoFy.cabecera('Ordenar por'),
          EntradaMenuNeoFy(valor: 'a', texto: 'Recientes'),
          EntradaMenuNeoFy(valor: 'b', texto: 'Alfabético', marcada: true),
        ],
      );
      await t.pumpAndSettle();
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(await futuro, 'b');
    });

    testWidgets('confirmar usa el panel propio y Cancelar devuelve false', (
      t,
    ) async {
      final ctx = await montar(t);
      final futuro = confirmarNeoFy(
        ctx,
        mensaje: '¿Quitar esta canción?',
        textoConfirmar: 'Quitar',
        destructiva: true,
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-confirmar-neofy')), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await t.tap(find.text('Cancelar'));
      await t.pumpAndSettle();
      expect(await futuro, isFalse);
    });

    testWidgets('el popover se abre debajo del control y no se sale de la ventana', (
      t,
    ) async {
      final ctx = await montar(t);
      unawaited(
        mostrarMenuNeoFy<int>(
          ctx,
          ancla: const Rect.fromLTWH(780, 100, 20, 20),
          entradas: const [EntradaMenuNeoFy(valor: 1, texto: 'Uno')],
        ),
      );
      await t.pumpAndSettle();
      final caja = t.getRect(find.byType(SuperficiePanelNeoFy));
      final ventana = t.view.physicalSize / t.view.devicePixelRatio;
      expect(caja.top, greaterThanOrEqualTo(120));
      expect(caja.right, lessThanOrEqualTo(ventana.width));
    });
  });
}

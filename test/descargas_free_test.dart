import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/descargas_free.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/playback_backend.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/track_matcher.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/ui/boton_descarga.dart';
import 'package:neofy/ui/descargas_screen.dart';

import 'soporte/free_web.dart';

class _Motor extends Fake implements PlaybackBackend {
  @override
  void dispose() {}
}

Track _pista(String id) => Track(
      id: id,
      uri: 'spotify:track:$id',
      name: 'Canción $id',
      artists: 'Artista',
      album: '',
      artSmall: null,
      artMedium: null,
      durationMs: 1000,
      isLocal: false,
    );

AudioDePista _audio(String id) => (
      match: MatchEntry(
        spotifyTrackId: id,
        videoId: 'v$id',
        title: id,
        channel: '',
        confidence: 90,
        verifiedAtMs: 1,
      ),
      stream: ResolvedAudioStream(
        videoId: 'v$id',
        url: 'https://audio.test/$id',
        mimeType: 'audio/mp4',
        bitrate: 128000,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userAgent: 'ua',
        clientName: 'TV',
      ),
    );

void main() {
  const peso = 9 * 1024 * 1024;
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('neofy_descargas'));
  tearDown(() => dir.deleteSync(recursive: true));

  http.Client red({Set<String> caidas = const {}, List<String>? rangos}) =>
      MockClient((r) async {
        final id = r.url.pathSegments.last;
        if (caidas.contains(id)) return http.Response('', 403);
        final rango = r.headers['Range']!;
        rangos?.add(rango);
        final [ini, fin] =
            rango.substring(6).split('-').map(int.parse).toList();
        final hasta = fin >= peso ? peso - 1 : fin;
        return http.Response.bytes(
          List.filled(hasta - ini + 1, 7),
          206,
          headers: {'content-range': 'bytes $ini-$hasta/$peso'},
        );
      });

  DescargasFree crear(http.Client cliente, {BuscarAudio? buscar}) =>
      DescargasFree(
        buscar: buscar ?? (t, {renovar = false}) async => _audio(t.id),
        carpeta: () => dir,
        cliente: cliente,
      );

  test('guarda la lista entera por trozos y la recuerda al reabrir', () async {
    final rangos = <String>[];
    final d = crear(red(rangos: rangos));
    final pistas = [_pista('a'), _pista('b'), _pista('a')];
    expect(await d.descargar('L', () async => pistas), isNull);
    expect(rangos, hasLength(6));
    expect(d.completa('L', pistas), isTrue);
    expect(d.bytes, 2 * peso);

    final otra = crear(red());
    await otra.cargar();
    final audio = otra.de('a')!;
    expect(audio.stream.clientName, Descargas.via);
    expect(audio.match.videoId, 'va');
    expect(File(audio.stream.url.substring(5)).lengthSync(), peso);
  });

  test('la biblioteca conserva metadatos, admite índices antiguos y aísla entradas rotas', () async {
    final d = crear(red());
    await d.descargar('L', () async => [_pista('a'), _pista('b'), _pista('c')]);
    final indice = File('${dir.path}/descargas.json');
    final mapa = jsonDecode(await indice.readAsString()) as Map;
    mapa['a'].remove('pista');
    mapa['b'] = 'dañada';
    await indice.writeAsString(jsonEncode(mapa));
    final otra = crear(red());
    await otra.cargar();
    expect(otra.pistas.map((t) => t.name), ['a', 'Canción c']);
    expect(otra.carpeta, dir.absolute.path);
    expect(File(otra.rutaDe('c')!).lengthSync(), peso);
    await otra.descartar('c');
    expect(jsonDecode(await indice.readAsString()), isNot(contains('c')));
    d.dispose();
    otra.dispose();
  });

  test('lo que se guardó con el audio de otra canción se vuelve a descargar', () async {
    final d = crear(red());
    final pistas = [_pista('a'), _pista('b')];
    await d.descargar('L', () async => pistas);
    await d.descargar('M', () async => [_pista('a')]);
    final indice = File('${dir.path}/descargas.json');
    final mapa = jsonDecode(await indice.readAsString()) as Map;
    mapa['a']['match']
      ..['title'] = 'ghost girl'
      ..['channel'] = 'Otro artista';
    await indice.writeAsString(jsonEncode(mapa));
    d.dispose();

    final otra = crear(red());
    await otra.cargar();
    expect(otra.ajenas, 1);
    expect(otra.de('a'), isNull);
    expect(otra.de('b'), isNotNull);
    expect(otra.completa('L', pistas), isFalse);
    await otra.descargar('L', () async => pistas);
    expect(otra.de('a')!.match.title, 'a');
    expect(otra.completa('L', pistas), isTrue);
    expect(otra.completa('M', [_pista('a')]), isTrue);
    otra.dispose();
  });

  test('el orden en Descargas no depende de la velocidad de cada transferencia', () async {
    final segunda = Completer<void>();
    final d = crear(MockClient((r) async {
      if (r.url.path.endsWith('/a')) {
        await segunda.future;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      } else {
        segunda.complete();
      }
      return http.Response.bytes([1, 2, 3], 200);
    }));
    await d.descargar('L', () async => [_pista('a'), _pista('b')]);
    expect(d.pistas.map((t) => t.id), ['a', 'b']);
    final abiertas = crear(red());
    await abiertas.cargar();
    expect(abiertas.pistas.map((t) => t.id), ['a', 'b']);
    d.dispose();
    abiertas.dispose();
  });

  test('un rango repetido o incompleto no se publica como una descarga correcta', () async {
    final d = crear(MockClient((_) async => http.Response.bytes(
        [1,2], 206, headers: {'content-range': 'bytes 1-2/3'})));
    expect(await d.descargar('L', () async => [_pista('a')]), contains('1 canción'));
    expect(d.canciones, 0);
    expect(dir.listSync().where((f) => f.path.endsWith('.parte')), isEmpty);
    d.dispose();
  });

  test('una descarga en vuelo no puede restaurar una versión descartada', () async {
    final inicio = Completer<void>();
    final seguir = Completer<void>();
    final d = crear(red(), buscar: (t, {renovar = false}) async {
      inicio.complete();
      await seguir.future;
      return _audio(t.id);
    });
    final pendiente = d.descargar('L', () async => [_pista('a')]);
    await inicio.future;
    await d.descartar('a');
    seguir.complete();
    await pendiente;
    expect(d.de('a'), isNull);
    expect(d.canciones, 0);
    d.dispose();
  });

  test('avisa de las que fallan y solo repite esas', () async {
    final pistas = [_pista('a'), _pista('b')];
    var buscadas = <String>[];
    Future<AudioDePista?> buscar(Track t, {bool renovar = false}) async {
      buscadas.add('${t.id}$renovar');
      return _audio(t.id);
    }

    final caidas = {'b'};
    final d = crear(red(caidas: caidas), buscar: buscar);
    expect(await d.descargar('L', () async => pistas), contains('1 canción'));
    expect(buscadas, containsAll(['bfalse', 'btrue']));
    expect(d.completa('L', pistas), isFalse);
    caidas.clear();
    buscadas = [];
    expect(await d.descargar('L', () async => pistas), isNull);
    expect(buscadas, ['bfalse']);
    expect(dir.listSync().where((f) => f.path.endsWith('.parte')), isEmpty);
  });

  test('quitar una lista respeta las canciones de otra', () async {
    final d = crear(red());
    await d.descargar('L1', () async => [_pista('a'), _pista('b')]);
    await d.descargar('L2', () async => [_pista('b')]);
    expect(d.bytesDe('L1'), peso);
    await d.quitar('L1');
    expect(d.de('a'), isNull);
    expect(d.de('b'), isNotNull);
    await d.quitarTodo();
    expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['descargas.json']);
  });

  test('se detiene si YouTube rechaza varias seguidas, no por una suelta', () async {
    final acceso = AccesoYouTube.verificacion;
    var buscadas = 0;
    final todas = crear(
      red(),
      buscar: (t, {renovar = false}) async {
        buscadas++;
        throw acceso;
      },
    );
    final muchas = [for (var i = 0; i < 40; i++) _pista('p$i')];
    expect(await todas.descargar('L', () async => muchas), acceso.mensaje);
    expect(buscadas, lessThan(12));
    expect(todas.enCurso('L'), isNull);

    final una = crear(
      red(),
      buscar: (t, {renovar = false}) async =>
          t.id == 'p0' ? throw acceso : _audio(t.id),
    );
    final aviso = await una.descargar('L', () async => muchas.take(4).toList());
    expect(aviso, contains('1 canción'));
    expect(una.canciones, 3);
  });

  testWidgets('Descargas muestra, localiza y filtra las copias guardadas', (t) async {
    final config = ConfigFreeTest();
    final auth = SpotifyAuth(config);
    final api = SpotifyApi(auth);
    final likes = LikedStore(api: api, auth: auth, directorio: dir);
    final d = (await t.runAsync(() async {
      final copias = crear(MockClient((_) async => http.Response.bytes([1, 2, 3], 200)));
      await copias.descargar('L', () async => [_pista('a'), _pista('b')]);
      return copias;
    }))!;
    final player = PlayerController(api, config)
      ..isPremium = false
      ..conectarFallbackBackend(_Motor())
      ..descargasFree = d;
    await t.pumpWidget(MaterialApp(
      theme: construirThemeData(temaNeoFyExperimental),
      home: Scaffold(body: DescargasScreen(player: player, likes: likes)),
    ));
    await t.pumpAndSettle();
    expect(find.text('Abrir carpeta'), findsOneWidget);
    expect(find.text('Canción a'), findsOneWidget);
    expect(find.text('Canción b'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Canción b');
    await t.pumpAndSettle();
    expect(find.text('Canción a'), findsNothing);
    expect(d.rutaDe('b'), endsWith('b.m4a'));
    await t.pumpWidget(const SizedBox());
    player.dispose();
    likes.dispose();
    d.dispose();
  });

  testWidgets('el botón descarga la lista, muestra el avance y la quita', (t) async {
    final config = ConfigFreeTest();
    final player = PlayerController(SpotifyApi(SpotifyAuth(config)), config);
    final paso = Completer<void>();
    final d = crear(
      red(),
      buscar: (t, {renovar = false}) async {
        await paso.future;
        return _audio(t.id);
      },
    );
    player.descargasFree = d;
    final pistas = [_pista('a'), _pista('b')];
    Future<void> pintar() async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(
        theme: construirThemeData(temaNeoFyExperimental),
        home: Scaffold(
          body: BotonDescarga(player: player, lista: 'L', pistas: pistas),
        ),
      ));
    }

    Future<void> esperar(Finder que) async {
      for (var i = 0; i < 100 && que.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
      expect(que, findsOneWidget);
    }

    await pintar();
    expect(find.byType(IconButton), findsNothing, reason: 'con Premium no sale');

    player
      ..isPremium = false
      ..conectarFallbackBackend(_Motor());
    await pintar();
    await t.runAsync(() => t.tap(find.byTooltip('Descargar todas las canciones')));
    await esperar(find.byTooltip('Descargando 0 de 2. Pulsa para parar'));
    paso.complete();
    await esperar(find.byTooltip('Quitar la descarga'));

    await t.tap(find.byTooltip('Quitar la descarga'));
    await t.pumpAndSettle();
    await t.runAsync(() => t.tap(find.text('Borrar')));
    await t.pump();
    await esperar(find.byTooltip('Descargar todas las canciones'));
    expect(d.canciones, 0);
    await t.pumpWidget(const SizedBox());
    player.dispose();
  });
}

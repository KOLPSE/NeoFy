import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/playback_backend.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/podcasts.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/track_catalog.dart';
import 'package:neofy/core/track_matcher.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/novedades_screen.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/ui/now_playing_bar.dart';
import 'package:neofy/ui/podcast_screen.dart';
import 'package:neofy/ui/track_tile.dart';
import 'package:neofy/ui/version_audio.dart';
import 'package:neofy_core/novedades.dart';

import 'soporte/free_web.dart';

const pista = Track(
  id: 'a',
  uri: 'spotify:track:a',
  name: 'Luz de enero',
  artists: 'Sol',
  album: 'Norte',
  artSmall: null,
  artMedium: null,
  durationMs: 180000,
  isLocal: false,
);

class _Programas extends Fake implements SpotifyApi {
  @override
  final FichasDeEpisodios fichas = FichasDeEpisodios();

  @override
  Future<ApiPage<PodcastEpisode>> podcastEpisodes(
    String showId, {
    int offset = 0,
  }) async => ApiPage(
    items: [
      PodcastEpisode(
        track: pista.copyWith(uri: 'spotify:episode:a', artists: ''),
        releaseDate: '2026-12-03',
        description: 'Entrevista',
        playable: true,
      ),
    ],
    hasMore: false,
    rawCount: 1,
  );
}

class _Motor extends Fake implements PlaybackBackend {
  Track? ultima;
  @override
  AccesoYouTube? get accesoYouTube => null;
  @override
  bool get sesionYouTubeActiva => false;
  @override
  List<Track> get upNextTracks => const [];
  @override
  int get diferenciaDuracionMs => 0;

  @override
  Future<void> playTrack(String uri, {Track? pista}) async {
    ultima = pista;
  }

  @override
  Future<void> seedAndResume({
    Track? track,
    int positionMs = 0,
    String? contextUri,
    List<Track> queue = const <Track>[],
    bool autoPlay = false,
    bool shuffle = false,
    String repeat = 'off',
    int? volume,
  }) async {
    ultima = track;
  }

  @override
  void dispose() {}
}

InnertubeTrackCandidate opcion(
  String titulo, {
  String canal = 'Sol',
  String id = 'video',
}) => InnertubeTrackCandidate(
  videoId: id,
  title: titulo,
  channel: canal,
  isSong: true,
  album: 'Norte',
  durationMs: 180000,
);

Map<String, dynamic> resultados(String titulo) => {
  'contents': {
    'sectionListRenderer': {
      'contents': [
        for (final id in ['a', 'a', 'b'])
          {
            'musicCardShelfRenderer': {
              'title': {'simpleText': '$titulo $id'},
              'subtitle': {'simpleText': 'Otro canal • 3:00'},
              'onTap': {
                'watchEndpoint': {'videoId': id},
              },
            },
          },
      ],
    },
  },
};

void main() {
  test(
    'misma duración y álbum no convierten una variante o un homónimo en el original',
    () {
      for (final c in [
        opcion('Luz de enero (Remix)'),
        opcion('Luz de enero (En vivo)'),
        opcion('Luz de enero (sped up)'),
        opcion('Luz de enero (acústico)'),
        opcion('Luz de enero', canal: 'Solana'),
        opcion('Niebla de abril'),
        opcion('Luz de enero (Radio Edit)'),
        opcion('Luz de enero - Cover'),
        const InnertubeTrackCandidate(
          videoId: 'v',
          title: 'Luz de enero',
          channel: 'Sol',
          subtitle: 'Canción • Sol • Norte (Club Mix) • 3:00',
        ),
      ]) {
        expect(TrackMatcher.scoreCandidate(pista, c), isNull, reason: c.title);
      }
      expect(
        TrackMatcher.scoreCandidate(pista, opcion('Luz de enero')),
        isNotNull,
      );
      expect(
        TrackMatcher.scoreCandidate(
          pista.copyWith(name: 'Luz de enero (Remix)'),
          opcion('Luz de enero (Remix)'),
        ),
        isNotNull,
      );
      expect(
        TrackMatcher.scoreCandidate(
          pista.copyWith(name: 'Luz de enero (Remix)'),
          opcion('Luz de enero'),
        ),
        isNull,
      );
      expect(
        TrackMatcher.scoreCandidate(
          pista.copyWith(name: 'Luz de enero - Radio Edit'),
          opcion('Luz de enero'),
        ),
        isNotNull,
      );
      expect(
        TrackMatcher.scoreCandidate(
          pista.copyWith(artists: 'Sol, Luna'),
          opcion('Luz de enero', canal: 'Luna'),
        ),
        isNotNull,
      );
      // Quién colabora no cambia la canción; que sea un remix, sí.
      final remix = pista.copyWith(name: 'Luz de enero - Remix', artists: 'Sol, Luna, Mar');
      for (final titulo in [
        'Luz de enero (Remix) (con Luna y Mar)',
        'Luz de enero (Remix) [Official Video]',
        'Sol - Luz de enero (Remix) ft. Luna, Mar',
      ]) {
        expect(TrackMatcher.scoreCandidate(remix, opcion(titulo)), isNotNull, reason: titulo);
        expect(TrackMatcher.scoreCandidate(pista, opcion(titulo)), isNull, reason: titulo);
      }
      expect(
        TrackMatcher.scoreCandidate(pista, opcion('Luz de enero (Live with Luna)')),
        isNull,
      );
      expect(
        const InnertubeTrackCandidate(
          videoId: 'v',
          title: 'Luz',
          channel: '',
          subtitle: 'Vídeo • Sol y Luna • 38 M de visualizaciones • 4:40',
        ).autor,
        'Sol y Luna',
      );
      expect(TrackMatcher.normalizeText('東京'), '東京');
      expect(
        TrackMatcher.scoreCandidate(
          pista.copyWith(name: 'Sale el sol'),
          opcion('Sale el sol', canal: 'Otro artista'),
        ),
        isNull,
      );
    },
  );

  test(
    'la elección manual admite otro título, sobrevive al reinicio y puede deshacerse',
    () async {
      final dir = Directory.systemTemp.createTempSync('neofy-version');
      addTearDown(() => dir.deleteSync(recursive: true));
      TrackMatcher crear() {
        final matcher = TrackMatcher(
          cache: MatchCache(cacheDirResolver: () => dir, maxAge: Duration.zero),
          searchFn: (_, {params}) async => resultados('Distinta'),
        );
        addTearDown(matcher.dispose);
        return matcher;
      }

      final m = crear();
      final opciones = await m.opciones('otro nombre');
      expect(opciones.map((c) => c.videoId), ['a', 'b']);
      await m.elegir(pista, opciones.last);
      await m.cache.clear();
      final m2 = crear();
      expect((await m2.resolveTrack(pista, bypassCache: true))?.videoId, 'b');
      await m2.elegir(pista, null);
      expect(await crear().resolveTrack(pista), isNull);
    },
  );

  test('un resultado automático tardío no pisa la elección manual', () async {
    final demora = Completer<Map<String, dynamic>>();
    final inicio = Completer<void>();
    final m = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      searchFn: (_, {params}) {
        if (!inicio.isCompleted) inicio.complete();
        return demora.future;
      },
    );
    addTearDown(m.dispose);
    final automatico = m.resolveTrack(pista);
    await inicio.future;
    await m.elegir(pista, opcion('Otra edición'));
    demora.complete({});
    expect((await automatico)?.videoId, 'video');
  });

  test(
    'un episodio requiere elección expresa y nunca se confunde con una canción',
    () async {
      final m = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        searchFn: (_, {params}) async => fail('No se debe buscar una canción'),
      );
      addTearDown(m.dispose);
      final episodio = pista.copyWith(uri: 'spotify:episode:a');
      await m.elegir(pista, opcion('Otro título'));
      expect(await m.resolveTrack(episodio), isNull);
      await m.elegir(episodio, opcion('Episodio', id: 'e'));
      expect((await m.resolveTrack(episodio))?.videoId, 'e');
      expect((await m.resolveTrack(pista))?.videoId, 'video');
      await m.elegir(episodio, null);
      expect(await m.resolveTrack(episodio), isNull);
    },
  );

  test(
    'invertir respeta repeticiones, filtros y listas mayores que la caché',
    () async {
      final otra = pista.copyWith(id: 'b', uri: 'spotify:track:b', name: 'Sur');
      final ultima = pista.copyWith(
        id: 'c',
        uri: 'spotify:track:c',
        name: 'Luz roja',
      );
      final original = [pista, otra, pista, ultima];
      final vista = filtrarYOrdenarPistas(
        original,
        consulta: 'luz',
        columna: OrdenPistas.inverso,
        ascendente: false,
      );
      expect(vista, [ultima, pista, pista]);
      expect(original, [pista, otra, pista, ultima]);
      expect(
        alternarOrdenPistas(
          OrdenPistas.inverso,
          false,
          OrdenPistas.inverso,
        ).orden,
        OrdenPistas.defecto,
      );
      final todas = [
        for (var i = 0; i < 1600; i++)
          pista.copyWith(id: '$i', uri: 'spotify:track:$i'),
      ];
      final cola = await TrackCatalog().resolverPorUris(
        [for (final p in todas) p.uri],
        pistasDirectas: todas,
        fetchTracksByIds: (_) async =>
            fail('La vista ya contiene los metadatos'),
      );
      expect(cola, todas);
    },
  );

  test('Stable sigue visible tras una página entera de Previews', () async {
    final peticiones = <Uri>[];
    final u = Updater(
      instalaSolo: false,
      canalInicial: CanalActualizacion.estable,
      versionActual: '1.7.2',
      cliente: MockClient((r) async {
        peticiones.add(r.url);
        return http.Response(
          jsonEncode(
            r.url.queryParameters['page'] == '2'
                ? [
                    {'tag_name': 'v1.7.3'},
                  ]
                : [
                    for (var i = 0; i < 20; i++)
                      {'tag_name': 'v1.7.3.${136 - i}'},
                  ],
          ),
          200,
        );
      }),
    );
    addTearDown(u.dispose);
    await u.buscar();
    expect(u.versionDisponible, '1.7.3');
    expect(peticiones, hasLength(2));
  });

  testWidgets(
    'desde un pódcast se elige el episodio antes de reproducir en Free',
    (t) async {
      final config = ConfigFreeTest();
      final motor = _Motor();
      final player = PlayerController(SpotifyApi(SpotifyAuth(config)), config)
        ..isPremium = false
        ..conectarFallbackBackend(motor);
      final matcher = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        searchFn: (q, {params}) async => resultados(q),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: VersionesAudio(
            player: player,
            matcher: matcher,
            cambiar: matcher.elegir,
            child: Scaffold(
              body: PodcastScreen(
                podcast: const Podcast(
                  id: 's',
                  name: 'Programa',
                  publisher: 'Canal',
                  description: 'Semanal',
                  art: null,
                ),
                player: player,
                api: _Programas(),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(motor.ultima, isNull);
      await t.tap(find.byTooltip('Más opciones'));
      await t.pumpAndSettle();
      await t.tap(find.text('Elegir en YouTube'));
      await t.pumpAndSettle();
      await t.tap(find.text('Programa Luz de enero b'));
      await t.pumpAndSettle();
      expect(motor.ultima?.uri, 'spotify:episode:a');
      expect((await matcher.resolveTrack(motor.ultima!))?.videoId, 'b');
      await t.pumpWidget(const SizedBox());
      matcher.dispose();
      player.dispose();
    },
  );

  testWidgets('la barra ofrece elegir en YouTube la canción que falta', (t) async {
    final config = ConfigFreeTest();
    final player = PlayerController(SpotifyApi(SpotifyAuth(config)), config)
      ..isPremium = false
      ..conectarFallbackBackend(_Motor())
      ..lastError = 'No se encontró una fuente de audio para «Luz de enero».';
    final matcher = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      searchFn: (q, {params}) async => resultados(q),
    );
    final librespot = LibrespotManager(config);
    await t.pumpWidget(
      MaterialApp(
        home: VersionesAudio(
          player: player,
          matcher: matcher,
          cambiar: matcher.elegir,
          child: Scaffold(
            bottomNavigationBar: NowPlayingBar(player: player, librespot: librespot),
          ),
        ),
      ),
    );
    player.fijarPistaSinAudio(pista);
    await t.pump();
    expect(find.textContaining('fuente de audio'), findsNothing);
    await t.tap(find.text('Elegir en YouTube'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sol Luz de enero b'));
    await t.pumpAndSettle();
    expect((await matcher.resolveTrack(pista))?.videoId, 'b');
    player.lastError = null;
    player.fijarPistaSinAudio(null);
    await t.pump();
    expect(find.text('Elegir en YouTube'), findsNothing);
    await t.pumpWidget(const SizedBox());
    matcher.dispose();
    player.dispose();
  });

  testWidgets('los tres puntos dejan buscar otro título y guardar una opción', (
    t,
  ) async {
    final config = ConfigFreeTest();
    final player = PlayerController(SpotifyApi(SpotifyAuth(config)), config)
      ..isPremium = false
      ..conectarFallbackBackend(_Motor());
    final matcher = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      searchFn: (q, {params}) async => resultados(q),
    );
    await t.pumpWidget(
      MaterialApp(
        home: VersionesAudio(
          player: player,
          matcher: matcher,
          cambiar: matcher.elegir,
          child: const Scaffold(
            body: TrackTile(track: pista, actions: TrackActions()),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Más opciones'));
    await t.pumpAndSettle();
    await t.tap(find.text('Elegir en YouTube'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Otra edición');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.tap(find.text('Otra edición b'));
    await t.pumpAndSettle();
    expect((await matcher.cache.elegida(pista.uri))?.videoId, 'b');
    expect(find.byType(Dialog), findsNothing);
    await t.pumpWidget(const SizedBox());
    matcher.dispose();
    player.dispose();
  });

  test(
    'el resumen se muestra solo al cambiar de versión o compilación',
    () async {
      final dir = Directory.systemTemp.createTempSync('neofy-resumen');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<Novedades?> leer(String version, [String? compilacion]) =>
          Novedades.pendientes(
            directorio: dir,
            version: version,
            compilacion: compilacion,
            archivosPrevios: const ['config.json'],
            leerNotas: () async =>
                '## Features\n- A\n- B\n- C\n- D\n## Fixes\n- E',
          );
      expect(await leer('1'), isNull);
      final aviso = (await leer('2'))!;
      expect(aviso.nuevas, ['A', 'B', 'C']);
      expect(aviso.correcciones, ['E']);
      await aviso.marcarVistas();
      expect(await leer('2'), isNull);
      expect(await leer('1'), isNull);
      expect(await leer('2', 'otra'), isNotNull);
    },
  );

  testWidgets('una instalación anterior ve el resumen y entra con Entendido', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync('neofy-anterior');
    File('${dir.path}/config.json').writeAsStringSync('{}');
    final aviso = await t.runAsync(
      () => Novedades.pendientes(
        directorio: dir,
        version: '2',
        archivosPrevios: const ['config.json'],
        leerNotas: () async =>
            '## Features\n- Una mejora\n## Fixes\n- Un arreglo',
      ),
    );
    var dentro = false;
    await t.pumpWidget(
      MaterialApp(
        home: NovedadesScreen(resumen: aviso!, continuar: () => dentro = true),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Una mejora'), findsOneWidget);
    expect(find.text('Un arreglo'), findsOneWidget);
    await t.tap(find.text('Entendido'));
    expect(dentro, isTrue);
    for (
      var i = 0;
      i < 60 && !File('${dir.path}/novedades_vistas.txt').existsSync();
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(File('${dir.path}/novedades_vistas.txt').existsSync(), isTrue);
    dir.deleteSync(recursive: true);
  });
}

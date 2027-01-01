import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/audio_fallback_sidecar.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/descargas_free.dart';
import 'package:neofy/core/local_fallback_backend.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/playback_backend.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/podcast_matcher.dart';
import 'package:neofy/core/podcasts.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/track_matcher.dart';
import 'package:neofy/ui/controles_reproduccion.dart';
import 'package:neofy/ui/podcast_screen.dart';
import 'package:neofy/ui/podcasts_inicio.dart';
import 'package:neofy/ui/version_audio.dart';

const _hora = 3600000;

Track _ep(int n, {int ms = _hora}) => Track(
  id: 'e$n',
  uri: 'spotify:episode:e$n',
  name: 'Episodio $n',
  artists: 'Programa',
  album: 'Programa',
  artSmall: null,
  artMedium: null,
  durationMs: ms,
  isLocal: false,
);

const _cancion = Track(
  id: 'c1',
  uri: 'spotify:track:c1',
  name: 'Canción',
  artists: 'Artista',
  album: 'Disco',
  artSmall: null,
  artMedium: null,
  durationMs: 180000,
  isLocal: false,
);

const _programa = Podcast(
  id: 's',
  name: 'Programa',
  publisher: 'Canal',
  description: 'Semanal',
  art: null,
);

class _Config extends AppConfig {
  @override
  Future<void> save() async {}
}

class _Auth extends SpotifyAuth {
  _Auth(super.config);
  @override
  Future<String> accessToken() async => 'token';
}

class _Sidecar extends Fake implements AudioSidecarClient {
  final _eventos = StreamController<AudioSidecarEvent>.broadcast(sync: true);
  final ordenes = <String>[];

  @override
  Stream<AudioSidecarEvent> get events => _eventos.stream;
  @override
  bool get isRunning => true;
  @override
  Future<bool> ensureStarted() async => true;
  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async {
    ordenes.add('play $trackId $startMs $url');
    suena(trackId, startMs);
    return true;
  }

  @override
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  }) async => true;
  @override
  Future<bool> crossfade({
    required String url,
    required String trackId,
    int startMs = 0,
    required int durationMs,
    String? userAgent,
    String? mimeType,
  }) async {
    ordenes.add('crossfade $trackId');
    return true;
  }

  @override
  Future<void> pause() async => ordenes.add('pause');
  @override
  Future<void> resume() async => ordenes.add('resume');
  @override
  Future<void> seek(int positionMs) async => ordenes.add('seek $positionMs');
  @override
  Future<void> setSpeed(double speed) async => ordenes.add('speed $speed');
  @override
  Future<void> setVolume({required int volume, required bool muted}) async {}
  @override
  Future<void> setCrossfade(bool enabled, int durationMs) async {}
  @override
  Future<void> stopPlayback() async => ordenes.add('stop');
  @override
  Future<void> stop() async {}

  void suena(String id, int ms, {int dura = _hora}) => _eventos.add(
    AudioStateEvent(
      status: 'playing',
      trackId: id,
      positionMs: ms,
      durationMs: dura,
      crossfadeActive: false,
    ),
  );
  void emitir(AudioSidecarEvent e) => _eventos.add(e);
}

class _Podcasts extends PodcastMatcher {
  _Podcasts() : super(pausa: Duration.zero);
  final estados = <String, EstadoEpisodio>{};
  final _vistos = <String, BusquedaEpisodio>{};
  bool sinRed = false;

  @override
  Future<BusquedaEpisodio> buscar(Track track) async {
    if (sinRed) throw const YouTubeNoResponde();
    final estado = estados[track.uri] ?? EstadoEpisodio.encontrado;
    return _vistos[track.uri] = BusquedaEpisodio(
      estado,
      entrada: estado != EstadoEpisodio.encontrado
          ? null
          : MatchEntry(
              spotifyTrackId: track.id,
              videoId: 'v${track.id}',
              title: track.name,
              channel: 'Canal',
              confidence: 100,
              verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
              durationMs: track.durationMs,
            ),
      opciones: [
        for (var i = 1; i < 4; i++)
          InnertubeTrackCandidate(
            videoId: 'op$i',
            title: 'Del programa $i',
            channel: 'Canal',
            isSong: false,
            album: '',
            durationMs: _hora,
          ),
      ],
    );
  }

  @override
  Future<List<InnertubeTrackCandidate>> opciones(Track track) async =>
      (await buscar(track)).opciones;

  @override
  BusquedaEpisodio? conocido(String uri) => _vistos[uri];
}

class _Audio extends AudioStreamResolver {
  _Audio() : super(enableYtDlpFallback: false);
  int pedidos = 0;
  Duration dura = const Duration(hours: 5);

  @override
  Future<ResolvedAudioStream?> resolve(
    String videoId, {
    bool forceRefresh = false,
    Set<String> excluirClientes = const {},
  }) async => ResolvedAudioStream(
    videoId: videoId,
    url: 'https://audio/$videoId/${++pedidos}',
    mimeType: 'audio/mp4',
    bitrate: 128,
    expiresAt: DateTime.now().add(dura),
    userAgent: 'prueba',
    clientName: 'VR',
  );
}

class _Entorno {
  _Entorno._(this.dir, this.config, this.api, this.player, this.progreso);

  final Directory dir;
  final AppConfig config;
  final SpotifyApi api;
  final PlayerController player;
  final ProgresoPodcasts progreso;
  final sidecar = _Sidecar();
  final podcasts = _Podcasts();
  final audio = _Audio();
  late final TrackMatcher matcher = TrackMatcher(
    cache: MatchCache(persistToDisk: false),
    podcasts: podcasts,
    searchFn: (_, {params}) async => null,
  );
  late final LocalFallbackBackend motor;
  final sinAudio = <String>[];

  static _Entorno crear({bool premium = false, http.Client? cliente}) {
    final dir = Directory.systemTemp.createTempSync('neofy_podcast_');
    final config = _Config();
    final http.Client red =
        cliente ?? MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(_Auth(config), cliente: red);
    final player = PlayerController(api, config)..isPremium = premium;
    final e = _Entorno._(
      dir,
      config,
      api,
      player,
      ProgresoPodcasts(carpeta: () => dir),
    );
    e.motor = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: e.matcher,
      streamResolver: e.audio,
      sidecar: e.sidecar,
      onEstado: player.aplicarEstadoFallback,
      onError: (m) => player.lastError = m.isEmpty ? null : m,
      onSinAudio: player.fijarPistaSinAudio,
      onElegirEpisodio: player.pedirElegirEpisodio,
      progreso: e.progreso,
    );
    player
      ..progreso = e.progreso
      ..conectarFallbackBackend(e.motor);
    return e;
  }

  void cerrar() {
    player.dispose();
    progreso.dispose();
    matcher.dispose();
    audio.dispose();
    podcasts.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }

  List<String> get sonados => [
    for (final o in sidecar.ordenes)
      if (o.startsWith('play ')) o.split(' ').skip(1).take(2).join(' '),
  ];
}

Future<void> _un() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> _abrir(_Entorno e, {int desde = 0}) => e.player.playEpisodio(
  _ep(desde),
  programaUri: 'spotify:show:s',
  orden: [for (var i = 0; i < 3; i++) _ep(i)],
);

void main() {
  podcastsDePrueba = true;
  TestWidgetsFlutterBinding.ensureInitialized();

  group('motor', () {
    late _Entorno e;
    setUp(() => e = _Entorno.crear());
    tearDown(() => e.cerrar());

    test('suena dentro, sigue por su minuto y al acabar pone el siguiente',
        () async {
      e.progreso.anotar(_ep(0), 1000000);
      await _abrir(e);
      expect(e.sonados, ['e0 1000000']);
      expect(e.player.state.track?.name, 'Episodio 0');
      expect(e.player.state.track?.artists, 'Programa');

      // Una canción en medio no borra el minuto del episodio.
      e.sidecar.suena('e0', 1500000);
      await e.player.playTrack(_cancion.uri, pista: _cancion);
      await _abrir(e);
      expect(e.sonados.last, 'e0 1000000');

      e.sidecar.suena('e0', _hora - 500);
      e.sidecar.emitir(const AudioEndedEvent('e0'));
      await _un();
      expect(e.sonados.last, 'e1 0');
      expect(e.progreso.escuchado('spotify:episode:e0'), isTrue);
    });

    test('un corte pide otra dirección y sigue en el mismo segundo', () async {
      await _abrir(e);
      e.sidecar.suena('e0', 2000000);
      e.sidecar.emitir(
        const AudioErrorEvent(
          trackId: 'e0',
          code: 'http_403',
          message: '403',
        ),
      );
      await _un();
      // El motor también corta diciendo que ha acabado cuando no es verdad.
      e.sidecar.suena('e0', 2600000);
      e.sidecar.emitir(const AudioEndedEvent('e0'));
      await _un();
      expect(e.sonados, ['e0 0', 'e0 2000000', 'e0 2600000']);
      expect(
        e.sidecar.ordenes.where((o) => o.startsWith('play')).toSet(),
        hasLength(3),
      );
      expect(e.progreso.escuchado('spotify:episode:e0'), isFalse);
    });

    test('tras una noche en pausa renueva la dirección al continuar', () async {
      e.audio.dura = const Duration(milliseconds: 1);
      await _abrir(e);
      e.sidecar.suena('e0', 900000);
      await e.player.togglePlay();
      await _un();
      e.audio.dura = const Duration(hours: 5);
      await e.player.togglePlay();
      expect(e.sonados, ['e0 0', 'e0 900000']);
      await e.player.togglePlay();
      await e.player.togglePlay();
      expect(e.sidecar.ordenes.last, 'resume');
    });

    test('sin crossfade entre episodios y cada cosa a su velocidad', () async {
      e.config
        ..modoTransicion = ModoTransicion.crossfade
        ..crossfadeSegundos = 8
        ..velocidadPodcasts = 1.5;
      await _abrir(e);
      expect(e.sidecar.ordenes, contains('speed 1.5'));
      e.sidecar.suena('e0', _hora - 6000);
      await _un();
      e.sidecar.suena('e0', _hora - 4000);
      await _un();
      expect(e.sidecar.ordenes.join(), isNot(contains('crossfade')));
      expect(e.player.velocidad, 1.5);

      await e.player.cambiarVelocidad(2);
      expect(e.sidecar.ordenes.last, 'speed 2.0');
      await e.player.saltar(const Duration(seconds: -15));
      expect(e.sidecar.ordenes.last, startsWith('seek '));
    });

    test('con dudas pregunta y si no está lo dice, sin saltar a otro',
        () async {
      final preguntas = <String?>[];
      e.player.elegirEpisodio.addListener(
        () => preguntas.add(e.player.elegirEpisodio.value?.uri),
      );
      e.podcasts.estados['spotify:episode:e0'] = EstadoEpisodio.dudoso;
      e.podcasts.estados['spotify:episode:e1'] = EstadoEpisodio.noEsta;
      await _abrir(e);
      expect(preguntas.last, 'spotify:episode:e0');
      await _abrir(e, desde: 1);
      expect(preguntas.where((p) => p != null), hasLength(1));
      expect(e.player.pistaSinAudio?.uri, 'spotify:episode:e1');
      expect(e.sonados, isEmpty);

      e.podcasts
        ..estados.clear()
        ..sinRed = true;
      await _abrir(e, desde: 2);
      expect(e.player.pistaSinAudio, isNull);
      expect(e.player.lastError, contains('YouTube no responde'));
    });

    test('cerrar NeoFy a la mitad conserva el minuto', () async {
      await _abrir(e);
      e.sidecar.suena('e0', 1234000);
      e.player.anotarProgreso();
      await e.progreso.guardar();
      final otra = ProgresoPodcasts(carpeta: () => e.dir);
      await otra.cargar();
      expect(otra.reanudarEn(_ep(0)), closeTo(1234000, 1000));
      expect(otra.aMedias.single.track.name, 'Episodio 0');
    });
  });

  test('con Premium, lo que Spotify bloquea suena desde YouTube', () async {
    final pedidos = <String>[];
    final e = _Entorno.crear(
      premium: true,
      cliente: MockClient((r) async {
        pedidos.add('${r.method} ${r.url.path}');
        if (r.url.path.endsWith('/play') && r.body.contains('episode')) {
          return http.Response(
            '{"error":{"message":"Player command failed: Restriction violated"}}',
            403,
          );
        }
        if (r.url.path.endsWith('/episodes/e0')) {
          return http.Response('{"show":{"uri":"spotify:show:s"}}', 200);
        }
        return http.Response(r.method == 'GET' ? '{}' : '', 200);
      }),
    );
    addTearDown(e.cerrar);
    e.player.ourDeviceId = 'dev';
    await _abrir(e);
    await _un();
    expect(e.player.usaMotorYouTube, isTrue);
    expect(e.player.enModoFallback, isFalse);
    expect(e.player.episodioRestringido.value, isNull);
    expect(e.player.lastError, isNull);
    expect(e.sonados, ['e0 0']);
    await e.player.pause();
    expect(e.sidecar.ordenes.last, 'pause');

    // Una canción vuelve a Spotify y calla el motor de YouTube.
    await e.player.playTrack(_cancion.uri, pista: _cancion);
    expect(e.player.usaMotorYouTube, isFalse);
    expect(e.sidecar.ordenes.last, 'stop');
    expect(pedidos.last, 'PUT /v1/me/player/play');
  });

  test('un episodio se descarga suelto, sigue tras un corte y no entra en las '
      'playlists', () async {
    final dir = Directory.systemTemp.createTempSync('neofy_desc_');
    addTearDown(() => dir.deleteSync(recursive: true));
    const total = 9 * 1024 * 1024;
    final rangos = <String>[];
    final ep = _ep(0);
    final d = DescargasFree(
      carpeta: () => dir,
      buscar: (t, {renovar = false}) async => (
        match: MatchEntry(
          spotifyTrackId: t.id,
          videoId: 'v',
          title: t.name,
          channel: 'Canal',
          confidence: 100,
          verifiedAtMs: 1,
        ),
        stream: ResolvedAudioStream(
          videoId: 'v',
          url: 'https://audio/v',
          mimeType: 'audio/mp4',
          bitrate: 128,
          contentLength: total,
          expiresAt: DateTime(2100),
          userAgent: 'x',
          clientName: 'VR',
        ),
      ),
      cliente: MockClient((r) async {
        final rango = r.headers['Range']!;
        rangos.add(rango);
        if (rangos.length == 2) return http.Response('', 403);
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(rango)!;
        final a = int.parse(m[1]!);
        final b = int.parse(m[2]!).clamp(0, total - 1);
        return http.Response.bytes(
          List.filled(b - a + 1, 1),
          206,
          headers: {'content-range': 'bytes $a-$b/$total'},
        );
      }),
    );
    addTearDown(d.dispose);
    expect(await d.descargar('spotify:playlist:x', () async => [ep]), isNull);
    expect(d.episodios, 0);
    expect(await d.descargar(ep.uri, () async => [ep]), isNull);
    expect(d.episodios, 1);
    expect(d.canciones, 0);
    expect(d.completa(ep.uri, [ep]), isTrue);
    // El primer trozo no se vuelve a bajar.
    expect(rangos.where((r) => r.startsWith('bytes=0-')), hasLength(1));
    expect(Descargas.bytesEstimados(_hora) ~/ (1024 * 1024), 58);

    final otra = DescargasFree(
      carpeta: () => dir,
      buscar: (_, {renovar = false}) async => null,
    );
    addTearDown(otra.dispose);
    await otra.cargar();
    expect(otra.pistas.single.uri, ep.uri);
  });

  group('pantallas', () {
    Future<_Jugador> pintar(
      WidgetTester t,
      Widget Function(_Jugador) hijo,
    ) async {
      final config = _Config();
      final player = _Jugador(SpotifyApi(_Auth(config)), config)
        ..isPremium = false
        ..progreso = ProgresoPodcasts();
      player.conectarFallbackBackend(_Motor());
      await t.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(body: hijo(player)),
        ),
      );
      await t.pumpAndSettle();
      return player;
    }

    testWidgets('la ficha enseña lo escuchado, busca, ordena y filtra', (
      t,
    ) async {
      final player = await pintar(
        t,
        (p) => PodcastScreen(podcast: _programa, api: _Api(), player: p),
      );
      player.progreso!
        ..anotar(_ep(0), _hora - 32 * 60000)
        ..anotar(_ep(1), _hora, terminado: true);
      await t.pump();
      expect(find.text('Quedan 32 min'), findsOneWidget);
      expect(find.text('Escuchado'), findsOneWidget);
      expect(find.text('Abrir en Spotify'), findsNothing);

      await t.tap(find.text('Más episodios'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('play-episodio-spotify:episode:e2')));
      expect(player.pedido, 'e2 de e0,e1,e2 bloqueado=true');

      await t.tap(find.text('Más antiguos'));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Episodio 2')).dy,
        lessThan(t.getTopLeft(find.text('Episodio 0')).dy),
      );
      await t.tap(find.text('Sin escuchar'));
      await t.pumpAndSettle();
      expect(find.text('Episodio 1'), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('buscar-en-podcast')),
        'episodio 2',
      );
      await t.pumpAndSettle();
      expect(find.text('Episodio 0'), findsNothing);
      expect(find.text('Episodio 2'), findsOneWidget);

      await t.tap(find.byTooltip('Más opciones'));
      await t.pumpAndSettle();
      expect(find.text('Abrir en Spotify'), findsOneWidget);
      expect(find.text('Marcar como escuchado'), findsOneWidget);
      player.progreso!.dispose();
    });

    testWidgets('los saltos de 15 y 30 segundos sustituyen a anterior y '
        'siguiente', (t) async {
      final player = await pintar(
        t,
        (p) => ListenableBuilder(
          listenable: p,
          builder: (_, _) => ControlesDeTransporte(player: p),
        ),
      );
      expect(find.byTooltip('Anterior'), findsOneWidget);
      player.aplicarEstadoFallback(
        track: _ep(0),
        isPlaying: false,
        progressMs: 100000,
      );
      await t.pump();
      expect(find.byTooltip('Anterior'), findsNothing);
      await t.tap(find.byTooltip('Atrasar 15 segundos'));
      expect(player.salto, 85000);
      await t.tap(find.byTooltip('Adelantar 30 segundos'));
      expect(player.salto, 115000);
      await t.tap(find.byTooltip('Velocidad'));
      await t.pumpAndSettle();
      await t.tap(find.text('1,5×'));
      await t.pumpAndSettle();
      expect(player.config.velocidadPodcasts, 1.5);
      expect(find.text('1,5×'), findsOneWidget);
      expect(formatMs(3 * _hora + 62000), '3:01:02');
      expect(formatMs(62000), '1:02');
    });

    testWidgets('Pódcasts enseña lo que está a medias y los programas', (
      t,
    ) async {
      final abiertos = <String>[];
      final player = await pintar(
        t,
        (p) => SingleChildScrollView(
          child: PodcastsInicio(
            api: _Api(),
            player: p,
            onAbrir: (x) => abiertos.add(x.id),
          ),
        ),
      );
      expect(find.text('Seguir escuchando'), findsNothing);
      player.progreso!.anotar(_ep(0), 60000);
      await t.pump();
      expect(find.text('Seguir escuchando'), findsOneWidget);
      expect(find.text('Quedan 59 min'), findsOneWidget);
      await t.tap(find.text('Programa'));
      expect(abiertos, ['s']);
      player.progreso!.dispose();
    });

    testWidgets('el selector pone arriba los episodios del programa', (
      t,
    ) async {
      final matcher = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        podcasts: _Podcasts(),
        searchFn: (_, {params}) async => null,
      );
      final elegidos = <String?>[];
      final player = await pintar(
        t,
        (p) => VersionesAudio(
          player: p,
          matcher: matcher,
          cambiar: (_, c) async => elegidos.add(c?.videoId),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  VersionesAudio.de(context, _ep(0))!.mostrar(context, _ep(0)),
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      expect(find.text('Episodios de este pódcast'), findsOneWidget);
      await t.tap(find.text('Del programa 2'));
      await t.pumpAndSettle();
      expect(elegidos, ['op2']);
      expect(player.pedido, startsWith('e0 '));
      player.progreso!.dispose();
    });
  });
}

class _Api extends Fake implements SpotifyApi {
  @override
  final FichasDeEpisodios fichas = FichasDeEpisodios();
  @override
  Future<List<Podcast>> misProgramas() async => const [_programa];
  @override
  Future<ApiPage<PodcastEpisode>> podcastEpisodes(
    String showId, {
    int offset = 0,
  }) async => ApiPage(
    items: [
      for (var i = offset; i < offset + (offset == 0 ? 2 : 1); i++)
        PodcastEpisode(
          track: _ep(i),
          releaseDate: '2026-12-0${3 - i}',
          description: 'Descripción $i',
          playable: i != 2,
        ),
    ],
    hasMore: offset == 0,
    rawCount: offset == 0 ? 2 : 1,
    total: 3,
  );
}

class _Jugador extends PlayerController {
  _Jugador(super.api, super.config);
  String? pedido;
  int? salto;

  @override
  Future<void> playEpisodio(
    Track episodio, {
    String? programaUri,
    List<Track>? orden,
    bool bloqueado = false,
  }) async => pedido =
      '${episodio.id} de ${orden?.map((t) => t.id).join(',')} '
      'bloqueado=$bloqueado';

  @override
  Future<void> seek(int ms) async {
    salto = ms;
    aplicarEstadoFallback(progressMs: ms);
  }
}

class _Motor extends Fake implements PlaybackBackend, MotorDePodcasts {
  @override
  AccesoYouTube? get accesoYouTube => null;
  @override
  bool get sesionYouTubeActiva => false;
  @override
  List<Track> get upNextTracks => const [];
  @override
  int get diferenciaDuracionMs => 0;
  @override
  Future<void> fijarVelocidad(double velocidad) async {}
  @override
  void dispose() {}
}

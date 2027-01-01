import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/audio_fallback_sidecar.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/diagnostico_audio.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/local_fallback_backend.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/track_matcher.dart';

class _SidecarSpy implements AudioSidecarClient {
  final StreamController<AudioSidecarEvent> _ctrl =
      StreamController<AudioSidecarEvent>.broadcast();
  final Completer<void> arranqueIniciado = Completer<void>();
  int llamadasEnsureStarted = 0;

  @override
  Stream<AudioSidecarEvent> get events => _ctrl.stream;

  @override
  bool get isRunning => true;

  @override
  int? get pid => 1234;

  @override
  Future<bool> ensureStarted() async {
    llamadasEnsureStarted++;
    if (!arranqueIniciado.isCompleted) arranqueIniciado.complete();
    return true;
  }

  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async =>
      true;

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
  }) async =>
      true;

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> seek(int positionMs) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setVolume({required int volume, required bool muted}) async {}

  @override
  Future<void> setCrossfade(bool enabled, int durationMs) async {}

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> stop() async {}

  void dispose() => _ctrl.close();
}

Track _pista(String id) => Track(
      id: id,
      uri: 'spotify:track:$id',
      name: 'Track $id',
      artists: 'Artist $id',
      album: 'Album $id',
      artSmall: '',
      artMedium: '',
      durationMs: 180000,
      isLocal: false,
    );

void _ignorarEstado({
  Track? track,
  bool limpiarTrack = false,
  bool? isPlaying,
  int? progressMs,
  bool? shuffle,
  bool? smartShuffle,
  String? repeat,
  String? contextUri,
  bool limpiarContextUri = false,
  bool? canSkipNext,
  bool? canSkipPrevious,
  int? volume,
  List<Track>? queue,
}) {}

void main() {
  test('extraerVisitorDataDeSwJsData extrae JSON y sufijos %3D codificados', () {
    const swJson =
        ")]}'\n\n[[\"yt.sw.adr\",null,[[[\"es\",\"ES\",null,\"1.2.3.4\",null,null,null,null,null,null,null,\"\",\"\",\"Cg1234567890_abc%3D%3D\"]]]]]";
    expect(
      AudioStreamResolver.extraerVisitorDataDeSwJsData(swJson),
      'Cg1234567890_abc==',
    );

    const soloRegex = 'prefix "Cgtubkk3UWJzTjJWdyiFxprZBjIs%3D%3D" suffix';
    expect(
      AudioStreamResolver.extraerVisitorDataDeSwJsData(soloRegex),
      'Cgtubkk3UWJzTjJWdyiFxprZBjIs==',
    );
  });

  test('Una verificación explícita detiene los intentos para esa pista', () async {
    final intentos = <String>[];
    final resolver = AudioStreamResolver(
      playerPostFn: (id, cliente, _, _, _) async {
        intentos.add(cliente);
        return {
          'playabilityStatus': {
            'status': 'UNPLAYABLE',
            'reason': 'Inicia sesión para confirmar que no eres un bot',
          },
        };
      },
      ytDlpResolverFn: (_) async => fail('No se debe seguir intentando'),
    );
    addTearDown(resolver.dispose);

    await expectLater(
      resolver.resolve('pista'),
      throwsA(AccesoYouTube.verificacion),
    );
    expect(intentos, hasLength(1));
  });

  test('Un aviso de sesión sin motivo no se presenta como verificación', () async {
    final resolver = AudioStreamResolver(
      enableYtDlpFallback: false,
      playerPostFn: (_, _, _, _, _) async => {
        'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
      },
    );
    addTearDown(resolver.dispose);
    await expectLater(resolver.resolve('pista'), throwsA(AccesoYouTube.inicioSesion));
  });

  test('Una precarga no cambia el motivo de error de otra pista', () async {
    final espera = Completer<void>();
    final resolver = AudioStreamResolver(
      ytDlpResolverFn: (_) async => fail('Hay una petición explícita de acceso'),
      playerPostFn: (id, _, _, _, _) async {
        if (id == 'sinFuente') return null;
        if (id == 'actual') await espera.future;
        return {
          'playabilityStatus': {
            'status': 'LOGIN_REQUIRED',
            'reason': id == 'actual'
                ? 'Sign in to confirm your age'
                : 'Sign in to confirm you’re not a bot',
          },
        };
      },
    );
    addTearDown(resolver.dispose);

    final actual = resolver.resolve('actual');
    resolver.precache('siguiente');
    await expectLater(
      resolver.resolve('siguiente'),
      throwsA(AccesoYouTube.verificacion),
    );
    espera.complete();
    await expectLater(actual, throwsA(AccesoYouTube.inicioSesion));
    expect(
      await resolver.resolve('sinFuente', excluirClientes: const {'YTDLP'}),
      isNull,
    );
  });

  test('LocalFallbackBackend arranca el sidecar en paralelo con la resolución', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_par_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();
    final mockHttp = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(SpotifyAuth(config, cliente: mockHttp, directorio: tmp), cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (_, _, _, _, _) async => null,
    );
    addTearDown(resolver.dispose);

    final liberarResolucion = Completer<void>();
    var sidecarYaArrancoDuranteResolucion = false;
    final matcherLento = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      httpClient: mockHttp,
      searchFn: (_, {params}) async {
        await liberarResolucion.future;
        sidecarYaArrancoDuranteResolucion = sidecar.llamadasEnsureStarted > 0;
        return null;
      },
    );
    addTearDown(matcherLento.dispose);

    final errores = <String>[];
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcherLento,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: _ignorarEstado,
      onError: errores.add,
    );
    addTearDown(backend.dispose);

    final playFuture = backend.playLista(
      <String>['spotify:track:t1'],
      pistas: <Track>[_pista('t1')],
    );
    await sidecar.arranqueIniciado.future.timeout(const Duration(seconds: 2));
    liberarResolucion.complete();
    await playFuture;

    expect(sidecarYaArrancoDuranteResolucion, isTrue);
    expect(sidecar.llamadasEnsureStarted, 1);
  });

  test('LocalFallbackBackend se detiene sin saltar toda la cola ante bot check', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_bot_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();
    final mockHttp = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(SpotifyAuth(config, cliente: mockHttp, directorio: tmp), cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final cache = MatchCache(persistToDisk: false);
    for (final id in const ['t1', 't2', 't3', 't4']) {
      await cache.put(
        MatchEntry(
          spotifyTrackId: id,
          videoId: 'vid_$id',
          title: 'Track $id',
          channel: 'Artist $id',
          confidence: 90,
          verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final matcher = TrackMatcher(
      cache: cache,
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);

    var llamadasResolve = 0;
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async {
        llamadasResolve++;
        return {
          'playabilityStatus': {
            'status': 'LOGIN_REQUIRED',
            'reason': 'Sign in to confirm you’re not a bot',
          },
        };
      },
    );
    addTearDown(resolver.dispose);

    final errores = <String>[];
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: _ignorarEstado,
      onError: errores.add,
    );
    addTearDown(backend.dispose);

    await backend.playLista(
      <String>['spotify:track:t1', 'spotify:track:t2', 'spotify:track:t3', 'spotify:track:t4'],
      pistas: <Track>[_pista('t1'), _pista('t2'), _pista('t3'), _pista('t4')],
    );

    expect(llamadasResolve, 1);
    expect(errores, [AccesoYouTube.verificacion.mensaje]);
    expect(backend.accesoYouTube, AccesoYouTube.verificacion);
    expect(backend.upNextTracks.map((t) => t.id), ['t2', 't3', 't4']);

    // El motor está vivo, pero no tiene audio que reanudar. Ni un evento
    // tardío ni pulsar reproducir deben consumir la cola.
    sidecar._ctrl.add(const AudioEndedEvent('t1'));
    await Future<void>.delayed(Duration.zero);
    await backend.togglePlay();
    expect(llamadasResolve, 2);
    expect(errores, [
      AccesoYouTube.verificacion.mensaje,
      '',
      AccesoYouTube.verificacion.mensaje,
    ]);
    expect(backend.upNextTracks.map((t) => t.id), ['t2', 't3', 't4']);
    await backend.detener();
    expect(backend.accesoYouTube, isNull);
    expect(errores.last, isEmpty);
  });

  test('LocalFallbackBackend corta los saltos tras 3 pistas sin fuente seguidas', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_cap_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();
    final mockHttp = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(SpotifyAuth(config, cliente: mockHttp, directorio: tmp), cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final matcher = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (_, _, _, _, _) async => null,
    );
    addTearDown(resolver.dispose);

    final errores = <String>[];
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: _ignorarEstado,
      onError: errores.add,
    );
    addTearDown(backend.dispose);

    await backend.playLista(
      <String>['spotify:track:t1', 'spotify:track:t2', 'spotify:track:t3', 'spotify:track:t4', 'spotify:track:t5'],
      pistas: <Track>[_pista('t1'), _pista('t2'), _pista('t3'), _pista('t4'), _pista('t5')],
    );

    expect(errores.length, 3);
    expect(errores.last, 'No se pudo reproducir ninguna canción en este momento.');
  });

  test('una canción sin audio se ofrece para cambiarla y el aviso no se queda', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_falta_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();
    final mockHttp = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(SpotifyAuth(config, cliente: mockHttp, directorio: tmp), cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final matcher = TrackMatcher(
      cache: MatchCache(persistToDisk: false),
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    const version = InnertubeTrackCandidate(videoId: 'v', title: 'Otra', channel: 'Canal');
    await matcher.elegir(_pista('t2'), version);
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (_, _, _, _, _) async => {
        'streamingData': {
          'adaptiveFormats': [
            {'url': 'https://audio.test/a', 'mimeType': 'audio/mp4', 'bitrate': 128000},
          ],
        },
      },
    );
    addTearDown(resolver.dispose);
    final errores = <String>[];
    final faltan = <String?>[];
    Track? actual;
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: _ignorarEstado,
      onError: errores.add,
      onSinAudio: (t) => faltan.add(t?.id),
      onTrackStarted: (t) => actual = t,
    );
    addTearDown(backend.dispose);

    await backend.playLista(
      ['spotify:track:t1', 'spotify:track:t2'],
      pistas: [_pista('t1'), _pista('t2')],
    );
    expect(actual?.id, 't2');
    expect(faltan, ['t1']);
    expect(errores.last, isEmpty);

    await backend.cambiarVersion(_pista('t1'), version);
    expect(actual?.id, 't1');
    expect(faltan.last, isNull);
  });

  test('detecta rechazo de clave audio key 0 1 sin confundirlo con timeout', () {
    expect(
      LibrespotManager.esClaveAudioRechazada(
        '[2026-12-20T20:23:46Z ERROR librespot_core::audio_key] error audio key 0 1',
      ),
      isTrue,
    );
    expect(
      LibrespotManager.esClaveAudioRechazada(
        '[2026-12-20T20:23:46Z WARN  librespot_playback::player] Unable to load key, continuing without decryption: Service unavailable { audio key error }',
      ),
      isTrue,
    );
    expect(
      LibrespotManager.esClaveAudioRechazada(
        '[ERROR librespot_playback::player] Unable to play <Waiting For Love>: no audio key (Service unavailable { audio key error }) and the file is encrypted',
      ),
      isTrue,
    );
    expect(
      LibrespotManager.esClaveAudioRechazada(
        '[ERROR librespot_core::audio_key] Audio key response timeout',
      ),
      isFalse,
    );

    const rechazo = '[ERROR librespot_core::audio_key] error audio key 0 1';
    expect(LibrespotManager.esErrorSinPremium(rechazo), isFalse);
    expect(esFalloDeAudio(rechazo), isFalse);

    final consejos = recomendacionesAudio(
      const DatosDiagnosticoAudio(
        sistema: 'windows 10',
        nucleos: 4,
        bitrate: 320,
        modoRendimiento: false,
        estadoLibrespot: LibrespotStatus.running,
        log: [
          '[ERROR librespot_core::audio_key] error audio key 0 1',
        ],
      ),
    );
    expect(
      consejos.any((c) => c.contains('clave de descifrado directo')),
      isTrue,
    );
  });

  test('al quedarse sin salida deja de figurar como sonando', () {
    final config = AppConfig();
    final http204 = MockClient((_) async => http.Response('', 204));
    final tmp = Directory.systemTemp.createTempSync('neofy_salida_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final player = PlayerController(
      SpotifyApi(
        SpotifyAuth(config, cliente: http204, directorio: tmp),
        cliente: http204,
      ),
      config,
    );
    addTearDown(player.dispose);
    player.state = player.state.copyWith(isPlaying: true, progressMs: 5000);
    player.marcarPausadoSinSalida();
    expect(player.state.isPlaying, isFalse);
  });

  group('pistas seguidas sin clave de audio', () {
    const rechazo = '[ERROR librespot_core::audio_key] error audio key 0 1';
    const salto =
        '[ERROR librespot_playback::player] Skipping to next track, unable to load track <SpotifyUri("spotify:track:x")>: ()';
    const cargada = '[INFO  librespot_playback::player] <Tema> (180000 ms) loaded';

    (LibrespotManager, List<int>) crear() {
      final avisos = <int>[];
      final motor = LibrespotManager(AppConfig())
        ..onClavesRechazadas = () => avisos.add(1);
      return (motor, avisos);
    }

    test('tres rechazos seguidos avisan una vez', () {
      final (motor, avisos) = crear();
      for (var i = 0; i < 2; i++) {
        motor
          ..procesarLineaDeLog(rechazo)
          ..procesarLineaDeLog(salto);
      }
      expect(avisos, isEmpty);
      motor
        ..procesarLineaDeLog(rechazo)
        ..procesarLineaDeLog(salto);
      expect(avisos, hasLength(1));
    });

    test('una pista que carga entre medias reinicia la cuenta', () {
      final (motor, avisos) = crear();
      for (final linea in [
        rechazo, salto, rechazo, salto, cargada, rechazo, salto, rechazo, salto,
      ]) {
        motor.procesarLineaDeLog(linea);
      }
      expect(avisos, isEmpty);
    });

    test('la precarga rechazada y otros fallos no cuentan', () {
      final (motor, avisos) = crear();
      for (var i = 0; i < 5; i++) {
        motor.procesarLineaDeLog(rechazo);
      }
      for (var i = 0; i < 5; i++) {
        motor.procesarLineaDeLog(cargada);
        motor.procesarLineaDeLog(salto);
      }
      expect(avisos, isEmpty);
    });
  });

  test('playContext arranca tras la primera página e hidrata el resto en segundo plano', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_fast_ctx_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();

    var paginasPedidas = 0;
    final liberarPagina2 = Completer<void>();
    final bloquearPrimera = Completer<void>();
    final mockHttp = MockClient((req) async {
      if (req.url.path.endsWith('/api/token')) {
        return http.Response(
          '{"access_token":"tok","expires_in":3600,"scope":"playlist-read-private"}',
          200,
        );
      }
      if (req.url.path.endsWith('/playlists/pl1/items')) {
        paginasPedidas++;
        final off = int.tryParse(req.url.queryParameters['offset'] ?? '0') ?? 0;
        if (off == 0 && paginasPedidas > 2) await bloquearPrimera.future;
        if (off > 0) {
          await liberarPagina2.future;
        }
        return http.Response(
          '{"total":200,"next":${off == 0 ? '"https://api.spotify.com/v1/playlists/pl1/items?offset=100"' : 'null'},"items":['
          '${List.generate(100, (i) => '{"track":{"id":"t_${off + i}","uri":"spotify:track:t_${off + i}","name":"Song ${off + i}","duration_ms":180000,"artists":[{"name":"Art"}],"album":{"name":"Alb","images":[]}}}').join(',')}'
          ']}',
          200,
          headers: const {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200);
    });

    final auth = SpotifyAuth(config, cliente: mockHttp, directorio: tmp);
    await File('${tmp.path}/tokens.json').writeAsString(
      '{"mode":"pkce","refresh_token":"rt","scope":"playlist-read-private"}',
    );
    await auth.loadStored();
    final api = SpotifyApi(auth, cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final cache = MatchCache(persistToDisk: false);
    await cache.put(
      MatchEntry(
        spotifyTrackId: 't_0',
        videoId: 'vid_0',
        title: 'Song 0',
        channel: 'Art',
        confidence: 95,
        verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final matcher = TrackMatcher(
      cache: cache,
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async => {
        'streamingData': {
          'expiresInSeconds': '21600',
          'adaptiveFormats': [
            {
              'url': 'https://audio.test/$videoId.m4a',
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 128000,
              'approxDurationMs': '180000',
            },
          ],
        },
      },
    );
    addTearDown(resolver.dispose);

    Track? ultimaPista;
    bool? ultimoIsPlaying;
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: ({
        Track? track,
        bool limpiarTrack = false,
        bool? isPlaying,
        int? progressMs,
        bool? shuffle,
        bool? smartShuffle,
        String? repeat,
        String? contextUri,
        bool limpiarContextUri = false,
        bool? canSkipNext,
        bool? canSkipPrevious,
        int? volume,
        List<Track>? queue,
      }) {
        if (track != null) ultimaPista = track;
        if (isPlaying != null) ultimoIsPlaying = isPlaying;
      },
      onError: (_) {},
    );
    addTearDown(backend.dispose);

    // La segunda página está bloqueada en `liberarPagina2`, pero `playContext`
    // debe completar e iniciar `t_0` inmediatamente con solo la primera página.
    await backend
        .playContext('spotify:playlist:pl1', offset: 0, offsetUri: 'spotify:track:t_0')
        .timeout(const Duration(seconds: 2));

    expect(ultimaPista?.id, 't_0');
    expect(ultimoIsPlaying, isTrue);
    expect(backend.upNextTracks.length, 99);

    liberarPagina2.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(paginasPedidas, 2);
    expect(backend.upNextTracks.length, 199);

    // La pista está en pantalla. Incluso con la primera página bloqueada,
    // debe sonar al pulsarla, sin esperar una nueva lectura de la lista.
    try {
      await backend
          .playContext('spotify:playlist:pl1', offsetUri: 'spotify:track:t_0')
          .timeout(const Duration(seconds: 2));
      expect(paginasPedidas, 3);
      expect(ultimaPista?.id, 't_0');
      expect(ultimoIsPlaying, isTrue);
    } finally {
      bloquearPrimera.complete();
    }
  });

  test('activarModoFallback tras caducar Premium conserva la pista y evita doble disparo', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_key_fb_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig();
    final mockHttp = MockClient((req) async {
      if (req.url.path.endsWith('/api/token')) {
        return http.Response(
          '{"access_token":"tok","expires_in":3600,"scope":"user-modify-playback-state user-read-playback-state playlist-read-private"}',
          200,
        );
      }
      if (req.url.path.endsWith('/me/player/play')) {
        return http.Response('', 204);
      }
      if (req.url.path.endsWith('/me/player/devices')) {
        return http.Response(
          '{"devices":[{"id":"dev1","name":"NeoFy","is_active":true,"volume_percent":60}]}',
          200,
        );
      }
      if (req.url.path.endsWith('/playlists/pl_key/items')) {
        return http.Response(
          '{"total":2,"next":null,"items":['
          '{"track":{"id":"wfl","uri":"spotify:track:wfl","name":"Waiting For Love","duration_ms":230000,"artists":[{"name":"Avicii"}],"album":{"name":"Stories","images":[]}}},'
          '{"track":{"id":"hap","uri":"spotify:track:hap","name":"Happier","duration_ms":214000,"artists":[{"name":"Marshmello"}],"album":{"name":"Happier","images":[]}}}'
          ']}',
          200,
          headers: const {'content-type': 'application/json'},
        );
      }
      return http.Response('', 204);
    });

    final auth = SpotifyAuth(config, cliente: mockHttp, directorio: tmp);
    await File('${tmp.path}/tokens.json').writeAsString(
      '{"mode":"pkce","refresh_token":"rt","scope":"user-modify-playback-state user-read-playback-state playlist-read-private"}',
    );
    await auth.loadStored();
    final api = SpotifyApi(auth, cliente: mockHttp);
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);
    final cache = MatchCache(persistToDisk: false);
    await cache.put(
      MatchEntry(
        spotifyTrackId: 'wfl',
        videoId: 'vid_wfl',
        title: 'Waiting For Love',
        channel: 'Avicii',
        confidence: 95,
        verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final matcher = TrackMatcher(
      cache: cache,
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async => {
        'streamingData': {
          'expiresInSeconds': '21600',
          'adaptiveFormats': [
            {
              'url': 'https://audio.test/$videoId.m4a',
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 128000,
              'approxDurationMs': '230000',
            },
          ],
        },
      },
    );
    addTearDown(resolver.dispose);

    late PlayerController player;
    var entradasFallback = 0;
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: sidecar,
      onEstado: ({
        Track? track,
        bool limpiarTrack = false,
        bool? isPlaying,
        int? progressMs,
        bool? shuffle,
        bool? smartShuffle,
        String? repeat,
        String? contextUri,
        bool limpiarContextUri = false,
        bool? canSkipNext,
        bool? canSkipPrevious,
        int? volume,
        List<Track>? queue,
      }) => player.aplicarEstadoFallback(
        track: track,
        limpiarTrack: limpiarTrack,
        isPlaying: isPlaying,
        progressMs: progressMs,
        shuffle: shuffle,
        smartShuffle: smartShuffle,
        repeat: repeat,
        contextUri: contextUri,
        limpiarContextUri: limpiarContextUri,
        canSkipNext: canSkipNext,
        canSkipPrevious: canSkipPrevious,
        volume: volume,
        queue: queue,
      ),
      onError: (_) {},
    );
    player = PlayerController(
      api,
      config,
      fallbackBackend: backend,
      onEntrarModoFallback: () => entradasFallback++,
    );
    addTearDown(player.dispose);
    player.ourDeviceId = 'dev1';

    // La fila pulsada y la fuente de la caché representan la misma grabación.
    final pistaClick = _pista('wfl').copyWith(
      name: 'Waiting For Love', artists: 'Avicii', durationMs: 230000,
    );
    await player.playContext(
      'spotify:playlist:pl_key',
      offset: 0,
      offsetUri: pistaClick.uri,
      pista: pistaClick,
    );

    // Dos avisos de cuenta Free antes del primer sondeo.
    await Future.wait([
      player.activarModoFallback(motivo: 'Premium requerido', autoPlay: true),
      player.activarModoFallback(motivo: 'Premium requerido', autoPlay: true),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(entradasFallback, 1);
    expect(player.enModoFallback, isTrue);
    expect(player.state.track?.id, 'wfl');
    expect(player.state.isPlaying, isTrue);
    expect(player.colaFallback.map((t) => t.id), contains('hap'));
  });

  test('AudioStreamResolver recuerda el cliente que funciona y enfría los que fallan en Innertube', () async {
    var ahora = DateTime(2026, 12, 23, 19, 0);
    final intentos = <String>[];
    final resolver = AudioStreamResolver(
      clock: () => ahora,
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async {
        intentos.add('$videoId:$clientName');
        if (clientName == 'ANDROID_VR') {
          return {'playabilityStatus': {'status': 'UNPLAYABLE'}};
        }
        return {
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'expiresInSeconds': '21600',
            'adaptiveFormats': [
              {
                'url': 'https://cdn.test/$clientName/$videoId.m4a',
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'bitrate': 128000,
              },
            ],
          },
        };
      },
    );
    addTearDown(resolver.dispose);

    // Primera pista: ANDROID_VR falla y cae a VISIONOS.
    final s1 = await resolver.resolve('v1');
    expect(s1?.clientName, 'VISIONOS');
    expect(intentos, ['v1:ANDROID_VR', 'v1:VISIONOS']);

    // Segunda pista: va directo a VISIONOS sin perder tiempo en ANDROID_VR.
    intentos.clear();
    final s2 = await resolver.resolve('v2');
    expect(s2?.clientName, 'VISIONOS');
    expect(intentos, ['v2:VISIONOS']);

    // Si VISIONOS falla después y ANDROID_VR vuelve a fallar una 2ª vez, entra en enfriamiento.
    ahora = ahora.add(const Duration(seconds: 1));
    resolver.reportarErrorHttp403('VISIONOS', videoId: 'v2');
    intentos.clear();
    final s3 = await resolver.resolve(
      'v3',
      excluirClientes: const {'VISIONOS'},
    );
    expect(s3?.clientName, 'ANDROID');
    expect(intentos, ['v3:ANDROID_VR', 'v3:ANDROID']);

    // Cuarta pista sin excluir VISIONOS: ANDROID va primero por preferido y
    // ANDROID_VR está en enfriamiento Innertube (no se reintenta primero).
    intentos.clear();
    final s4 = await resolver.resolve('v4');
    expect(s4?.clientName, 'ANDROID');
    expect(intentos, ['v4:ANDROID']);
  });

  test('Anterior, tras una canción de la cola, vuelve a la de la lista', () async {
    final m = await _motorDePrueba(const ['t1', 't2', 't3']);
    await m.backend.next();
    await m.backend.addToQueue('spotify:track:cola', pista: _pista('cola'));
    await m.backend.next();
    await m.backend.previous();
    await _unMomento();
    expect(m.sidecar.puestas, ['t1', 't2', 'cola', 't2']);
    await m.backend.previous();
    await _unMomento();
    expect(m.sidecar.puestas.last, 't1');
  });

  test('Al acabar la lista, reproducir vuelve a poner la canción', () async {
    final m = await _motorDePrueba(const ['t1']);
    m.sidecar.emitir(const AudioEndedEvent('t1'));
    await _unMomento();
    expect(m.sidecar.puestas, ['t1']);
    await m.backend.togglePlay();
    await _unMomento();
    expect(m.sidecar.puestas, ['t1', 't1']);
  });

  test('El temporizador para al final aunque se repita la canción', () async {
    final m = await _motorDePrueba(const ['t1', 't2']);
    // Apagado, lista y canción.
    await m.backend.cycleRepeat();
    await m.backend.cycleRepeat();
    m.backend.pararAlAcabar = true;
    m.sidecar.emitir(const AudioEndedEvent('t1'));
    await _unMomento();
    expect(m.sidecar.puestas, ['t1']);
    expect(m.backend.pararAlAcabar, isFalse);
  });

  test('LocalFallbackBackend precarga las 2 siguientes pistas y preabre la próxima al final sin crossfade', () async {
    final tmp = Directory.systemTemp.createTempSync('neofy_preopen_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final config = AppConfig(modoTransicion: ModoTransicion.desactivado);
    final mockHttp = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(
      SpotifyAuth(config, cliente: mockHttp, directorio: tmp),
      cliente: mockHttp,
    );
    final sidecar = _SidecarSpy();
    addTearDown(sidecar.dispose);

    final preparados = <String>[];
    final spyPreparacion = _SidecarConPreparacion(preparados);
    addTearDown(spyPreparacion.dispose);

    final cache = MatchCache(persistToDisk: false);
    for (final id in const ['t1', 't2', 't3']) {
      await cache.put(
        MatchEntry(
          spotifyTrackId: id,
          videoId: 'vid_$id',
          title: 'Track $id',
          channel: 'Artist $id',
          confidence: 95,
          verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final matcher = TrackMatcher(
      cache: cache,
      httpClient: mockHttp,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    final resueltos = <String>[];
    final resolver = AudioStreamResolver(
      httpClient: mockHttp,
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async {
        resueltos.add(videoId);
        return {
          'streamingData': {
            'expiresInSeconds': '21600',
            'adaptiveFormats': [
              {
                'url': 'https://audio.test/$videoId.m4a',
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'bitrate': 128000,
                'approxDurationMs': '180000',
              },
            ],
          },
        };
      },
    );
    addTearDown(resolver.dispose);

    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: spyPreparacion,
      onEstado: _ignorarEstado,
      onError: (_) {},
    );
    addTearDown(backend.dispose);

    await backend.playLista(
      const ['spotify:track:t1', 'spotify:track:t2', 'spotify:track:t3'],
      pistas: [_pista('t1'), _pista('t2'), _pista('t3')],
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));

    // Tanto la siguiente (t2) como la subsiguiente (t3) quedan precacheadas.
    expect(resueltos, containsAll(['vid_t1', 'vid_t2', 'vid_t3']));
    expect(preparados, isEmpty);

    // Al acercarse al final de t1 sin crossfade, preabre t2 en el sidecar.
    spyPreparacion.emitir(
      const AudioStateEvent(
        status: 'playing',
        trackId: 't1',
        positionMs: 168000,
        durationMs: 180000,
        crossfadeActive: false,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(preparados, ['t2']);
  });
}

/// Motor Free con canciones inventadas: solo interesa a cuál se pasa.
Future<({LocalFallbackBackend backend, _SidecarQueApunta sidecar})>
_motorDePrueba(List<String> ids) async {
  final tmp = Directory.systemTemp.createTempSync('neofy_motor_');
  addTearDown(() => tmp.deleteSync(recursive: true));
  final config = AppConfig(modoTransicion: ModoTransicion.desactivado);
  final mockHttp = MockClient((_) async => http.Response('{}', 200));
  final api = SpotifyApi(
    SpotifyAuth(config, cliente: mockHttp, directorio: tmp),
    cliente: mockHttp,
  );
  final cache = MatchCache(persistToDisk: false);
  for (final id in [...ids, 'cola']) {
    await cache.put(
      MatchEntry(
        spotifyTrackId: id,
        videoId: 'vid_$id',
        title: 'Track $id',
        channel: 'Artist $id',
        confidence: 95,
        verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
  final matcher = TrackMatcher(
    cache: cache,
    httpClient: mockHttp,
    searchFn: (_, {params}) async => null,
  );
  addTearDown(matcher.dispose);
  final resolver = AudioStreamResolver(
    httpClient: mockHttp,
    enableYtDlpFallback: false,
    playerPostFn: (videoId, clientName, body, headers, timeout) async => {
      'streamingData': {
        'expiresInSeconds': '21600',
        'adaptiveFormats': [
          {
            'url': 'https://audio.test/$videoId.m4a',
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'bitrate': 128000,
            'approxDurationMs': '180000',
          },
        ],
      },
    },
  );
  addTearDown(resolver.dispose);
  final sidecar = _SidecarQueApunta();
  addTearDown(sidecar.dispose);
  final backend = LocalFallbackBackend(
    api: api,
    config: config,
    catalog: api.catalog,
    matcher: matcher,
    streamResolver: resolver,
    sidecar: sidecar,
    onEstado: _ignorarEstado,
    onError: (_) {},
  );
  addTearDown(backend.dispose);
  await backend.playLista(
    [for (final id in ids) 'spotify:track:$id'],
    pistas: [for (final id in ids) _pista(id)],
  );
  await _unMomento();
  return (backend: backend, sidecar: sidecar);
}

Future<void> _unMomento() =>
    Future<void>.delayed(const Duration(milliseconds: 30));

class _SidecarQueApunta extends _SidecarSpy {
  final List<String> puestas = [];

  void emitir(AudioSidecarEvent ev) => _ctrl.add(ev);

  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async {
    puestas.add(trackId);
    return true;
  }
}

class _SidecarConPreparacion extends _SidecarSpy {
  _SidecarConPreparacion(this.preparados);

  final List<String> preparados;

  void emitir(AudioSidecarEvent ev) => _ctrl.add(ev);

  @override
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  }) async {
    preparados.add(trackId);
    return true;
  }
}

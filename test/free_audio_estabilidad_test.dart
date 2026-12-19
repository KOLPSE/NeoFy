import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/audio_fallback_sidecar.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/local_fallback_backend.dart';
import 'package:neofy/core/models.dart';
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

  test('AudioStreamResolver marca ultimoBloqueoBot ante LOGIN_REQUIRED y bot check', () async {
    final resolver = AudioStreamResolver(
      enableYtDlpFallback: false,
      playerPostFn: (videoId, clientName, body, headers, timeout) async {
        if (clientName == 'VISIONOS') {
          return {
            'playabilityStatus': {
              'status': 'UNPLAYABLE',
              'reason': 'Inicia sesión para confirmar que no eres un bot',
            },
          };
        }
        return {
          'playabilityStatus': {
            'status': 'LOGIN_REQUIRED',
            'reason': 'Sign in to confirm you’re not a bot',
          },
        };
      },
    );
    addTearDown(resolver.dispose);

    final stream = await resolver.resolve('J7p4bzqLvCw');
    expect(stream, isNull);
    expect(resolver.ultimoBloqueoBot, isTrue);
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

    expect(llamadasResolve, 3);
    expect(errores.length, 1);
    expect(errores.first, contains('bot'));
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
}

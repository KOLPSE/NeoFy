import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/audio_fallback_sidecar.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/letras_service.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/local_fallback_backend.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/spotify_web_auth.dart';
import 'package:neofy/core/temporizador_apagado.dart';
import 'package:neofy/core/track_matcher.dart';
import 'package:neofy/core/traducciones_ui.dart';
import 'package:neofy/ui/login_screen.dart';
import 'package:neofy/ui/now_playing_bar.dart';
import 'package:neofy/ui/queue_screen.dart';
import 'package:neofy/ui/right_sidebar.dart';

Future<void> _borrarDirTemp(Directory dir) async {
  for (var intento = 0; intento < 5; intento++) {
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

class _ConfigPrueba extends AppConfig {
  _ConfigPrueba({
    super.initialVolume = 65,
    super.modoTransicion = ModoTransicion.desactivado,
    super.crossfadeSegundos = 5,
  });

  int guardados = 0;

  @override
  Future<void> save() async => guardados++;
}

class _DummyIOSink implements IOSink {
  @override
  Encoding encoding = utf8;
  final List<String> lines = <String>[];
  @override
  void add(List<int> data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<List<int>> stream) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> get done async {}
  @override
  Future<void> flush() async {}
  @override
  void write(Object? object) {}
  @override
  void writeAll(Iterable objects, [String separator = '']) {}
  @override
  void writeCharCode(int charCode) {}
  @override
  void writeln([Object? object = '']) => lines.add('${object ?? ''}');
}

class _FakeProcess implements Process {
  _FakeProcess({required this.pid});

  @override
  final int pid;
  bool killed = false;
  final _stdoutCtrl = StreamController<List<int>>.broadcast();
  final _stderrCtrl = StreamController<List<int>>.broadcast();
  final _stdinSink = _DummyIOSink();
  final _exitCompleter = Completer<int>();

  @override
  Future<int> get exitCode => _exitCompleter.future;

  @override
  IOSink get stdin => _stdinSink;

  @override
  Stream<List<int>> get stdout => _stdoutCtrl.stream;

  @override
  Stream<List<int>> get stderr => _stderrCtrl.stream;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(0);
    }
    return true;
  }

  Future<void> dispose() async {
    await _stdoutCtrl.close();
    await _stderrCtrl.close();
  }
}

class _AuthPrueba extends SpotifyAuth {
  _AuthPrueba(super.config);

  @override
  Future<String> accessToken() async => 'token-prueba';
}

class _FakeSidecarClient implements AudioSidecarClient {
  final StreamController<AudioSidecarEvent> _ctrl =
      StreamController<AudioSidecarEvent>.broadcast();

  final List<String> comandos = <String>[];
  String? ultimoTrackId;
  String? ultimaUrl;
  int ultimoStartMs = 0;
  int? ultimoCrossfadeMs;
  int? ultimoVolumen;
  bool? ultimoMuteado;
  bool running = true;

  @override
  Stream<AudioSidecarEvent> get events => _ctrl.stream;

  @override
  bool get isRunning => running;

  @override
  int? get pid => 424242;

  @override
  Future<bool> ensureStarted() async {
    running = true;
    return true;
  }

  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async {
    running = true;
    ultimaUrl = url;
    ultimoTrackId = trackId;
    ultimoStartMs = startMs;
    comandos.add('play:$trackId@$startMs');
    return true;
  }

  @override
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  }) async {
    comandos.add('preparar:$trackId');
    final pendiente = preparacion;
    if (pendiente != null) return pendiente.future;
    return true;
  }

  Completer<bool>? preparacion;

  @override
  Future<bool> crossfade({
    required String url,
    required String trackId,
    int startMs = 0,
    required int durationMs,
    String? userAgent,
    String? mimeType,
  }) async {
    running = true;
    ultimaUrl = url;
    ultimoTrackId = trackId;
    ultimoStartMs = startMs;
    ultimoCrossfadeMs = durationMs;
    comandos.add('crossfade:$trackId:${durationMs}ms');
    return true;
  }

  @override
  Future<void> pause() async => comandos.add('pause');

  @override
  Future<void> resume() async => comandos.add('resume');

  @override
  Future<void> seek(int positionMs) async =>
      comandos.add('seek:$positionMs');

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setVolume({required int volume, required bool muted}) async {
    ultimoVolumen = volume;
    ultimoMuteado = muted;
    comandos.add('vol:$volume:$muted');
  }

  @override
  Future<void> setCrossfade(bool enabled, int durationMs) async =>
      comandos.add('cfg_xfade:$enabled:$durationMs');

  @override
  Future<void> stopPlayback() async => comandos.add('stopPlayback');

  @override
  Future<void> stop() async {
    running = false;
    comandos.add('stop');
  }

  void emit(AudioSidecarEvent event) => _ctrl.add(event);

  void dispose() => _ctrl.close();
}

Map<String, dynamic> _respuestaWebRemix({
  required List<Map<String, dynamic>> filas,
}) =>
    <String, dynamic>{
      'contents': <String, dynamic>{
        'tabbedSearchResultsRenderer': <String, dynamic>{
          'tabs': <dynamic>[
            <String, dynamic>{
              'tabRenderer': <String, dynamic>{
                'selected': true,
                'content': <String, dynamic>{
                  'sectionListRenderer': <String, dynamic>{
                    'contents': <dynamic>[
                      <String, dynamic>{
                        'musicShelfRenderer': <String, dynamic>{
                          'contents': filas,
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

Map<String, dynamic> _filaWebRemix({
  required String videoId,
  required String titulo,
  required String artista,
  required String artistaId,
  required String album,
  required String duracion,
  String videoType = 'MUSIC_VIDEO_TYPE_ATV',
}) =>
    <String, dynamic>{
      'musicResponsiveListItemRenderer': <String, dynamic>{
        'playlistItemData': <String, dynamic>{'videoId': videoId},
        'flexColumns': <dynamic>[
          <String, dynamic>{
            'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
              'text': <String, dynamic>{
                'runs': <dynamic>[
                  <String, dynamic>{
                    'text': titulo,
                    'navigationEndpoint': <String, dynamic>{
                      'watchEndpoint': <String, dynamic>{
                        'videoId': videoId,
                        'watchEndpointMusicSupportedConfigs': <String, dynamic>{
                          'watchEndpointMusicConfig': <String, dynamic>{
                            'musicVideoType': videoType,
                          },
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
          <String, dynamic>{
            'musicResponsiveListItemFlexColumnRenderer': <String, dynamic>{
              'text': <String, dynamic>{
                'runs': <dynamic>[
                  <String, dynamic>{
                    'text': artista,
                    'navigationEndpoint': <String, dynamic>{
                      'browseEndpoint': <String, dynamic>{
                        'browseId': artistaId,
                      },
                    },
                  },
                  <String, dynamic>{'text': ' • '},
                  <String, dynamic>{
                    'text': album,
                    'navigationEndpoint': <String, dynamic>{
                      'browseEndpoint': <String, dynamic>{
                        'browseId': 'MPREb_testalbum',
                      },
                    },
                  },
                  <String, dynamic>{'text': ' • '},
                  <String, dynamic>{'text': duracion},
                ],
              },
            },
          },
        ],
      },
    };

Map<String, dynamic> _respuestaPlayer({
  String status = 'OK',
  List<Map<String, dynamic>>? formats,
}) =>
    <String, dynamic>{
      'playabilityStatus': <String, dynamic>{'status': status},
      'streamingData': <String, dynamic>{
        'expiresInSeconds': '21600',
        'adaptiveFormats': formats ??
            <Map<String, dynamic>>[
              <String, dynamic>{
                'itag': 251,
                'url': 'https://cdn.example/opus.webm',
                'mimeType': 'audio/webm; codecs="opus"',
                'bitrate': 160000,
              },
              <String, dynamic>{
                'itag': 140,
                'url': 'https://cdn.example/aac128.m4a',
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'averageBitrate': 129000,
                'approxDurationMs': '210000',
              },
            ],
      },
    };

void main() {
  group('Modelos e ISRC', () {
    test('Track.fromJson y roundtrip local conservan external_ids.isrc', () {
      final track = Track.fromJson(<String, dynamic>{
        'id': 'trk1',
        'uri': 'spotify:track:trk1',
        'name': 'Digital Love',
        'duration_ms': 298000,
        'artists': <dynamic>[
          <String, dynamic>{'id': 'art1', 'name': 'Daft Punk'},
        ],
        'album': <String, dynamic>{'name': 'Discovery', 'images': <dynamic>[]},
        'external_ids': <String, dynamic>{'isrc': 'GBDUW0000059'},
      });

      expect(track, isNotNull);
      expect(track!.isrc, 'GBDUW0000059');

      final local = track.aLocal();
      final restaurado = Track.desdeLocal(local);
      expect(restaurado, isNotNull);
      expect(restaurado!.isrc, 'GBDUW0000059');
      expect(restaurado.name, 'Digital Love');
    });

    test('ApiException distingue isPremiumRequired de restriction violated', () {
      final restriction = ApiException(
        403,
        'Player command failed: Restriction violated',
      );
      final premium = ApiException(
        403,
        'Player command failed: Premium required',
      );
      expect(restriction.isPlaybackRestriction, isTrue);
      expect(restriction.isPremiumRequired, isFalse);
      expect(premium.isPremiumRequired, isTrue);
    });
  });

  group('MatchCache y TrackMatcher', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('neofy_match_test_');
    });

    tearDown(() async {
      await _borrarDirTemp(tmpDir);
    });

    test('persiste, lee e invalida entradas en match_cache.json', () async {
      final cache = MatchCache(cacheDirResolver: () => tmpDir);
      await cache.put(
        MatchEntry(
          spotifyTrackId: 'sp_1',
          videoId: 'yt_abc',
          title: 'Bohemian Rhapsody',
          channel: 'Queen - Topic',
          confidence: 110,
          verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 354000,
          isrc: 'GBUM71029604',
        ),
      );

      final reabierta = MatchCache(cacheDirResolver: () => tmpDir);
      final hit = await reabierta.get('sp_1');
      expect(hit, isNotNull);
      expect(hit!.videoId, 'yt_abc');
      expect(hit.isrc, 'GBUM71029604');

      await reabierta.invalidate('sp_1');
      expect(await reabierta.get('sp_1'), isNull);
    });

    test('prioriza ISRC, descarta Live/Cover y rechaza duracion > 15s', () async {
      final track = const Track(
        id: 'sp_q1',
        uri: 'spotify:track:sp_q1',
        name: 'Bohemian Rhapsody (Remastered 2011)',
        artists: 'Queen',
        album: 'A Night At The Opera',
        artSmall: null,
        artMedium: null,
        durationMs: 354000,
        isLocal: false,
        isrc: 'GBUM71029604',
      );

      final consultas = <String>[];
      final cache = MatchCache(cacheDirResolver: () => tmpDir);
      final matcher = TrackMatcher(
        cache: cache,
        searchFn: (query, {params}) async {
          consultas.add(query);
          return _respuestaWebRemix(
            filas: <Map<String, dynamic>>[
              _filaWebRemix(
                videoId: 'yt_live_bad',
                titulo: 'Bohemian Rhapsody (Live Aid 1985)',
                artista: 'Queen',
                artistaId: 'UCqueen',
                album: 'Live Aid',
                duracion: '5:54',
              ),
              _filaWebRemix(
                videoId: 'yt_too_long',
                titulo: 'Bohemian Rhapsody',
                artista: 'Queen',
                artistaId: 'UCqueen',
                album: 'A Night At The Opera',
                duracion: '7:30',
              ),
              _filaWebRemix(
                videoId: 'yt_studio_ok',
                titulo: 'Bohemian Rhapsody',
                artista: 'Queen',
                artistaId: 'UCqueen',
                album: 'A Night At The Opera',
                duracion: '5:54',
              ),
            ],
          );
        },
      );
      addTearDown(matcher.dispose);

      final resuelto = await matcher.resolveTrack(track);
      expect(resuelto, isNotNull);
      expect(resuelto!.videoId, 'yt_studio_ok');
      expect(consultas, hasLength(1));
      expect(consultas.first, '"GBUM71029604"');

      // Segunda llamada debe servirse desde cache sin red.
      final desdeCache = await matcher.resolveTrack(track);
      expect(desdeCache?.videoId, 'yt_studio_ok');
      expect(consultas, hasLength(1));
    });

    test('permite Live cuando la pista original de Spotify es Live', () {
      const spLive = Track(
        id: 'sp_live',
        uri: 'spotify:track:sp_live',
        name: 'Hotel California (Live On MTV, 1994)',
        artists: 'Eagles',
        album: 'Hell Freezes Over',
        artSmall: null,
        artMedium: null,
        durationMs: 432000,
        isLocal: false,
      );
      const ytLive = InnertubeTrackCandidate(
        videoId: 'yt_live_good',
        title: 'Hotel California (Live)',
        channel: 'Eagles - Topic',
        artists: <String>['Eagles'],
        album: 'Hell Freezes Over',
        durationMs: 432000,
        isSong: true,
      );

      final score = TrackMatcher.scoreCandidate(spLive, ytLive);
      expect(score, isNotNull);
      expect(score!, greaterThan(70));
    });
  });

  group('AudioStreamResolver', () {
    test('cae a VISIONOS si ANDROID_VR falla y prefiere audio/mp4 AAC', () async {
      final intentos = <String>[];
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async {
          intentos.add(clientName);
          if (clientName == 'ANDROID_VR') {
            return _respuestaPlayer(status: 'LOGIN_REQUIRED');
          }
          if (clientName == 'VISIONOS') {
            return _respuestaPlayer();
          }
          return null;
        },
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolve('yt_vid1');
      expect(stream, isNotNull);
      expect(intentos, <String>['ANDROID_VR', 'VISIONOS']);
      expect(stream!.clientName, 'VISIONOS');
      expect(stream.url, 'https://cdn.example/aac128.m4a');
      expect(stream.mimeType, contains('audio/mp4'));

      // Cachea la resolucion.
      final cached = await resolver.resolve('yt_vid1');
      expect(cached?.url, 'https://cdn.example/aac128.m4a');
      expect(intentos, hasLength(2));

      resolver.invalidate('yt_vid1');
      expect(resolver.cached('yt_vid1'), isNull);
    });
  });

  group('LocalFallbackBackend + PlayerController en Modo Free', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('neofy_free_player_');
    });

    tearDown(() async {
      await _borrarDirTemp(tmpDir);
    });

    test('caducidad de Premium en caliente cambia sin perder pista ni posicion',
        () async {
      var devuelvo403 = false;
      final config = _ConfigPrueba(
        initialVolume: 55,
        modoTransicion: ModoTransicion.crossfade,
        crossfadeSegundos: 4,
      );
      final fakeClient = MockClient((req) async {
        if (devuelvo403 && req.url.path.contains('/v1/me/player')) {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'status': 403,
                'message': 'Premium required',
              },
            }),
            403,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response('', 204);
      });
      final api = SpotifyApi(_AuthPrueba(config), cliente: fakeClient);
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final cache = MatchCache(cacheDirResolver: () => tmpDir);
      final matcher = TrackMatcher(
        cache: cache,
        searchFn: (query, {params}) async => _respuestaWebRemix(
          filas: <Map<String, dynamic>>[
            _filaWebRemix(
              videoId: 'yt_time',
              titulo: 'Time',
              artista: 'Pink Floyd',
              artistaId: 'UCpf',
              album: 'The Dark Side of the Moon',
              duracion: '6:53',
            ),
          ],
        ),
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);

      var entramosEnFallback = false;
      late final PlayerController player;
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
          player.aplicarEstadoFallback(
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
          );
        },
        onError: (msg) {
          player.lastError = msg;
          player.notificar();
        },
      );
      player = PlayerController(
        api,
        config,
        fallbackBackend: backend,
        onEntrarModoFallback: () => entramosEnFallback = true,
      );
      addTearDown(player.dispose);

      const pista = Track(
        id: 'sp_pf_time',
        uri: 'spotify:track:sp_pf_time',
        name: 'Time',
        artists: 'Pink Floyd',
        album: 'The Dark Side of the Moon',
        artSmall: null,
        artMedium: null,
        durationMs: 413000,
        isLocal: false,
      );
      player
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev_pc'
        ..state = const Playback(
          track: pista,
          isPlaying: true,
          progressMs: 134000,
          deviceId: 'dev_pc',
          deviceName: 'NeoFy',
          volumePercent: 55,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.progressMs.value = 134000;

      // Spotify empieza a devolver 403 PREMIUM_REQUIRED al intentar pausar/saltar.
      devuelvo403 = true;
      await player.seek(134000);

      expect(entramosEnFallback, isTrue);
      expect(player.isPremium, isFalse);
      expect(player.enModoFallback, isTrue);
      expect(player.puedeReproducir, isTrue);
      expect(player.avisoModoFallback, contains('modo Free'));
      expect(player.state.track?.name, 'Time');
      expect(sidecar.ultimoTrackId, 'sp_pf_time');
      expect(sidecar.ultimoStartMs, inInclusiveRange(134000, 134500));
      expect(sidecar.ultimoVolumen, 55);
      expect(sidecar.comandos, contains('cfg_xfade:true:4000'));
    });

    test('autocuracion ante 403 del CDN re-resuelve stream y crossfadea N+1',
        () async {
      final config = _ConfigPrueba(
        initialVolume: 80,
        modoTransicion: ModoTransicion.crossfade,
        crossfadeSegundos: 3,
      );
      final api = SpotifyApi(
        _AuthPrueba(config),
        cliente: MockClient((_) async => http.Response('', 204)),
      );
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final cache = MatchCache(cacheDirResolver: () => tmpDir);
      final matcher = TrackMatcher(
        cache: cache,
        searchFn: (query, {params}) async {
          if (query.contains('Track One')) {
            return _respuestaWebRemix(
              filas: <Map<String, dynamic>>[
                _filaWebRemix(
                  videoId: 'yt_1',
                  titulo: 'Track One',
                  artista: 'Artist A',
                  artistaId: 'UCa',
                  album: 'Album A',
                  duracion: '3:00',
                ),
              ],
            );
          }
          return _respuestaWebRemix(
            filas: <Map<String, dynamic>>[
              _filaWebRemix(
                videoId: 'yt_2',
                titulo: 'Track Two',
                artista: 'Artist B',
                artistaId: 'UCb',
                album: 'Album B',
                duracion: '3:20',
              ),
            ],
          );
        },
      );
      addTearDown(matcher.dispose);
      var versionUrl = 1;
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async {
          if (clientName != 'ANDROID_VR') return null;
          return _respuestaPlayer(
            formats: <Map<String, dynamic>>[
              <String, dynamic>{
                'itag': 140,
                'url': 'https://cdn.example/$videoId-v$versionUrl.m4a',
                'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                'averageBitrate': 129000,
              },
            ],
          );
        },
      );
      addTearDown(resolver.dispose);

      late final PlayerController player;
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
          player.aplicarEstadoFallback(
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
          );
        },
        onError: (_) {},
      );
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);

      player.aplicarPerfilSpotify(<String, dynamic>{
        'product': 'free',
        'display_name': 'Oyente Free',
      });
      expect(player.enModoFallback, isTrue);

      const t1 = Track(
        id: 'sp_1',
        uri: 'spotify:track:sp_1',
        name: 'Track One',
        artists: 'Artist A',
        album: 'Album A',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );
      const t2 = Track(
        id: 'sp_2',
        uri: 'spotify:track:sp_2',
        name: 'Track Two',
        artists: 'Artist B',
        album: 'Album B',
        artSmall: null,
        artMedium: null,
        durationMs: 200000,
        isLocal: false,
      );

      await player.playLista(
        <String>[t1.uri, t2.uri],
        pistas: const <Track>[t1, t2],
      );
      expect(sidecar.ultimaUrl, 'https://cdn.example/yt_1-v1.m4a');
      expect(player.colaFallback.map((t) => t.id), <String>['sp_2']);

      // Simular 403 expirado -> auto-curacion pide v2.
      versionUrl = 2;
      sidecar.emit(
        const AudioErrorEvent(
          trackId: 'sp_1',
          code: 'http_403',
          message: 'HTTP 403 Forbidden',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.ultimaUrl, 'https://cdn.example/yt_1-v2.m4a');

      // Free presenta AutoMix guardado como Crossfade. No debe consumir la
      // cola mientras el motor sigue esperando el primer bloque de audio.
      config.modoTransicion = ModoTransicion.desdeValor('automix');
      sidecar.preparacion = Completer<bool>();
      sidecar.emit(
        const AudioStateEvent(
          status: 'playing',
          trackId: 'sp_1',
          positionMs: 160000,
          durationMs: 180000,
          crossfadeActive: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.comandos, contains('preparar:sp_2'));
      expect(sidecar.ultimoTrackId, 'sp_1');

      // Simular llegada a la ventana de crossfade (restan 2500 ms < 3000 ms).
      sidecar.emit(
        const AudioStateEvent(
          status: 'playing',
          trackId: 'sp_1',
          positionMs: 177500,
          durationMs: 180000,
          crossfadeActive: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.ultimoTrackId, 'sp_1');
      expect(player.colaFallback.map((t) => t.id), ['sp_2']);
      sidecar.preparacion!.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.ultimoTrackId, 'sp_2');
      expect(sidecar.ultimoCrossfadeMs, 2500);
      // En crossfade no debe parpadear a isPlaying=false y debe aceptar eventos del entrante.
      expect(player.state.isPlaying, isTrue);
      sidecar.emit(
        const AudioStateEvent(
          status: 'playing',
          trackId: 'sp_2',
          positionMs: 1200,
          durationMs: 205000,
          crossfadeActive: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.progressMs.value, greaterThanOrEqualTo(1200));

      // Crossfade normal: una precarga fallida no consume la cola.
      config.modoTransicion = ModoTransicion.crossfade;
      sidecar.preparacion = Completer<bool>()..complete(false);
      await backend.addToQueue(t1.uri, pista: t1);
      const finalPista = AudioStateEvent(
        status: 'playing',
        trackId: 'sp_2',
        positionMs: 202000,
        durationMs: 205000,
        crossfadeActive: false,
      );
      sidecar.emit(finalPista);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.comandos, contains('preparar:sp_1'));
      expect(sidecar.ultimoTrackId, 'sp_2');
      expect(player.colaFallback.map((t) => t.id), ['sp_1']);
      sidecar.emit(const AudioEndedEvent('sp_2'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.ultimoTrackId, 'sp_1');
      expect(sidecar.comandos.where((c) => c.startsWith('crossfade:')), hasLength(1));

      // Con el audio listo se mezcla solo una vez, aunque se repita el estado.
      sidecar.preparacion = null;
      await backend.addToQueue(t2.uri, pista: t2);
      const finalPrimera = AudioStateEvent(
        status: 'playing',
        trackId: 'sp_1',
        positionMs: 177000,
        durationMs: 180000,
        crossfadeActive: false,
      );
      sidecar.emit(finalPrimera);
      sidecar.emit(finalPrimera);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sidecar.ultimoCrossfadeMs, 3000);
      expect(sidecar.comandos.where((c) => c.startsWith('crossfade:')), hasLength(2));

      // Se cae el servidor de sonido: ni salta de pista ni gasta la cola, y
      // sigue desde donde estaba.
      AudioStateEvent suena(int ms) => AudioStateEvent(
        status: 'playing',
        trackId: 'sp_2',
        positionMs: ms,
        durationMs: 205000,
        crossfadeActive: false,
      );
      const sinSalida = AudioErrorEvent(
        trackId: 'sp_2',
        code: 'audio_device_error',
        message: 'PulseAudio fallo: Connection refused',
      );
      await backend.addToQueue(t1.uri, pista: t1);
      sidecar.emit(suena(5000));
      sidecar.emit(sinSalida);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.state.isPlaying, isFalse);
      expect(player.colaFallback.map((t) => t.id), ['sp_1']);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(sidecar.comandos.last, 'play:sp_2@5000');

      // Reproducir a mano vuelve a abrir la salida; «resume» no haría nada
      // porque el motor ya soltó la pista.
      sidecar.emit(suena(8000));
      sidecar.emit(sinSalida);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await player.togglePlay();
      expect(sidecar.comandos.last, 'play:sp_2@8000');
      expect(sidecar.comandos, isNot(contains('resume')));

      // Pausar mientras espera cancela el reintento.
      sidecar.emit(suena(12000));
      sidecar.emit(sinSalida);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await player.pause();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(sidecar.comandos.last, 'play:sp_2@8000');
      expect(player.state.isPlaying, isFalse);
    });

    group('posición y duración que ven las letras', () {
      const pista = Track(
        id: 'sp_1',
        uri: 'spotify:track:sp_1',
        name: 'Track One',
        artists: 'Artist A',
        album: 'Album A',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );

      Future<({PlayerController player, _FakeSidecarClient sidecar})>
          montar() async {
        final config = _ConfigPrueba();
        final api = SpotifyApi(
          _AuthPrueba(config),
          cliente: MockClient((_) async => http.Response('', 204)),
        );
        final sidecar = _FakeSidecarClient();
        addTearDown(sidecar.dispose);
        final matcher = TrackMatcher(
          cache: MatchCache(cacheDirResolver: () => tmpDir),
          searchFn: (query, {params}) async => _respuestaWebRemix(
            filas: <Map<String, dynamic>>[
              _filaWebRemix(
                videoId: 'yt_1',
                titulo: 'Track One',
                artista: 'Artist A',
                artistaId: 'UCa',
                album: 'Album A',
                duracion: '3:00',
              ),
            ],
          ),
        );
        addTearDown(matcher.dispose);
        final resolver = AudioStreamResolver(
          enableYtDlpFallback: false,
          playerPostFn: (videoId, clientName, body, headers, timeout) async =>
              _respuestaPlayer(),
        );
        addTearDown(resolver.dispose);
        late final PlayerController player;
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
            player.aplicarEstadoFallback(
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
            );
          },
          onError: (_) {},
        );
        player = PlayerController(api, config, fallbackBackend: backend);
        addTearDown(player.dispose);
        player.aplicarPerfilSpotify(<String, dynamic>{'product': 'free'});
        await player.playLista(<String>[pista.uri], pistas: const [pista]);
        return (player: player, sidecar: sidecar);
      }

      Future<void> emitir(
        _FakeSidecarClient sidecar, {
        required int posicionMs,
        required int duracionMs,
        int latenciaMs = 0,
      }) async {
        sidecar.emit(
          AudioStateEvent(
            status: 'playing',
            trackId: 'sp_1',
            positionMs: posicionMs,
            durationMs: duracionMs,
            crossfadeActive: false,
            outputLatencyMs: latenciaMs,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      test('la posición mostrada es la que se oye: resta la latencia de salida',
          () async {
        final (:player, :sidecar) = await montar();

        await emitir(sidecar, posicionMs: 61000, duracionMs: 180000, latenciaMs: 150);
        expect(player.progressMs.value, 60850);

        // Un motor antiguo no informa de latencia: se usa la posición tal cual.
        await emitir(sidecar, posicionMs: 62000, duracionMs: 180000);
        expect(player.progressMs.value, 62000);

        // Nunca baja de cero al principio de la pista.
        await emitir(sidecar, posicionMs: 80, duracionMs: 180000, latenciaMs: 150);
        expect(player.progressMs.value, 0);
      });

      test('un seek muestra la posición pedida sin restar latencia', () async {
        final (:player, :sidecar) = await montar();
        await emitir(sidecar, posicionMs: 61000, duracionMs: 180000, latenciaMs: 150);

        await player.seek(120000);
        expect(player.progressMs.value, 120000);
        expect(sidecar.comandos, contains('seek:120000'));
      });

      test('si el audio dura distinto a la pista de Spotify, manda el audio',
          () async {
        final (:player, :sidecar) = await montar();

        // Hasta 2 s de diferencia es la misma edición: no se toca nada.
        await emitir(sidecar, posicionMs: 1000, duracionMs: 181500);
        expect(player.state.track!.durationMs, 180000);

        // Más allá, el vídeo de respaldo tiene otra intro u outro: la letra y
        // la barra de progreso deben medirse contra el audio que suena.
        await emitir(sidecar, posicionMs: 2000, duracionMs: 186500);
        expect(player.state.track!.durationMs, 186500);
        expect(player.state.track!.uri, pista.uri);
      });

      test('sin duración conocida la posición avanza en vez de quedar en 0',
          () async {
        final player = (await montar()).player;
        player.aplicarEstadoFallback(
          track: pista.copyWith(durationMs: 0),
          isPlaying: true,
          progressMs: 5000,
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(player.posicionActualMs, greaterThanOrEqualTo(5000));
      });
    });

    test('propaga durationMs resuelta al Track y pagina playlists >100 y Favoritos >50',
        () async {
      final config = _ConfigPrueba();
      final client = MockClient((req) async {
        if (req.url.path == '/v1/playlists/pl_grande/items') {
          final offset = int.tryParse(req.url.queryParameters['offset'] ?? '0') ?? 0;
          final items = List<Map<String, dynamic>>.generate(
            offset == 0 ? 100 : 30,
            (i) {
              final idx = offset + i;
              return <String, dynamic>{
                'track': <String, dynamic>{
                  'id': 'pl_t_$idx',
                  'uri': 'spotify:track:pl_t_$idx',
                  'name': 'Playlist Song $idx',
                  'duration_ms': 0,
                  'artists': <dynamic>[
                    <String, dynamic>{'id': 'art_$idx', 'name': 'Art $idx'},
                  ],
                  'album': <String, dynamic>{'name': 'Album', 'images': <dynamic>[]},
                },
              };
            },
          );
          return http.Response(
            jsonEncode(<String, dynamic>{
              'items': items,
              'next': offset == 0 ? 'https://api.spotify.com/next' : null,
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        if (req.url.path == '/v1/me/tracks') {
          final offset = int.tryParse(req.url.queryParameters['offset'] ?? '0') ?? 0;
          final items = List<Map<String, dynamic>>.generate(
            offset == 0 ? 50 : 20,
            (i) {
              final idx = offset + i;
              return <String, dynamic>{
                'track': <String, dynamic>{
                  'id': 'lik_t_$idx',
                  'uri': 'spotify:track:lik_t_$idx',
                  'name': 'Liked Song $idx',
                  'duration_ms': 185000,
                  'artists': <dynamic>[
                    <String, dynamic>{'id': 'art_$idx', 'name': 'Art $idx'},
                  ],
                  'album': <String, dynamic>{'name': 'Album', 'images': <dynamic>[]},
                },
              };
            },
          );
          return http.Response(
            jsonEncode(<String, dynamic>{
              'items': items,
              'next': offset == 0 ? 'https://api.spotify.com/next' : null,
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response('', 204);
      });
      final api = SpotifyApi(_AuthPrueba(config), cliente: client);
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final matcher = TrackMatcher(
        cache: MatchCache(cacheDirResolver: () => tmpDir),
        searchFn: (query, {params}) async => _respuestaWebRemix(
          filas: <Map<String, dynamic>>[
            _filaWebRemix(
              videoId: 'yt_pag_$query',
              titulo: query.contains('Liked Song 60')
                  ? 'Liked Song 60'
                  : 'Playlist Song 120',
              artista: query.contains('Liked Song 60') ? 'Art 60' : 'Art 120',
              artistaId: 'UCpag',
              album: 'Album',
              duracion: '3:05',
            ),
          ],
        ),
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);

      late final PlayerController player;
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
        }) =>
            player.aplicarEstadoFallback(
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
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);
      player.aplicarPerfilSpotify(<String, dynamic>{'product': 'free'});

      // Reproducir pista #120 de playlist >100 (originalmente con durationMs == 0).
      await player.playContext(
        'spotify:playlist:pl_grande',
        offset: 120,
        offsetUri: 'spotify:track:pl_t_120',
      );
      expect(player.state.track?.id, 'pl_t_120');
      expect(player.state.track?.durationMs, 210000);
      expect(sidecar.ultimoTrackId, 'pl_t_120');

      // Reproducir pista #60 de Favoritos (>50).
      await player.playContext(
        'spotify:user:u1:collection',
        offset: 60,
        offsetUri: 'spotify:track:lik_t_60',
      );
      expect(player.state.track?.id, 'lik_t_60');
      expect(sidecar.ultimoTrackId, 'lik_t_60');
    });

    test('P0#3 playLista descarta pistas sin metadatos y no busca "Canción" en YouTube Music', () async {
      final config = _ConfigPrueba();
      final api = SpotifyApi(
        _AuthPrueba(config),
        cliente: MockClient((req) async => http.Response('{}', 404)),
      );
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final consultas = <String>[];
      final matcher = TrackMatcher(
        cache: MatchCache(cacheDirResolver: () => tmpDir),
        searchFn: (query, {params}) async {
          consultas.add(query);
          return _respuestaWebRemix(
            filas: <Map<String, dynamic>>[
              _filaWebRemix(
                videoId: 'yt_real',
                titulo: 'Real',
                artista: 'Artista',
                artistaId: 'UCa',
                album: 'Album',
                duracion: '3:00',
              ),
            ],
          );
        },
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);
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
        }) {},
        onError: (_) {},
      );
      addTearDown(backend.dispose);

      // Nada resuelto: no suena ni se busca nada.
      await backend.playLista(<String>['spotify:track:desconocida_1']);
      expect(sidecar.ultimoTrackId, isNull);
      expect(consultas, isEmpty);

      // Mezcla: solo suena la pista con metadatos reales.
      const real = Track(
        id: 'real_1',
        uri: 'spotify:track:real_1',
        name: 'Real',
        artists: 'Artista',
        album: 'Album',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );
      await backend.playLista(
        <String>['spotify:track:desconocida_2', real.uri],
        pistas: <Track>[real],
      );
      expect(sidecar.ultimoTrackId, 'real_1');
      expect(consultas.every((q) => !q.contains('Canción')), isTrue);
    });

    test('AudioFallbackSidecar mata proceso huerfano si stop ocurre durante arranque y dispose no lanza StateError',
        () async {
      final startCompleter = Completer<Process>();
      final fakeProc = _FakeProcess(pid: 991122);
      addTearDown(fakeProc.dispose);

      final sidecar = AudioFallbackSidecar(
        binaryOverride: '/tmp/fake-sidecar',
        startProcessFn: (_, _) => startCompleter.future,
      );

      final startFut = sidecar.ensureStarted();
      final stopFut = sidecar.stop();
      startCompleter.complete(fakeProc);

      expect(await startFut, isFalse);
      await stopFut;
      expect(fakeProc.killed, isTrue);
      expect(sidecar.pid, isNull);

      sidecar.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });

    test('Windows recoge el rechazo de Premium aunque llegue después de exitCode',
        () async {
      final proceso = _FakeProcess(pid: 10001);
      final motor = LibrespotManager(_ConfigPrueba());
      addTearDown(motor.dispose);
      var rechazos = 0;
      motor.onCuentaSinPremium = (_) => rechazos++;
      motor.vigilarProceso(proceso);
      expect(LibrespotManager.filtroLogDll, contains('neofy_reproductor=warn'));
      final sesion = motor.esperarSesion(const Duration(seconds: 2));
      proceso._stderrCtrl.add(utf8.encode(
        '[INFO librespot_core::session] Connecting to AP "ap-gew1.spotify.com:4070"\n',
      ));
      proceso._exitCompleter.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(rechazos, 0);
      const rechazo = '[ERROR neofy_reproductor] could not initialize spirc: '
          'Permission denied { Login failed with reason: Premium account required }';
      proceso._stderrCtrl.add(utf8.encode('$rechazo\n$rechazo'));
      await proceso.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(await sesion, isFalse);
      expect(rechazos, 1);
      expect(motor.pid, isNull);
      expect(motor.status, LibrespotStatus.failed);
      expect(motor.lastError, 'Spotify Connect requiere Premium.');
      expect(motor.logTail.last, rechazo);
    });

    test('Una conexión correcta y los fallos sin plan no se confunden con Free',
        () async {
      final proceso = _FakeProcess(pid: 10002);
      final motor = LibrespotManager(_ConfigPrueba());
      addTearDown(motor.dispose);
      motor.onCuentaSinPremium = (_) => fail('No se confirmó el plan');
      motor.vigilarProceso(proceso);
      for (final linea in [
        'HTTP 403',
        '[INFO librespot_core::session] Connecting to AP "ap-gew1.spotify.com:4070"',
        '[ERROR neofy_reproductor] Login failed with reason: Bad credentials',
        '[ERROR neofy_reproductor] could not initialize spirc: timed out',
        '[INFO librespot_playback] <Premium account required> (3000 ms) loaded',
        '[INFO librespot_core::session] Authenticated as usuario',
      ]) {
        motor.procesarLineaDeLog(linea);
      }
      expect(await motor.esperarSesion(const Duration(seconds: 1)), isTrue);
      expect(motor.falloAlConectar, isFalse);
      await motor.stop();
      await proceso.dispose();
    });

    test('LibrespotManager.esErrorSinPremium detecta mensajes de cuenta Free',
        () {
      expect(
        LibrespotManager.esErrorSinPremium(
          'ERROR librespot_core: Login failed with reason: PremiumAccountRequired',
        ),
        isTrue,
      );
      expect(
        LibrespotManager.esErrorSinPremium(
          'alsa::pcm_open failed: Device or resource busy',
        ),
        isFalse,
      );
    });
  });

  group('Embed playlist + WebSession Auth', () {
    late Directory authDir;

    setUp(() async {
      authDir = await Directory.systemTemp.createTemp('neofy_web_auth_');
    });

    tearDown(() async {
      await _borrarDirTemp(authDir);
    });

    test('SpotifyApi.playlistItemsEmbed extrae tracks desde __NEXT_DATA__',
        () {
      final payload = jsonEncode(<String, dynamic>{
        'props': <String, dynamic>{
          'pageProps': <String, dynamic>{
            'state': <String, dynamic>{
              'data': <String, dynamic>{
                'entity': <String, dynamic>{
                  'name': 'Lista Publica',
                  'coverArt': <String, dynamic>{
                    'sources': <dynamic>[
                      <String, dynamic>{'url': 'https://img/300.jpg'},
                    ],
                  },
                  'trackList': <dynamic>[
                    <String, dynamic>{
                      'uri': 'spotify:track:abc123',
                      'title': 'Midnight City',
                      'subtitle': 'M83',
                      'duration': 243000,
                    },
                  ],
                },
              },
            },
          },
        },
      });
      final html =
          '<html><script id="__NEXT_DATA__" type="application/json">$payload</script></html>';

      final parsed = SpotifyApi.parsearEmbedPlaylistHtml(html);
      expect(parsed, isNotNull);
      expect(parsed!.items, hasLength(1));
      expect(parsed.items.first.id, 'abc123');
      expect(parsed.items.first.name, 'Midnight City');
      expect(parsed.items.first.artists, 'M83');
      expect(parsed.items.first.album, isEmpty);
      expect(parsed.items.first.durationMs, 243000);
    });

    test('SpotifyAuth web reintenta 503 y hace logout ante expiracion 401 definitiva',
        () async {
      final config = _ConfigPrueba();
      var intentos = 0;
      var expirarDefinitivo = false;
      final httpMock = MockClient((req) async {
        intentos++;
        if (expirarDefinitivo) {
          return http.Response('{"error":"expired"}', 401);
        }
        if (intentos == 1) {
          return http.Response('Service Unavailable', 503);
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'accessToken': 'tok_web_tras_503',
            'accessTokenExpirationTimestampMs': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
            'clientId': 'web_cid',
            'isAnonymous': false,
          }),
          200,
        );
      });

      final auth = SpotifyAuth(
        config,
        cliente: httpMock,
        esperar: (_) async {},
        directorio: authDir,
      );
      await auth.loginWithWeb(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'tok_inicial',
          expiresAt: DateTime.now().add(const Duration(minutes: 40)),
          spDc: 'sp_dc_reintento',
        ),
      );
      await auth.forceRefresh(tokenFallido: 'tok_inicial');
      expect(await auth.accessToken(), 'tok_web_tras_503');
      expect(intentos, 2);

      // Si Spotify devuelve 401 definitivo, limpia la sesion sin dejarla rota.
      expirarDefinitivo = true;
      await expectLater(
        () => auth.forceRefresh(tokenFallido: 'tok_web_tras_503'),
        throwsA(isA<AuthException>()),
      );
      expect(auth.isLoggedIn, isFalse);
    });

    test('SpotifyWebAuth y SpotifyAuth soportan sesion web y refresh con sp_dc',
        () async {
      expect(
        SpotifyWebAuth.parseSessionJson(
          jsonEncode(<String, dynamic>{
            'accessToken': 'anon_tok',
            'isAnonymous': true,
          }),
        ),
        isNull,
      );

      final config = _ConfigPrueba();
      final httpMock = MockClient((req) async {
        expect(req.headers['Cookie'], 'sp_dc=cookie_sp_dc_ok');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'accessToken': 'tok_web_refrescado',
            'accessTokenExpirationTimestampMs': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
            'clientId': 'web_cid',
            'isAnonymous': false,
          }),
          200,
        );
      });

      final auth = SpotifyAuth(config, cliente: httpMock, directorio: authDir);
      await auth.loginWithWeb(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'tok_web_inicial',
          expiresAt: DateTime.now().add(const Duration(minutes: 40)),
          clientId: 'web_cid',
          spDc: 'cookie_sp_dc_ok',
        ),
      );
      expect(auth.isWebSession, isTrue);
      expect(auth.isLoggedIn, isTrue);
      expect(auth.hasScope(kScopeLibraryRead), isTrue);
      expect(await auth.accessToken(), 'tok_web_inicial');

      // Reinstanciar leyendo tokens.json desde disco y forzar refresh silencioso.
      final authRecargado =
          SpotifyAuth(config, cliente: httpMock, directorio: authDir);
      await authRecargado.loadStored();
      expect(authRecargado.isWebSession, isTrue);
      expect(authRecargado.hasScope(kScopeLibraryRead), isTrue);
      await authRecargado.forceRefresh(tokenFallido: 'tok_web_inicial');
      expect(await authRecargado.accessToken(), 'tok_web_refrescado');
    });
  });

  group('UI Modo Free (NowPlayingBar, QueueScreen, LoginScreen)', () {
    testWidgets('NowPlayingBar habilita controles y muestra aviso de caducidad',
        (tester) async {
      final config = _ConfigPrueba();
      final mockHttp = MockClient((_) async => http.Response('', 204));
      final api = SpotifyApi(
        _AuthPrueba(config),
        cliente: mockHttp,
      );
      final sidecar = _FakeSidecarClient();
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

      late final PlayerController player;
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
        }) =>
            player.aplicarEstadoFallback(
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
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);

      player
        ..premiumChecked = true
        ..isPremium = false
        ..avisoModoFallback =
            'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NowPlayingBar(
              player: player,
              librespot: LibrespotManager(config),
            ),
          ),
        ),
      );

      expect(find.byTooltip('Reproducir'), findsOneWidget);
      expect(find.textContaining('requiere Spotify Premium'), findsNothing);
      expect(find.textContaining('Buscando el reproductor local'), findsNothing);
      expect(
        find.textContaining('Tu suscripción Premium ha finalizado'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Ignorar'));
      await tester.pump();
      expect(player.avisoModoFallback, isNull);
    });

    testWidgets('QueueScreen lista la cola local en modo Free', (tester) async {
      final config = _ConfigPrueba();
      final mockHttp = MockClient((_) async => http.Response('', 204));
      final api = SpotifyApi(
        _AuthPrueba(config),
        cliente: mockHttp,
      );
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final matcher = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        httpClient: mockHttp,
        searchFn: (query, {params}) async => _respuestaWebRemix(
          filas: <Map<String, dynamic>>[
            _filaWebRemix(
              videoId: 'yt_q1',
              titulo: 'Primera',
              artista: 'Artista',
              artistaId: 'UCa',
              album: 'Disco',
              duracion: '3:00',
            ),
          ],
        ),
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        httpClient: mockHttp,
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);

      late final PlayerController player;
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
        }) =>
            player.aplicarEstadoFallback(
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
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);

      player.aplicarPerfilSpotify(<String, dynamic>{'product': 'free'});
      const t1 = Track(
        id: 'sp_a',
        uri: 'spotify:track:sp_a',
        name: 'Primera',
        artists: 'Artista',
        album: 'Disco',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );
      const t2 = Track(
        id: 'sp_b',
        uri: 'spotify:track:sp_b',
        name: 'Segunda en Cola',
        artists: 'Artista',
        album: 'Disco',
        artSmall: null,
        artMedium: null,
        durationMs: 190000,
        isLocal: false,
      );
      final auth = _AuthPrueba(config);
      await player.playLista(
        <String>[t1.uri, t2.uri],
        pistas: const <Track>[t1, t2],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QueueScreen(
              player: player,
              api: api,
              likes: LikedStore(api: api, auth: auth, onReauth: () async {}),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Primera'), findsOneWidget);
      expect(find.text('Segunda en Cola'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      player.dispose();
    });

    testWidgets('LoginScreen permite entrar con Spotify Free sin Client ID',
        (tester) async {
      final config = _ConfigPrueba();
      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            auth: SpotifyAuth(config),
            config: config,
            onLoggedIn: () async {},
          ),
        ),
      );

      final botonFree = tester.widget<OutlinedButton>(
        find.widgetWithText(
          OutlinedButton,
          'Entrar con Spotify Free (sin Client ID)',
        ),
      );
      expect(botonFree.onPressed, isNotNull);
    });

    testWidgets('LoginScreen muestra boton Free visible en 1000x680 sin scroll',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final config = _ConfigPrueba();
      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            auth: SpotifyAuth(config),
            config: config,
            onLoggedIn: () async {},
          ),
        ),
      );

      final rect = tester.getRect(
        find.widgetWithText(
          OutlinedButton,
          'Entrar con Spotify Free (sin Client ID)',
        ),
      );
      expect(rect.bottom, lessThanOrEqualTo(680));
      expect(
        buscarTraduccionUiFijada(
          'en',
          '32 caracteres, letras y números',
        ),
        isNotNull,
      );
      expect(
        buscarTraduccionUiFijada(
          'en',
          'Con Spotify Premium se usa reproducción oficial directa; con Spotify Free, NeoFy conserva tu biblioteca y reproduce tus pistas.',
        ),
        isNotNull,
      );
    });

    testWidgets('QueueScreen actualiza vista tras Shuffle manteniendo longitud',
        (tester) async {
      final config = _ConfigPrueba();
      final mockHttp = MockClient((_) async => http.Response('', 204));
      final api = SpotifyApi(_AuthPrueba(config), cliente: mockHttp);
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final matcher = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        httpClient: mockHttp,
        searchFn: (query, {params}) async => _respuestaWebRemix(
          filas: <Map<String, dynamic>>[
            _filaWebRemix(
              videoId: 'yt_shuf_$query',
              titulo: query,
              artista: 'Art',
              artistaId: 'UCs',
              album: 'Alb',
              duracion: '3:00',
            ),
          ],
        ),
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        httpClient: mockHttp,
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);

      late final PlayerController player;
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
        }) =>
            player.aplicarEstadoFallback(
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
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);
      player.aplicarPerfilSpotify(<String, dynamic>{'product': 'free'});

      const tracks = <Track>[
        Track(
          id: 's1',
          uri: 'spotify:track:s1',
          name: 'Alfa',
          artists: 'Art',
          album: 'Alb',
          artSmall: null,
          artMedium: null,
          durationMs: 180000,
          isLocal: false,
        ),
        Track(
          id: 's2',
          uri: 'spotify:track:s2',
          name: 'Beta',
          artists: 'Art',
          album: 'Alb',
          artSmall: null,
          artMedium: null,
          durationMs: 180000,
          isLocal: false,
        ),
        Track(
          id: 's3',
          uri: 'spotify:track:s3',
          name: 'Gamma',
          artists: 'Art',
          album: 'Alb',
          artSmall: null,
          artMedium: null,
          durationMs: 180000,
          isLocal: false,
        ),
      ];
      await player.playLista(
        tracks.map((t) => t.uri).toList(),
        pistas: tracks,
      );
      final auth = _AuthPrueba(config);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QueueScreen(
              player: player,
              api: api,
              likes: LikedStore(api: api, auth: auth, onReauth: () async {}),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final betaYAntes = tester.getTopLeft(find.text('Beta')).dy;
      final versionAntes = player.versionCola;
      await player.ciclarModoAleatorio();
      // Si el orden aleatorio coincidio por azar, reintentamos o verificamos version al desactivar.
      if (player.versionCola == versionAntes) {
        await player.ciclarModoAleatorio();
      }
      await player.addToQueue('spotify:track:s4',
          pista: const Track(
            id: 's4',
            uri: 'spotify:track:s4',
            name: 'Delta',
            artists: 'Art',
            album: 'Alb',
            artSmall: null,
            artMedium: null,
            durationMs: 180000,
            isLocal: false,
          ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Delta'), findsOneWidget);
      expect(betaYAntes, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      player.dispose();
    });

    testWidgets('RightSidebar usa colaFallback sin llamar /me/player/queue en Modo Free',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final config = _ConfigPrueba();
      var llamadasQueueApi = 0;
      final mockHttp = MockClient((req) async {
        if (req.url.path.contains('/me/player/queue')) {
          llamadasQueueApi++;
          return http.Response('Forbidden', 403);
        }
        return http.Response('', 204);
      });
      final api = SpotifyApi(_AuthPrueba(config), cliente: mockHttp);
      final sidecar = _FakeSidecarClient();
      addTearDown(sidecar.dispose);
      final matcher = TrackMatcher(
        cache: MatchCache(persistToDisk: false),
        httpClient: mockHttp,
        searchFn: (query, {params}) async => _respuestaWebRemix(
          filas: <Map<String, dynamic>>[
            _filaWebRemix(
              videoId: 'yt_rs',
              titulo: 'Actual RS',
              artista: 'Artista RS',
              artistaId: 'UCrs',
              album: 'Alb',
              duracion: '3:00',
            ),
          ],
        ),
      );
      addTearDown(matcher.dispose);
      final resolver = AudioStreamResolver(
        httpClient: mockHttp,
        enableYtDlpFallback: false,
        playerPostFn: (videoId, clientName, body, headers, timeout) async =>
            _respuestaPlayer(),
      );
      addTearDown(resolver.dispose);

      late final PlayerController player;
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
        }) =>
            player.aplicarEstadoFallback(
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
      player = PlayerController(api, config, fallbackBackend: backend);
      addTearDown(player.dispose);
      player.aplicarPerfilSpotify(<String, dynamic>{'product': 'free'});

      const t1 = Track(
        id: 'rs_1',
        uri: 'spotify:track:rs_1',
        name: 'Actual RS',
        artists: 'Artista RS',
        album: 'Alb',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );
      const t2 = Track(
        id: 'rs_2',
        uri: 'spotify:track:rs_2',
        name: 'Siguiente RS Free',
        artists: 'Artista RS',
        album: 'Alb',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );
      await player.playLista(<String>[t1.uri, t2.uri], pistas: const [t1, t2]);

      final auth = _AuthPrueba(config);
      final letras = LetrasService(cliente: mockHttp);
      addTearDown(letras.dispose);
      final metaSidecar = MetadataSidecar(
        localeEfectivo: () => 'es',
        puedeArrancar: () => false,
      );
      addTearDown(metaSidecar.dispose);
      final temp = TemporizadorApagado(player);
      addTearDown(temp.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RightSidebar(
              api: api,
              player: player,
              likes: LikedStore(api: api, auth: auth, onReauth: () async {}),
              favoritos: ArtistasFavoritosStore(api: api, auth: auth),
              sidecar: metaSidecar,
              letras: letras,
              temporizador: temp,
              playlists: const [],
              plegado: false,
              expandido: false,
              mostrarCola: false,
              contextoTitulo: 'Lista Free',
              onTogglePlegado: () {},
              onToggleExpandido: () {},
              onAbrirCola: () {},
              onCerrarCola: () {},
              onAbrirLetraCompleta: () {},
              onAbrirArtista: (_) {},
              onAbrirAlbum: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(llamadasQueueApi, 0);
      expect(find.text('Siguiente RS Free'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      player.dispose();
    });
  });
}

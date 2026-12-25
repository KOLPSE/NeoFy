import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/audio_fallback_sidecar.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/local_fallback_backend.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/reproductor_youtube.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/spotify_web_auth.dart';
import 'package:neofy/core/track_matcher.dart';

/// Página de YouTube simulada: el estado lo fija cada prueba.
class _Pagina extends Fake implements Webview {
  final Completer<void> _cierre = Completer<void>();
  final List<String> rutas = [];
  final List<String> ordenes = [];
  bool visible = false;
  bool abierta = false;
  bool muerta = false;
  Map<String, Object?> estado = {'host': 'www.youtube.com', 'estado': -1};

  void suena(String id, {double t = 1, double d = 180}) => estado = {
        'host': 'www.youtube.com',
        'listo': true,
        'id': id,
        'estado': 1,
        't': t,
        'd': d,
        'status': 'OK',
      };

  @override
  Future<void> get onClose => _cierre.future;

  @override
  void launch(String url, {bool triggerOnUrlRequestEvent = true}) {
    rutas.add(url);
    abierta = true;
  }

  @override
  Future<String?> evaluateJavaScript(String javaScript) async {
    if (muerta) return null;
    // WebView2 devuelve el JSON serializado dos veces.
    if (javaScript == ReproductorYouTube.jsEstado) {
      return jsonEncode(jsonEncode(estado));
    }
    ordenes.add(javaScript);
    if (javaScript.contains('loadVideoById')) {
      return jsonEncode(abierta ? 'si' : 'no');
    }
    return '""';
  }

  @override
  Future<void> setWebviewWindowVisibility(bool v) async => visible = v;

  @override
  Future<void> bringToForeground({bool maximized = false}) async {}

  @override
  void close() {
    if (!_cierre.isCompleted) _cierre.complete();
  }
}

class _Motor implements AudioSidecarClient {
  final StreamController<AudioSidecarEvent> ctrl = StreamController.broadcast();
  final List<String> comandos = [];

  @override
  Stream<AudioSidecarEvent> get events => ctrl.stream;
  @override
  bool get isRunning => true;
  @override
  int? get pid => 1;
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
    comandos.add('play:$trackId');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    comandos.add(i.memberName.toString().split('"')[1]);
    return i.memberName == #prepareCrossfade || i.memberName == #crossfade
        ? Future<bool>.value(true)
        : Future<void>.value();
  }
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

class _Cookies extends Fake implements Webview {
  bool cerrada = false;

  @override
  void close() => cerrada = true;
}

void main() {
  late Directory tmp;
  late DateTime ahora;
  late List<_Pagina> paginas;
  late ReproductorYouTube youtube;
  late List<AudioSidecarEvent> eventos;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('neofy_youtube_');
    ahora = DateTime(2026);
    paginas = [];
    eventos = [];
    youtube = ReproductorYouTube(
      hayWebview: () async => true,
      carpeta: tmp,
      intervalo: const Duration(milliseconds: 2),
      reloj: () => ahora,
      crearVentana: (config) async {
        expect(config.openHidden, isTrue);
        final pagina = _Pagina();
        paginas.add(pagina);
        return pagina;
      },
    );
    youtube.eventos.listen(eventos.add);
  });

  tearDown(() async {
    await youtube.stop();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// Deja pasar varios sondeos tras adelantar el reloj.
  Future<void> pasar([Duration tiempo = const Duration(seconds: 2)]) async {
    ahora = ahora.add(tiempo);
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  List<String> estados() =>
      eventos.whereType<AudioStateEvent>().map((e) => e.status).toList();

  test('reproduce en una ventana oculta y reutiliza la página', () async {
    await youtube.setVolume(volume: 40, muted: false);
    expect(await youtube.play(videoId: 'v1', trackId: 't1', startMs: 5000), isTrue);
    expect(paginas.single.rutas.single, 'https://www.youtube.com/watch?v=v1&t=5s');
    paginas.single.suena('v1', t: 7);
    await pasar();
    final sonando = eventos.whereType<AudioStateEvent>().last;
    expect(sonando.status, 'playing');
    expect(sonando.positionMs, 7000);
    expect(sonando.durationMs, 180000);
    expect(paginas.single.visible, isFalse);
    expect(paginas.single.ordenes.last, contains('setVolume(40)'));

    await youtube.play(videoId: 'v2', trackId: 't2');
    expect(paginas, hasLength(1));
    expect(paginas.single.rutas, hasLength(1));
    expect(paginas.single.ordenes.last, contains('loadVideoById("v2"'));
  });

  test('el final se avisa una vez aunque YouTube siga con otro vídeo', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single.suena('v1');
    await pasar();
    paginas.single.suena('recomendado');
    await pasar();
    await pasar();
    expect(eventos.whereType<AudioEndedEvent>().map((e) => e.trackId), ['t1']);
    expect(youtube.activo, isFalse);
    expect(paginas.single.ordenes.last, contains('pauseVideo'));
  });

  test('las cookies abren la ventana y se oculta cuando suena', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    final pagina = paginas.single
      ..estado = {'host': 'www.youtube.com', 'consentimiento': true};
    await pasar();
    expect(pagina.visible, isTrue);
    expect(
      eventos.whereType<AudioAccessEvent>().map((e) => e.acceso),
      [AccesoYouTube.consentimiento],
    );
    // No se responde por el usuario.
    expect(pagina.ordenes.where((o) => o.contains('playVideo')), isEmpty);

    pagina.suena('v1');
    await pasar();
    expect(pagina.visible, isFalse);
    expect(estados().last, 'playing');
  });

  test('si YouTube pide sesión se entra dentro de NeoFy y vuelve a la canción',
      () async {
    await youtube.play(videoId: 'v1', trackId: 't1', startMs: 9000);
    final pagina = paginas.single
      ..estado = {
        'host': 'www.youtube.com',
        'listo': true,
        'id': 'v1',
        'estado': -1,
        'status': 'LOGIN_REQUIRED',
        'motivo': 'Inicia sesión para confirmar que no eres un bot',
      };
    await pasar();
    // El aviso puede desaparecer solo mientras carga la página.
    expect(eventos.whereType<AudioAccessEvent>(), isEmpty);
    await pasar(const Duration(seconds: 5));
    expect(
      eventos.whereType<AudioAccessEvent>().single.acceso,
      AccesoYouTube.verificacion,
    );
    expect(pagina.visible, isTrue);
    final acceso = Uri.parse(pagina.rutas.last);
    expect(acceso.path, '/signin');
    expect(acceso.queryParameters['next'], '/watch?v=v1&t=9s');

    // Mientras escribe en Google no se recarga ni se da por fallida.
    pagina.estado = {'host': 'accounts.google.com'};
    await pasar(const Duration(minutes: 3));
    expect(pagina.rutas, hasLength(2));
    expect(eventos.whereType<AudioErrorEvent>(), isEmpty);

    pagina.suena('v1', t: 9);
    await pasar();
    expect(pagina.visible, isFalse);
    expect(estados().last, 'playing');
  });

  test('un anuncio se espera sin saltarlo', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single.suena('v1');
    paginas.single.estado['anuncio'] = true;
    await pasar(const Duration(seconds: 40));
    expect(
      eventos.whereType<AudioAccessEvent>().single.acceso,
      AccesoYouTube.anuncio,
    );
    expect(estados(), isEmpty);
    expect(paginas.single.visible, isFalse);
    paginas.single.suena('v1');
    await pasar();
    expect(eventos.whereType<AudioAccessEvent>().last.acceso, isNull);
    expect(estados().last, 'playing');
  });

  test('recarga si no arranca y al final avisa del fallo', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    await pasar(const Duration(seconds: 9));
    expect(paginas.single.rutas, hasLength(2));
    await pasar(const Duration(seconds: 18));
    expect(eventos.whereType<AudioErrorEvent>().single.code, 'youtube');
    expect(youtube.activo, isFalse);
  });

  test('si no arranca oculta se muestra una vez y se esconde al sonar', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    await pasar(const Duration(seconds: 9));
    expect(paginas.single.visible, isTrue);
    paginas.single.suena('v1');
    await pasar();
    expect(paginas.single.visible, isFalse);

    await youtube.play(videoId: 'v2', trackId: 't2');
    paginas.single.estado = {'host': 'www.youtube.com', 'estado': -1};
    await pasar(const Duration(seconds: 9));
    expect(paginas.single.visible, isFalse);
  });

  test('si se atasca cargando datos vuelve a abrir la canción ahí', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single.suena('v1', t: 60);
    await pasar();
    paginas.single.estado['estado'] = 3;
    await pasar();
    expect(paginas.single.rutas, hasLength(1));
    await pasar(const Duration(seconds: 13));
    expect(paginas.single.rutas.last, endsWith('v=v1&t=60s'));
    expect(eventos.whereType<AudioErrorEvent>(), isEmpty);
  });

  test('si el proceso web muere se abre otra ventana al reintentar', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single.muerta = true;
    await pasar(const Duration(seconds: 9));
    await pasar(const Duration(seconds: 18));
    expect(
      eventos.whereType<AudioErrorEvent>().single.code,
      ReproductorYouTube.codigoSinVentana,
    );
    await youtube.play(videoId: 'v1', trackId: 't1');
    expect(paginas, hasLength(2));
  });

  test('sin códecs se explica el fallo sin culpar a la canción', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single
      ..suena('v1')
      ..estado['estado'] = -1
      ..estado['codecs'] = false;
    await pasar();
    expect(
      eventos.whereType<AudioErrorEvent>().single.code,
      ReproductorYouTube.codigoSinCodecs,
    );
  });

  test('cerrar la ventana no corta la música', () async {
    await youtube.play(videoId: 'v1', trackId: 't1');
    paginas.single.suena('v1', t: 30);
    await pasar();
    await youtube.abrirVentana();
    expect(paginas.single.visible, isTrue);
    paginas.single.close();
    await pasar(Duration.zero);
    expect(paginas, hasLength(2));
    expect(paginas.last.visible, isFalse);
    expect(paginas.last.rutas.single, endsWith('v=v1&t=30s'));
  });

  test('ante el aviso de bot el modo Free suena por YouTube y no insiste',
      () async {
    final config = AppConfig();
    final red = MockClient((_) async => http.Response('{}', 200));
    final api = SpotifyApi(
      SpotifyAuth(config, cliente: red, directorio: tmp),
      cliente: red,
    );
    final cache = MatchCache(persistToDisk: false);
    for (final id in const ['t1', 't2']) {
      await cache.put(MatchEntry(
        spotifyTrackId: id,
        videoId: 'vid_$id',
        title: id,
        channel: id,
        confidence: 90,
        verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      ));
    }
    final matcher = TrackMatcher(
      cache: cache,
      httpClient: red,
      searchFn: (_, {params}) async => null,
    );
    addTearDown(matcher.dispose);
    var consultas = 0;
    final resolver = AudioStreamResolver(
      httpClient: red,
      enableYtDlpFallback: false,
      playerPostFn: (_, _, _, _, _) async {
        consultas++;
        return {
          'playabilityStatus': {
            'status': 'LOGIN_REQUIRED',
            'reason': 'Sign in to confirm you’re not a bot',
          },
        };
      },
    );
    addTearDown(resolver.dispose);
    final audio = _Motor();
    final motor = MotorFree(audio: audio, youtube: youtube);
    addTearDown(motor.dispose);
    bool? sonando;
    String? pista;
    final backend = LocalFallbackBackend(
      api: api,
      config: config,
      catalog: api.catalog,
      matcher: matcher,
      streamResolver: resolver,
      sidecar: motor,
      youtube: youtube,
      onEstado: ({
        track,
        limpiarTrack = false,
        isPlaying,
        progressMs,
        shuffle,
        smartShuffle,
        repeat,
        contextUri,
        limpiarContextUri = false,
        canSkipNext,
        canSkipPrevious,
        volume,
        queue,
      }) {
        sonando = isPlaying;
        pista = track?.id;
      },
      onError: (_) {},
    );
    addTearDown(backend.dispose);

    await backend.playLista(
      const ['spotify:track:t1', 'spotify:track:t2'],
      pistas: [_pista('t1'), _pista('t2')],
    );
    expect(consultas, 1);
    expect(audio.comandos.where((c) => c.startsWith('play:')), isEmpty);
    expect(paginas.single.rutas.single, contains('v=vid_t1'));

    paginas.single.estado = {'host': 'www.youtube.com', 'consentimiento': true};
    await pasar();
    expect(backend.accesoYouTube, AccesoYouTube.consentimiento);
    expect(sonando, isFalse);

    paginas.single.suena('vid_t1');
    await pasar();
    expect(backend.accesoYouTube, isNull);
    expect(sonando, isTrue);

    await backend.pause();
    expect(paginas.single.ordenes.last, contains('pauseVideo'));
    await backend.togglePlay();
    expect(paginas.single.ordenes.last, contains('playVideo'));

    paginas.single.suena('vid_t1', t: 180);
    paginas.single.estado['estado'] = 0;
    await pasar();
    expect(pista, 't2');
    expect(
      paginas.single.ordenes.where((o) => o.contains('loadVideoById("vid_t2"')),
      hasLength(1),
    );
    expect(consultas, 1, reason: 'No se repite una consulta ya rechazada');
  });

  test('sp_dc se reconoce con el nulo final que añade WebView2', () {
    expect(
      SpotifyWebAuth.extraerSpDcDeRaw(const [
        {'name': 'sp_t\u0000', 'value': 'x\u0000', 'domain': '.spotify.com\u0000'},
        {
          'name': 'sp_dc\u0000',
          'value': 'cookie\u0000',
          'domain': '.spotify.com\u0000',
        },
      ]),
      'cookie',
    );
  });

  test('recuperarSpDcGuardada no crea nada si no hay perfil y cierra la ventana',
      () async {
    final ventana = _Cookies();
    var creadas = 0;
    Future<Webview> crear(CreateConfiguration c) async {
      creadas++;
      expect(c.openHidden, isTrue);
      return ventana;
    }

    expect(
      await SpotifyWebAuth.recuperarSpDcGuardada(
        webviewFactory: crear,
        perfil: Directory('${tmp.path}/no_existe'),
      ),
      isNull,
    );
    expect(creadas, 0);
    await SpotifyWebAuth.recuperarSpDcGuardada(webviewFactory: crear, perfil: tmp);
    expect(creadas, 1);
    expect(ventana.cerrada, isTrue);
  });

  test('una biblioteca guardada sin sp_dc se renueva con la del perfil', () async {
    File('${tmp.path}/tokens.json').writeAsStringSync(jsonEncode({
      'mode': 'pkce',
      'modo_free': true,
      'refresh_token': 'r',
      'web_access_token': 'caducado',
      'web_expires_at': 1,
      'scope': '',
    }));
    var lecturas = 0;
    final cookies = <String?>[];
    final auth = SpotifyAuth(
      AppConfig(),
      directorio: tmp,
      cliente: MockClient((req) async {
        cookies.add(req.headers['Cookie']);
        return http.Response(
          jsonEncode({
            'accessToken': 'nuevo',
            'isAnonymous': false,
            'accessTokenExpirationTimestampMs': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
          }),
          200,
        );
      }),
      recuperarSpDc: () async {
        lecturas++;
        return 'guardada';
      },
    );
    await auth.loadStored();
    expect(await auth.webCatalogAccessToken(), 'nuevo');
    expect(await auth.webCatalogAccessToken(), 'nuevo');
    expect(lecturas, 1);
    expect(cookies, contains('sp_dc=guardada'));
    await auth.esperarEscriturasPendientes();
    final guardado = jsonDecode(File('${tmp.path}/tokens.json').readAsStringSync());
    expect(guardado['sp_dc'], 'guardada');
    expect(guardado['modo_free'], isTrue);
  });
}

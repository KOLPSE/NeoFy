import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/playback_backend.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/ultima_reproduccion.dart';
import 'package:neofy/core/volumen_local.dart';

import 'soporte/free_web.dart';

const _pista = Track(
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

class _Motor extends Fake implements PlaybackBackend, MotorConFundido {
  late PlayerController player;
  final List<double> ganancias = [];
  ({List<String> uris, int? posicionMs})? lista;
  int? posicionRetomada;
  double? gananciaAlSonar;

  /// Si es `false`, YouTube no da audio.
  bool suena = true;

  @override
  set ganancia(double valor) => ganancias.add(valor);
  @override
  AccesoYouTube? get accesoYouTube => null;

  void _empezar(int ms) {
    gananciaAlSonar = ganancias.last;
    if (!suena) return;
    player.aplicarEstadoFallback(
      track: _pista,
      isPlaying: true,
      progressMs: ms + 200,
    );
  }

  @override
  Future<void> playLista(
    List<String> uris, {
    int desde = 0,
    bool esInteligente = false,
    int? posicionMs,
    List<Track>? pistas,
  }) async {
    lista = (uris: uris, posicionMs: posicionMs);
    _empezar(posicionMs ?? 0);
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
    if (!autoPlay) return;
    posicionRetomada = positionMs;
    _empezar(positionMs);
  }

  @override
  void dispose() {}
}

(PlayerController, _Motor) _free() {
  final config = ConfigFreeTest();
  final motor = _Motor();
  final player = PlayerController(SpotifyApi(SpotifyAuth(config)), config)
    ..isPremium = false
    ..conectarFallbackBackend(motor);
  motor.player = player;
  addTearDown(player.dispose);
  return (player, motor);
}

const _en = Duration(milliseconds: 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la música baja sin saltos y el volumen elegido no cambia', () async {
    final (player, motor) = _free();
    final volumen = player.volumeShown;
    await player.fundir(a: 0, en: _en);
    expect(motor.ganancias.last, 0);
    expect(motor.ganancias.length, greaterThan(3));
    for (var i = 1; i < motor.ganancias.length; i++) {
      expect(motor.ganancias[i], lessThanOrEqualTo(motor.ganancias[i - 1]));
    }
    expect(player.volumeShown, volumen);
  });

  test('tras actualizar sigue en el mismo segundo, desde cero', () async {
    final (player, motor) = _free();
    const ultima = UltimaReproduccion(
      track: _pista,
      posicionMs: 42000,
      contextUri: 'spotify:playlist:p',
    );
    player.restaurar(ultima);
    await player.retomarConFundido(ultima, en: _en);
    expect(motor.posicionRetomada, 42000);
    expect(motor.gananciaAlSonar, 0);
    expect(motor.ganancias.last, 1);
  });

  test('sin playlist de origen recupera la cola', () async {
    final (player, motor) = _free();
    const ultima = UltimaReproduccion(
      track: _pista,
      posicionMs: 9000,
      uris: ['spotify:track:a', 'spotify:track:b'],
    );
    player.restaurar(ultima);
    await player.retomarConFundido(ultima, en: _en);
    expect(motor.lista?.uris, hasLength(2));
    expect(motor.lista?.posicionMs, 9000);
  });

  test('si no consigue sonar, el volumen vuelve igualmente', () async {
    final (player, motor) = _free();
    motor.suena = false;
    const ultima = UltimaReproduccion(track: _pista, posicionMs: 9000);
    player.restaurar(ultima);
    await player.retomarConFundido(ultima, en: _en);
    expect(player.state.isPlaying, isFalse);
    expect(motor.ganancias.last, 1);
  });

  test('si el usuario ya ha puesto algo, no lo interrumpe', () async {
    final (player, motor) = _free();
    const ultima = UltimaReproduccion(track: _pista, posicionMs: 9000);
    player
      ..restaurar(ultima)
      ..aplicarEstadoFallback(track: _pista, isPlaying: true, progressMs: 1);
    await player.retomarConFundido(ultima, en: _en);
    expect(motor.posicionRetomada, isNull);
    expect(motor.ganancias, isEmpty);
  });

  test('con Premium mueve el volumen del proceso de audio', () async {
    const canal = MethodChannel('prueba/volumen');
    final niveles = <int>[];
    final mensajero =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    mensajero.setMockMethodCallHandler(canal, (c) async {
      niveles.add((c.arguments as Map)['percent'] as int);
      return true;
    });
    addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
    final config = ConfigFreeTest();
    final player = PlayerController(
      SpotifyApi(SpotifyAuth(config)),
      config,
      volumenLocal: VolumenLocal(
        canal: canal,
        pidReproductor: () => 77,
        pactl: (args) async {
          if (args.first == 'list') {
            return 'Sink Input #5\n  application.name = "librespot"\n';
          }
          niveles.add(int.parse(args.last.replaceAll('%', '')));
          return '';
        },
      ),
    );
    addTearDown(player.dispose);
    await player.fundir(a: 0, en: _en);
    expect(niveles.last, 0);
    await player.fundir(a: 1, en: _en);
    expect(niveles.last, player.volumeShown);
  });
}

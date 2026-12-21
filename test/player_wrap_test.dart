import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/ultima_reproduccion.dart';

class _FakeConfig extends AppConfig {
  _FakeConfig() : super(initialVolume: 60);

  int guardados = 0;

  @override
  Future<void> save() async => guardados++;
}

class _AuthDePrueba extends SpotifyAuth {
  _AuthDePrueba(super.config);

  @override
  Future<String> accessToken() async => 'token-de-prueba';
}

class _FakeApi extends SpotifyApi {
  _FakeApi() : super(SpotifyAuth(AppConfig()));

  final List<String> llamadas = [];
  bool nextProhibido = false;
  bool traspasoProhibido = false;

  Playback? estadoRemoto;
  Future<Playback?> Function()? responderPlayback;

  List<Device> dispositivos = const [];

  @override
  Future<List<Device>> devices() async {
    llamadas.add('devices');
    return dispositivos;
  }

  @override
  Future<void> transfer(String deviceId, {bool play = false}) async {
    llamadas.add('transfer $deviceId play=$play');
    if (traspasoProhibido) throw ApiException(404, 'Device not found');
  }

  @override
  Future<Playback?> playbackState() async {
    llamadas.add('playbackState');
    if (responderPlayback case final responder?) return responder();
    return estadoRemoto;
  }

  @override
  Future<void> pause() async => llamadas.add('pause');

  @override
  Future<void> setVolume(int percent, {String? deviceId}) async =>
      llamadas.add('volume $percent');

  @override
  Future<void> next() async {
    llamadas.add('next');
    if (nextProhibido) throw ApiException(403, 'Player command failed: Restriction violated');
  }

  @override
  Future<void> previous() async => llamadas.add('previous');

  @override
  Future<void> seek(int positionMs) async => llamadas.add('seek $positionMs');

  @override
  Future<void> play({
    String? deviceId,
    String? contextUri,
    List<String>? uris,
    int? offsetPosition,
    String? offsetUri,
    int? positionMs,
  }) async {
    llamadas.add('play ${contextUri ?? uris} offset=${offsetUri ?? offsetPosition}'
        '${positionMs == null ? '' : ' pos=$positionMs'}');
  }
}

Playback _sonando({
  bool canSkipNext = true,
  bool canSkipPrevious = true,
  bool isPlaying = true,
  String? contextUri = 'spotify:playlist:abc',
  int progressMs = 1000,
}) =>
    Playback(
      track: const Track(
        id: '1',
        uri: 'spotify:track:1',
        name: 'Última',
        artists: 'Alguien',
        album: 'Disco',
        artSmall: null,
        artMedium: null,
        durationMs: 200000,
        isLocal: false,
      ),
      isPlaying: isPlaying,
      progressMs: progressMs,
      deviceId: 'dev',
      deviceName: 'NeoFy',
      volumePercent: 50,
      shuffle: false,
      repeat: 'off',
      contextUri: contextUri,
      canSkipNext: canSkipNext,
      canSkipPrevious: canSkipPrevious,
    );

void main() {
  late _FakeApi api;
  late _FakeConfig config;
  late PlayerController player;

  setUp(() {
    api = _FakeApi();
    config = _FakeConfig();
    player = PlayerController(api, config);
    addTearDown(player.dispose);
  });

  test('una cuenta gratuita puede cargar su perfil sin activar Spotify Connect', () async {
    player.state = _sonando();
    player.ourDeviceId = 'dev';
    player.aplicarPerfilSpotify({
      'id': 'usuario',
      'display_name': 'Mi cuenta',
      'product': 'free',
    });

    player.start();
    expect(await player.resolveDevice(), isFalse);
    await player.ensurePausedAtStartup();
    await player.playTrack('spotify:track:1');
    await player.playContext('spotify:playlist:abc');
    await player.playLista(['spotify:track:1']);
    await player.togglePlay();
    await player.next();
    await player.seek(12000);
    await player.setVolume(35);
    await player.addToQueue('spotify:track:1');

    expect(player.currentUserId, 'usuario');
    expect(player.currentDisplayName, 'Mi cuenta');
    expect(player.ourDeviceId, isNull);
    expect(player.state.track, isNull);
    expect(player.posicionActualMs, 0);
    expect(api.llamadas, isEmpty);
    expect(config.guardados, 0);
  });

  group('Playback.fromJson y disallows', () {
    test('la última canción de la lista sale sin siguiente', () {
      final pb = Playback.fromJson({
        'is_playing': true,
        'item': {'uri': 'spotify:track:1', 'name': 'X', 'duration_ms': 1000},
        'context': {'uri': 'spotify:playlist:abc'},
        'actions': {
          'disallows': {'skipping_next': true, 'toggling_repeat_context': true},
        },
      });

      expect(pb.canSkipNext, isFalse);
      expect(pb.canSkipPrevious, isTrue);
    });

    test('sin bloque actions se asume que se puede saltar', () {
      final pb = Playback.fromJson({'is_playing': true});
      expect(pb.canSkipNext, isTrue);
      expect(pb.canSkipPrevious, isTrue);
    });

    test('la clave de anterior es skipping_prev, abreviada', () {
      final pb = Playback.fromJson({
        'actions': {
          'disallows': {'skipping_prev': true},
        },
      });
      expect(pb.canSkipPrevious, isFalse);
    });
  });

  group('next() al final de la lista', () {
    test('da la vuelta a la primera en vez de parar la música', () async {
      player.state = _sonando(canSkipNext: false);
      await player.next();

      expect(api.llamadas, ['play spotify:playlist:abc offset=0']);
    });

    test('en mitad de la lista sigue siendo un salto normal', () async {
      player.state = _sonando();
      await player.next();

      expect(api.llamadas, ['next']);
    });

    test('si Spotify contesta 403, también da la vuelta', () async {
      api.nextProhibido = true;
      player.state = _sonando();
      await player.next();

      expect(api.llamadas, ['next', 'play spotify:playlist:abc offset=0']);
      expect(player.lastError, isNull);
    });

    test('una canción suelta no tiene lista a la que volver', () async {
      player.state = _sonando(canSkipNext: false, contextUri: null);
      await player.next();

      expect(api.llamadas, ['next']);
    });
  });

  group('tiras de la portada', () {
    test('al pulsar una empieza la cola por la canción elegida', () async {
      await player.playLista(
        const ['spotify:track:a', 'spotify:track:b', 'spotify:track:c'],
        desde: 1,
      );

      expect(api.llamadas,
          ['play [spotify:track:b, spotify:track:c] offset=null']);
    });

    test('al final de la tira, siguiente vuelve a la primera', () async {
      await player.playLista(
        const ['spotify:track:a', 'spotify:track:b'],
        desde: 1,
      );
      api.llamadas.clear();

      player.state = _sonando(canSkipNext: false, contextUri: null);
      await player.next();

      expect(
        api.llamadas,
        ['play [spotify:track:a, spotify:track:b] offset=null'],
      );
    });

    test('Spotify recibe una cola sin offset y una playlist con offset', () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final reproductor = PlayerController(
        SpotifyApi(_AuthDePrueba(config), cliente: cliente),
        config,
      );
      addTearDown(reproductor.dispose);
      await reproductor.playLista(
        const ['spotify:track:a', 'spotify:track:b', 'spotify:track:c'],
        desde: 1,
        posicionMs: 1500,
      );
      await reproductor.playContext('spotify:playlist:abc', offset: 2);

      expect(
        peticiones.map((p) => p.url.path),
        List.filled(2, '/v1/me/player/play'),
      );
      expect(jsonDecode(peticiones[0].body), {
        'uris': ['spotify:track:b', 'spotify:track:c'],
        'position_ms': 1500,
      });
      expect(jsonDecode(peticiones[1].body), {
        'context_uri': 'spotify:playlist:abc',
        'offset': {'position': 2},
      });
    });

    test('si Connect rechaza la cola, reproduce la pista elegida en su álbum',
        () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        if (peticion.method == 'GET') {
          return http.Response(
            '{"uri":"spotify:track:b","album":{"uri":"spotify:album:disco"}}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        if (peticiones.length == 1) {
          return http.Response(
            '{"error":{"message":"Player command failed: Restriction violated"}}',
            403,
          );
        }
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final reproductor = PlayerController(
        SpotifyApi(_AuthDePrueba(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playLista(
        const ['spotify:track:a', 'spotify:track:b', 'spotify:track:c'],
        desde: 1,
        posicionMs: 1500,
      );

      expect(peticiones.map((p) => p.url.path), [
        '/v1/me/player/play',
        '/v1/tracks/b',
        '/v1/me/player/play',
      ]);
      expect(peticiones.last.url.queryParameters['device_id'], 'dev');
      expect(jsonDecode(peticiones.last.body), {
        'context_uri': 'spotify:album:disco',
        'offset': {'uri': 'spotify:track:b'},
        'position_ms': 1500,
      });
      expect(reproductor.lastError, isNull);
    });

    test('tras respaldo en álbum, siguiente y anterior respetan el orden de la lista',
        () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        if (peticion.method == 'GET') {
          final id = peticion.url.pathSegments.last;
          return http.Response(
            '{"uri":"spotify:track:$id","album":{"uri":"spotify:album:disco_$id"}}',
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        final cuerpo = peticion.body.isEmpty
            ? const <String, dynamic>{}
            : jsonDecode(peticion.body) as Map<String, dynamic>;
        if (cuerpo.containsKey('uris')) {
          return http.Response(
            '{"error":{"message":"Player command failed: Restriction violated"}}',
            403,
          );
        }
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final reproductor = PlayerController(
        SpotifyApi(_AuthDePrueba(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playLista(
        const ['spotify:track:a', 'spotify:track:b', 'spotify:track:c'],
        desde: 1,
      );
      peticiones.clear();

      // Siguiente debe ir a 'c' (siguiente de la lista), nunca a POST /next del álbum.
      await reproductor.next();
      expect(peticiones.any((p) => p.url.path == '/v1/me/player/next'), isFalse);
      expect(jsonDecode(peticiones.last.body), {
        'context_uri': 'spotify:album:disco_c',
        'offset': {'uri': 'spotify:track:c'},
      });

      peticiones.clear();
      // Anterior debe volver a 'b' (anterior de la lista).
      await reproductor.previous();
      expect(peticiones.any((p) => p.url.path == '/v1/me/player/previous'), isFalse);
      expect(jsonDecode(peticiones.last.body), {
        'context_uri': 'spotify:album:disco_b',
        'offset': {'uri': 'spotify:track:b'},
      });
    });

    test('playContext usa offsetUri y cae a offset position si la API devuelve 400',
        () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        if (peticiones.length == 1) {
          return http.Response(
            '{"error":{"message":"Invalid offset"}}',
            400,
          );
        }
        return http.Response('', 204);
      });
      addTearDown(cliente.close);
      final reproductor = PlayerController(
        SpotifyApi(_AuthDePrueba(config), cliente: cliente),
        config,
      )..ourDeviceId = 'dev';
      addTearDown(reproductor.dispose);

      await reproductor.playContext(
        'spotify:user:yo:collection',
        offset: 4,
        offsetUri: 'spotify:track:cuatro',
      );

      expect(peticiones, hasLength(2));
      expect(jsonDecode(peticiones[0].body), {
        'context_uri': 'spotify:user:yo:collection',
        'offset': {'uri': 'spotify:track:cuatro'},
      });
      expect(jsonDecode(peticiones[1].body), {
        'context_uri': 'spotify:user:yo:collection',
        'offset': {'position': 4},
      });
    });

    test('un 403 de permisos conserva el aviso sin reintentar', () async {
      final peticiones = <http.Request>[];
      final cliente = MockClient((peticion) async {
        peticiones.add(peticion);
        return http.Response(
          '{"error":{"message":"Insufficient client scope"}}',
          403,
        );
      });
      addTearDown(cliente.close);
      final reproductor = PlayerController(
        SpotifyApi(_AuthDePrueba(config), cliente: cliente),
        config,
      );
      addTearDown(reproductor.dispose);

      await reproductor.playTrack('spotify:track:b');

      expect(peticiones, hasLength(1));
      expect(reproductor.lastError, contains('Insufficient client scope'));
    });

    test('poner una cancion suelta despues olvida la tira', () async {
      await player.playLista(const ['spotify:track:a', 'spotify:track:b']);
      await player.playTrack('spotify:track:z');
      api.llamadas.clear();

      player.state = _sonando(canSkipNext: false, contextUri: null);
      await player.next();

      expect(api.llamadas, ['next']);
    });

    test('poner una playlist despues tambien la olvida', () async {
      await player.playLista(const ['spotify:track:a']);
      await player.playContext('spotify:playlist:abc');
      api.llamadas.clear();

      player.state = _sonando(canSkipNext: false, contextUri: null);
      await player.next();

      expect(api.llamadas, ['play spotify:playlist:abc offset=0']);
    });
  });

  test('el contexto sobrevive a que la reproducción se acabe', () async {
    await player.playContext('spotify:user:usuario:collection');
    api.llamadas.clear();

    player.state = Playback.empty;
    await player.togglePlay();

    expect(api.llamadas, ['play spotify:user:usuario:collection offset=0']);
  });

  test('previous en la primera canción reinicia en vez de dar error', () async {
    player.state = _sonando(canSkipPrevious: false);
    await player.previous();

    expect(api.llamadas, ['seek 0']);
  });

  group('saltar estando en pausa', () {
    test('siguiente reanuda: nadie salta de canción para no oírla', () async {
      player.state = _sonando(isPlaying: false);
      await player.next();

      expect(api.llamadas, ['next', 'play null offset=null']);
      expect(player.state.isPlaying, isTrue);
    });

    test('anterior también', () async {
      player.state = _sonando(isPlaying: false);
      await player.previous();

      expect(api.llamadas, ['previous', 'play null offset=null']);
    });

    test('sonando ya, no se manda un play de más', () async {
      player.state = _sonando();
      await player.next();

      expect(api.llamadas, ['next']);
    });
  });

  group('arranque', () {
    test('lo que venía sonando de la sesión anterior se pausa', () async {
      api.estadoRemoto = _sonando();
      await player.ensurePausedAtStartup();

      expect(api.llamadas, ['playbackState', 'pause']);
      expect(player.state.isPlaying, isFalse);
      expect(player.state.track, isNotNull);
    });

    test('si ya estaba parado no se toca nada', () async {
      api.estadoRemoto = _sonando(isPlaying: false);
      await player.ensurePausedAtStartup();

      expect(api.llamadas, ['playbackState']);
    });

    test('lo que ha puesto el usuario no se pausa, aunque librespot tarde',
        () async {
      player.ourDeviceId = 'dev';
      await player.playContext('spotify:playlist:abc');
      api.llamadas.clear();

      api.estadoRemoto = _sonando();
      await player.ensurePausedAtStartup();

      expect(api.llamadas, isEmpty);
    });
  });

  group('reinicio del audio', () {
    Device neofy(String id) =>
        Device(id: id, name: kDeviceName, isActive: false, volumePercent: 50);

    test('el equipo se reconoce al reiniciar aunque conserve su identificador',
        () async {
      player.ourDeviceId = 'mismo';
      player.olvidarDispositivo();
      api.dispositivos = [];
      expect(await player.resolveDevice(transfer: false), isFalse);

      api.dispositivos = [neofy('mismo')];
      expect(await player.resolveDevice(transfer: false), isTrue);
      expect(player.ourDeviceId, 'mismo');
    });

    test('tras un corte largo librespot se sigue intentando arrancar', () {
      expect(LibrespotManager.esperaDeReintento(0), const Duration(seconds: 1));
      expect(LibrespotManager.esperaDeReintento(4), const Duration(seconds: 16));
      expect(LibrespotManager.esperaDeReintento(50), const Duration(minutes: 1));
    });

    test('la canción se retoma donde iba, no donde crea Spotify', () async {
      player.state = _sonando();
      player.progressMs.value = 42000;
      final antes = player.instantanea();

      player.ourDeviceId = 'nuevo';
      await player.retomar(antes);

      expect(api.llamadas, ['transfer nuevo play=true', 'seek 42000']);
    });

    test('lo que estaba en pausa no se pone a sonar solo', () async {
      player.state = _sonando(isPlaying: false);
      player.progressMs.value = 42000;
      final antes = player.instantanea();

      player.ourDeviceId = 'nuevo';
      await player.retomar(antes);

      expect(api.llamadas, ['transfer nuevo play=false']);
    });

    test('si el traspaso no cuaja, se rearranca la lista por esa canción',
        () async {
      api.traspasoProhibido = true;
      player.state = _sonando();
      player.progressMs.value = 42000;
      final antes = player.instantanea();

      player.ourDeviceId = 'nuevo';
      await player.retomar(antes);

      expect(api.llamadas, [
        'transfer nuevo play=true',
        'play spotify:playlist:abc offset=spotify:track:1 pos=42000',
      ]);
    });

    test('una canción suelta se rearranca sola, sin contexto', () async {
      api.traspasoProhibido = true;
      player.state = _sonando(contextUri: null);
      player.progressMs.value = 1000;
      final antes = player.instantanea();

      player.ourDeviceId = 'nuevo';
      await player.retomar(antes);

      expect(api.llamadas, [
        'transfer nuevo play=true',
        'play [spotify:track:1] offset=null pos=1000',
      ]);
    });
  });

  group('lo último que sonó se recuerda entre sesiones', () {
    UltimaReproduccion guardada({
      String? contextUri = 'spotify:playlist:abc',
      List<String>? uris,
    }) =>
        UltimaReproduccion(
          track: _sonando().track!,
          posicionMs: 56000,
          contextUri: contextUri,
          uris: uris,
        );

    void abrirCon(UltimaReproduccion ultima) {
      player.restaurar(ultima);
      player.ourDeviceId = 'dev';
    }

    test('al abrir, la barra enseña la canción parada donde se dejó', () {
      abrirCon(guardada());

      expect(player.state.track?.name, 'Última');
      expect(player.state.isPlaying, isFalse);
      expect(player.progressMs.value, 56000);
      expect(player.contextUri, 'spotify:playlist:abc');
      expect(api.llamadas, isEmpty);
    });

    test('el play la retoma donde iba, sin tener que buscarla', () async {
      abrirCon(guardada());
      await player.togglePlay();

      expect(api.llamadas,
          ['play spotify:playlist:abc offset=spotify:track:1 pos=56000']);
      expect(player.state.isPlaying, isTrue);
      expect(player.hayAlgoPorRetomar, isFalse);
    });

    test('una canción suelta se retoma sin contexto', () async {
      abrirCon(guardada(contextUri: null));
      await player.togglePlay();

      expect(api.llamadas, ['play [spotify:track:1] offset=null pos=56000']);
    });

    test('una tira sin contexto se retoma con el resto de la cola', () async {
      abrirCon(guardada(
        contextUri: null,
        uris: const ['spotify:track:1', 'spotify:track:2'],
      ));
      await player.togglePlay();

      expect(api.llamadas,
          ['play [spotify:track:1, spotify:track:2] offset=null pos=56000']);
    });

    test('siguiente no salta al vacío: arranca lo guardado', () async {
      abrirCon(guardada());
      await player.next();

      expect(api.llamadas,
          ['play spotify:playlist:abc offset=spotify:track:1 pos=56000']);
    });

    test('mover la barra antes de darle al play cambia por dónde empieza',
        () async {
      abrirCon(guardada());
      await player.seek(90000);

      expect(api.llamadas, isEmpty);
      expect(player.progressMs.value, 90000);

      await player.togglePlay();
      expect(api.llamadas,
          ['play spotify:playlist:abc offset=spotify:track:1 pos=90000']);
    });

    test('poner otra cosa olvida lo guardado', () async {
      abrirCon(guardada());
      await player.playContext('spotify:album:otro');
      api.llamadas.clear();

      expect(player.hayAlgoPorRetomar, isFalse);
      await player.next();
      expect(api.llamadas, ['next', 'play null offset=null']);
    });

    test('el 204 de /me/player no borra lo restaurado de la barra', () async {
      abrirCon(guardada());
      api.estadoRemoto = null;

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(api.llamadas, contains('playbackState'));
      expect(player.state.track?.name, 'Última');
      expect(player.progressMs.value, 56000);
    });

    test('un 204 a mitad de sesión no borra la barra: el play retoma esa pista',
        () async {
      player.state = _sonando();
      player.progressMs.value = 56000;
      player.ourDeviceId = 'dev';
      api.estadoRemoto = null;

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(player.state.track?.name, 'Última');
      expect(player.state.isPlaying, isFalse);
      expect(player.hayAlgoPorRetomar, isTrue);
      expect(player.progressMs.value, 56000);

      api.llamadas.clear();
      await player.togglePlay();
      expect(api.llamadas,
          ['play spotify:playlist:abc offset=spotify:track:1 pos=56000']);
    });

    test('si Spotify sí sabe qué suena, manda Spotify', () async {
      abrirCon(guardada());
      api.estadoRemoto = _sonando();

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(player.hayAlgoPorRetomar, isFalse);
      expect(player.state.progressMs, 1000);
    });

    test('lo que se apunta para la próxima sesión es lo que suena ahora', () {
      player.state = _sonando();
      player.progressMs.value = 42000;

      final apunte = player.paraRecordar();
      expect(apunte, isNotNull);
      expect(apunte!.track.uri, 'spotify:track:1');
      expect(apunte.posicionMs, 42000);
      expect(apunte.contextUri, 'spotify:playlist:abc');
    });

    test('sin nada sonando no se apunta nada', () {
      expect(player.paraRecordar(), isNull);
    });
  });

  group('el sondeo no reinicia la canción a los pocos segundos', () {
    test('la API compensa el viaje de vuelta solo cuando suena', () async {
      var sonando = true;
      final cliente = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return http.Response(
          jsonEncode({
            'timestamp': 1,
            'progress_ms': 10000,
            'is_playing': sonando,
            'item': {'uri': 'spotify:track:1', 'name': 'X', 'duration_ms': 200000},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final remota = SpotifyApi(_AuthDePrueba(config), cliente: cliente);
      final activo = await remota.playbackState();
      expect(activo!.progressMs, inInclusiveRange(10020, 10450));
      sonando = false;
      expect((await remota.playbackState())!.progressMs, 10000);
    });

    test('una respuesta en vuelo conserva un salto que se hizo después', () async {
      final consultada = Completer<void>();
      final respuesta = Completer<Playback?>();
      api.responderPlayback = () {
        consultada.complete();
        return respuesta.future;
      };
      player.state = _sonando(isPlaying: false, progressMs: 40000);
      player.progressMs.value = 40000;
      player.start();
      await consultada.future.timeout(const Duration(seconds: 2));

      await player.seek(41500);
      respuesta.complete(_sonando(isPlaying: false, progressMs: 40000));
      await Future<void>.delayed(Duration.zero);
      expect(player.posicionActualMs, 41500);
      expect(player.progressMs.value, 41500);
    });

    test('una posición a 1500 ms del salto no se toma como confirmación', () async {
      player.state = _sonando(isPlaying: false, progressMs: 40000);
      api.estadoRemoto = _sonando(isPlaying: false, progressMs: 40000);
      await player.seek(41500);
      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(api.llamadas, contains('playbackState'));
      expect(player.posicionActualMs, 41500);
    });

    test('un progress_ms 0 espurio no tira la barra atrás y se corrige con seek',
        () async {
      player.state = _sonando();
      player.progressMs.value = 4000;
      player.ourDeviceId = 'dev';
      api.estadoRemoto = _sonando(progressMs: 0);

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(player.progressMs.value, greaterThanOrEqualTo(4000));
      expect(player.progressMs.value, lessThan(12000));
      final seeks = api.llamadas.where((c) => c.startsWith('seek')).toList();
      expect(seeks, hasLength(1));
      final ms = int.parse(seeks.single.split(' ').last);
      expect(ms, greaterThanOrEqualTo(4000));
      expect(ms, lessThan(12000));
    });

    test('un seek a 0 del usuario sí se acepta', () async {
      player.state = _sonando();
      player.ourDeviceId = 'dev';
      await player.seek(0);
      api.llamadas.clear();
      api.estadoRemoto = _sonando(progressMs: 0);

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(player.progressMs.value, lessThan(1500));
      expect(api.llamadas.where((c) => c.startsWith('seek')), isEmpty);
    });

    test('al terminar la pista el 0 del servidor sí es un bucle', () async {
      player.state = _sonando();
      player.progressMs.value = 199000;
      player.ourDeviceId = 'dev';
      api.estadoRemoto = _sonando(progressMs: 0);

      player.start();
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(player.progressMs.value, lessThan(1500));
      expect(api.llamadas.where((c) => c.startsWith('seek')), isEmpty);
    });
  });

  group('volumen', () {
    test('se recuerda para la próxima sesión', () async {
      await player.setVolume(37);

      expect(api.llamadas, ['volume 37']);
      expect(config.initialVolume, 37);
      expect(config.guardados, 1);
    });

    test('sin reproducción activa se enseña el último, no un 50 inventado',
        () async {
      config.initialVolume = 73;
      expect(player.state.volumePercent, isNull);
      expect(player.volumeShown, 73);
    });

    test('con reproducción manda lo que diga Spotify', () async {
      player.state = _sonando();
      expect(player.volumeShown, 50);
    });

    test('silenciar guarda el volumen y el slider no se va a cero', () async {
      player.state = _sonando();
      await player.alternarMute();

      expect(player.muteado, isTrue);
      expect(player.volumeShown, 50);
      expect(api.llamadas, contains('volume 0'));
    });

    test('volver a pulsar restaura el volumen de antes', () async {
      player.state = _sonando();
      await player.alternarMute();
      await player.alternarMute();

      expect(player.muteado, isFalse);
      expect(player.volumeShown, 50);
      expect(api.llamadas, contains('volume 50'));
    });

    test('mover el volumen mientras está silenciado lo reactiva', () async {
      player.state = _sonando();
      await player.alternarMute();
      await player.setVolume(80);

      expect(player.muteado, isFalse);
      expect(player.volumeShown, 80);
    });
  });
}

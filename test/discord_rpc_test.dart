import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/discord_rpc.dart';
import 'package:neofy/core/models.dart';

Track _track({
  String id = '4cOdK2wGLETKBW3PvgPWqT',
  String name = 'Never Gonna Give You Up',
  String artists = 'Rick Astley',
  String album = 'Whenever You Need Somebody',
  String? artSmall = 'https://i.scdn.co/image/pequena',
  String? artMedium = 'https://i.scdn.co/image/mediana',
  int durationMs = 213573,
  bool isLocal = false,
}) =>
    Track(
      id: id,
      uri: 'spotify:track:$id',
      name: name,
      artists: artists,
      album: album,
      artSmall: artSmall,
      artMedium: artMedium,
      durationMs: durationMs,
      isLocal: isLocal,
    );

void main() {
  testWidgets('reconecta tras perder una conexión activa', (tester) async {
    final transporte = _FakeTransport();
    final rpc = DiscordRpc(transporte: transporte);
    addTearDown(rpc.stop);

    rpc.start('123456');
    await tester.pump();
    expect(rpc.conectado, isTrue);

    await transporte.desconectar();
    await tester.pump(const Duration(seconds: 15));
    expect(rpc.conectado, isTrue);
    await rpc.stop();
  });

  group('DiscordRpc.construirActividad', () {
    test('con pista y siguiente pista: details es el nombre, state lleva el artista y "Siguiente: …"', () {
      final pistaActual = _track(name: 'Bohemian Rhapsody', artists: 'Queen');
      final siguientePista = _track(name: 'Don\'t Stop Me Now', artists: 'Queen');

      final actividad = DiscordRpc.construirActividad(
        track: pistaActual,
        siguiente: siguientePista,
        sonando: true,
        progresoMs: 30000,
      );

      expect(actividad['details'], 'Bohemian Rhapsody');
      expect(actividad['state'], 'Queen · Siguiente: Don\'t Stop Me Now');
    });

    test('sin siguiente pista todavía: state solo lleva el artista, sin "Siguiente:"', () {
      final pistaActual = _track(name: 'Billie Jean', artists: 'Michael Jackson');

      final actividad = DiscordRpc.construirActividad(
        track: pistaActual,
        siguiente: null,
        sonando: true,
        progresoMs: 15000,
      );

      expect(actividad['details'], 'Billie Jean');
      expect(actividad['state'], 'Michael Jackson');
      expect(actividad['state'], isNot(contains('Siguiente:')));
    });

    test('el botón de GitLab siempre está presente con la URL correcta', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      final buttons = actividad['buttons'] as List<dynamic>;
      expect(buttons, isNotEmpty);
      expect(buttons.first['label'], 'GitLab');
      expect(buttons.first['url'], 'https://git.neogex.xyz/apps/neofy');
    });

    test('timestamps.start es coherente con el progreso pasado', () {
      final ahora = DateTime.now();
      const progresoMs = 45000;

      final actividad = DiscordRpc.construirActividad(
        track: _track(),
        siguiente: null,
        sonando: true,
        progresoMs: progresoMs,
        ahora: ahora,
      );

      final timestamps = actividad['timestamps'] as Map<String, dynamic>?;
      expect(timestamps, isNotNull);
      final start = timestamps!['start'] as int;
      expect(start, ahora.millisecondsSinceEpoch - progresoMs);
      expect(start, lessThan(DateTime.now().millisecondsSinceEpoch));
    });

    test('timestamps.end es start + duración, para que salga la barra de progreso', () {
      final ahora = DateTime.now();
      const progresoMs = 45000;
      const duracionMs = 213573;

      final actividad = DiscordRpc.construirActividad(
        track: _track(durationMs: duracionMs),
        siguiente: null,
        sonando: true,
        progresoMs: progresoMs,
        ahora: ahora,
      );

      final timestamps = actividad['timestamps'] as Map<String, dynamic>?;
      expect(timestamps, isNotNull);
      final start = timestamps!['start'] as int;
      final end = timestamps['end'] as int;
      expect(end, start + duracionMs);
    });

    test('cuando está en pausa, no incluye timestamps para no avanzar el tiempo', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(),
        siguiente: null,
        sonando: false,
        progresoMs: 45000,
      );

      expect(actividad['timestamps'], isNull);
    });

    test('large_image es la carátula real de la pista cuando está sonando', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(album: 'Whenever You Need Somebody'),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      final assets = actividad['assets'] as Map<String, dynamic>;
      expect(assets['large_image'], 'https://i.scdn.co/image/mediana');
      expect(assets['large_text'], 'Whenever You Need Somebody');
    });

    test('al pausar, large_image es el logo de NeoFy aunque la pista tenga carátula', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(artMedium: 'https://i.scdn.co/image/mediana'),
        siguiente: null,
        sonando: false,
        progresoMs: 45000,
      );

      final assets = actividad['assets'] as Map<String, dynamic>;
      expect(assets['large_image'], 'logo');
    });

    test('sin carátula (tema local), large_image se cae al logo subido', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(artSmall: null, artMedium: null),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      final assets = actividad['assets'] as Map<String, dynamic>;
      expect(assets['large_image'], 'logo');
    });

    test('small_image es siempre el logo de NeoFy, la esquina no depende de la carátula', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      final assets = actividad['assets'] as Map<String, dynamic>;
      expect(assets['small_image'], 'logo');
      expect(assets['small_text'], 'git.neogex.xyz/apps/neofy');
    });

    test('tipo de actividad 2 (Escuchando), no 0 (Jugando)', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      expect(actividad['type'], 2);
    });

    test('con pista de Spotify normal incluye sync_id y flags para enlace con Spotify', () {
      final actividad = DiscordRpc.construirActividad(
        track: _track(id: '4cOdK2wGLETKBW3PvgPWqT', isLocal: false),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      expect(actividad['sync_id'], '4cOdK2wGLETKBW3PvgPWqT');
      expect(actividad['flags'], 48);
    });

    test('con tema local o sin ID de Spotify, ni sync_id ni flags aparecen en el mapa', () {
      final actividadLocal = DiscordRpc.construirActividad(
        track: _track(id: 'local-123', isLocal: true),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      expect(actividadLocal.containsKey('sync_id'), isFalse);
      expect(actividadLocal.containsKey('flags'), isFalse);

      final actividadSinId = DiscordRpc.construirActividad(
        track: _track(id: '', isLocal: false),
        siguiente: null,
        sonando: true,
        progresoMs: 0,
      );

      expect(actividadSinId.containsKey('sync_id'), isFalse);
      expect(actividadSinId.containsKey('flags'), isFalse);
    });
  });

  group('DiscordRpc.construirPayloadSetActivity', () {
    test('construye estructura válida para SET_ACTIVITY con actividad', () {
      final payload = DiscordRpc.construirPayloadSetActivity(
        pid: 1234,
        nonce: 'nonce-1',
        activity: {'details': 'Test'},
      );

      expect(payload['cmd'], 'SET_ACTIVITY');
      expect(payload['nonce'], 'nonce-1');
      expect(payload['args'], {
        'pid': 1234,
        'activity': {'details': 'Test'},
      });
    });

    test('permite activity null para limpiar la presencia', () {
      final payload = DiscordRpc.construirPayloadSetActivity(
        pid: 1234,
        nonce: 'nonce-2',
        activity: null,
      );

      expect(payload['cmd'], 'SET_ACTIVITY');
      expect(payload['nonce'], 'nonce-2');
      expect(payload['args'], {
        'pid': 1234,
        'activity': null,
      });
    });
  });

  group('DiscordRpc.empaquetar', () {
    test('empaqueta opcode y longitud little endian con payload UTF-8', () {
      const jsonStr = '{"v":1}';
      final bytes = DiscordRpc.empaquetar(0, jsonStr);

      expect(bytes.length, 8 + utf8.encode(jsonStr).length);

      final data = ByteData.sublistView(bytes);
      expect(data.getUint32(0, Endian.little), 0);
      expect(data.getUint32(4, Endian.little), utf8.encode(jsonStr).length);

      final payloadDecoded = utf8.decode(bytes.sublist(8));
      expect(payloadDecoded, jsonStr);
    });
  });

  group('DiscordRpc: no reenviar por deriva de posición', () {
    test('la misma pista no reenvía aunque cambie el progreso; una pista nueva sí', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(transporte: transporte, agrupar: Duration.zero);
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: true, progresoMs: 1000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      final tras1a = transporte.envios;
      expect(tras1a, greaterThan(0));

      rpc.actualizarActividad(
          track: pista, sonando: true, progresoMs: 1900, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, tras1a);

      final otraPista = _track(id: 'otra-cancion', name: 'Otra canción');
      rpc.actualizarActividad(
          track: otraPista, sonando: true, progresoMs: 0, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, greaterThan(tras1a));

      await rpc.stop();
    });
  });

  group('DiscordRpc: el perfil cambia en menos de un segundo', () {
    Map<String, dynamic> actividad(_FakeTransport t, [int? i]) =>
        (jsonDecode(i == null ? t.payloads.last : t.payloads[i])
            as Map<String, dynamic>)['args']['activity'] as Map<String, dynamic>;

    Future<(DiscordRpc, _FakeTransport, void Function(Track, bool, int))> montar(
      WidgetTester tester,
    ) async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        reloj: () => tester.binding.clock.now(),
      );
      rpc.start('123456');
      await tester.pump();
      void poner(Track t, bool sonando, int ms) => rpc.actualizarActividad(
            track: t,
            sonando: sonando,
            progresoMs: ms,
            obtenerCola: () async => [_track(id: 'sig', name: 'Después')],
          );
      return (rpc, transporte, poner);
    }

    testWidgets('un cambio de canción es un solo envío, ya con la siguiente',
        (tester) async {
      final (rpc, transporte, poner) = await montar(tester);
      poner(_track(), true, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(transporte.envios, 1);

      // Así llega de verdad: parada mientras carga y luego sonando.
      final otra = _track(id: 'otra', name: 'Otra');
      poner(otra, false, 0);
      await tester.pump(const Duration(milliseconds: 100));
      poner(otra, true, 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(transporte.envios, 2);
      expect(actividad(transporte)['details'], 'Otra');
      expect(actividad(transporte)['state'], contains('Siguiente: Después'));
      expect(actividad(transporte)['timestamps'], isNotNull);
      await rpc.stop();
    });

    testWidgets('si tarda en cargar se enseña igual, y en pausa si no arranca',
        (tester) async {
      final (rpc, transporte, poner) = await montar(tester);
      poner(_track(), true, 0);
      await tester.pump(const Duration(seconds: 1));
      poner(_track(id: 'otra', name: 'Otra'), false, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(actividad(transporte)['details'], 'Otra');
      expect(actividad(transporte)['timestamps'], isNotNull);
      await tester.pump(const Duration(seconds: 2));
      expect(actividad(transporte)['timestamps'], isNull);
      await rpc.stop();
    });

    testWidgets('pasando canciones deprisa no agota los envíos de Discord',
        (tester) async {
      final (rpc, transporte, poner) = await montar(tester);
      for (var i = 0; i < 12; i++) {
        poner(_track(id: 'c$i', name: 'Canción $i'), true, 0);
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(actividad(transporte)['details'], 'Canción 11');
      expect(transporte.envios, lessThanOrEqualTo(5));
      await rpc.stop();
    });

    testWidgets('al adelantar la canción se corrige el tiempo', (tester) async {
      final (rpc, transporte, poner) = await montar(tester);
      poner(_track(), true, 0);
      await tester.pump(const Duration(seconds: 1));
      final antes = actividad(transporte)['timestamps']['start'] as int;
      poner(_track(), true, 61000);
      await tester.pump(const Duration(seconds: 1));
      expect(transporte.envios, 2);
      expect(antes - (actividad(transporte)['timestamps']['start'] as int), 60000);
      await rpc.stop();
    });

    testWidgets('tras la pausa larga no reaparece sola', (tester) async {
      final (rpc, transporte, poner) = await montar(tester);
      poner(_track(), true, 0);
      await tester.pump(const Duration(seconds: 1));
      poner(_track(), false, 1000);
      await tester.pump(const Duration(minutes: 6));
      final envios = transporte.envios;
      poner(_track(), false, 1000);
      await tester.pump(const Duration(seconds: 2));
      expect(transporte.envios, envios);
      poner(_track(), true, 1000);
      await tester.pump(const Duration(seconds: 1));
      expect(actividad(transporte)['details'], _track().name);
      await rpc.stop();
    });
  });

  group('DiscordRpc: timeout y comportamiento en pausa', () {
    test('al pausar, se limpia la presencia tras el timeout de pausa', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        agrupar: Duration.zero,
        timeoutPausa: const Duration(milliseconds: 30),
      );
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: true, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 2);

      final payloadPausa = jsonDecode(transporte.payloads.last) as Map<String, dynamic>;
      final activityPausa = (payloadPausa['args'] as Map<String, dynamic>)['activity'] as Map<String, dynamic>;
      expect((activityPausa['assets'] as Map<String, dynamic>)['large_image'], 'logo');

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(transporte.envios, 2);

      await Future<void>.delayed(const Duration(milliseconds: 35));
      expect(transporte.envios, 3);
      final payloadLimpio = jsonDecode(transporte.payloads.last) as Map<String, dynamic>;
      expect((payloadLimpio['args'] as Map<String, dynamic>)['activity'], isNull);

      await rpc.stop();
    });

    test('si vuelve a sonar antes del timeout de pausa, el temporizador se cancela', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        agrupar: Duration.zero,
        timeoutPausa: const Duration(milliseconds: 40),
      );
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: true, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 2);

      await Future<void>.delayed(const Duration(milliseconds: 15));
      rpc.actualizarActividad(
          track: pista, sonando: true, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 3);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(transporte.envios, 3);
      final payloadActual = jsonDecode(transporte.payloads.last) as Map<String, dynamic>;
      expect((payloadActual['args'] as Map<String, dynamic>)['activity'], isNotNull);

      await rpc.stop();
    });

    test('actualizaciones intermedias durante la pausa no reinician el temporizador', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        agrupar: Duration.zero,
        timeoutPausa: const Duration(milliseconds: 500),
      );
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      await Future<void>.delayed(const Duration(milliseconds: 150));
      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(transporte.envios, 2);
      final payloadLimpio = jsonDecode(transporte.payloads.last) as Map<String, dynamic>;
      expect((payloadLimpio['args'] as Map<String, dynamic>)['activity'], isNull);

      await rpc.stop();
    });

    test('cuando track pasa a null, se cancela el timer de pausa y se limpia', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        agrupar: Duration.zero,
        timeoutPausa: const Duration(milliseconds: 40),
      );
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      rpc.actualizarActividad(
          track: null, sonando: false, progresoMs: 0, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 2);
      final payloadLimpio = jsonDecode(transporte.payloads.last) as Map<String, dynamic>;
      expect((payloadLimpio['args'] as Map<String, dynamic>)['activity'], isNull);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(transporte.envios, 2);

      await rpc.stop();
    });

    test('stop() cancela el timer de pausa y no envía nada tras expirar', () async {
      final transporte = _FakeTransport();
      final rpc = DiscordRpc(
        transporte: transporte,
        agrupar: Duration.zero,
        timeoutPausa: const Duration(milliseconds: 40),
      );
      Future<List<Track>> colaVacia() async => const [];

      rpc.start('123456');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final pista = _track();
      rpc.actualizarActividad(
          track: pista, sonando: false, progresoMs: 10000, obtenerCola: colaVacia);
      await Future<void>.delayed(Duration.zero);
      expect(transporte.envios, 1);

      await rpc.stop();
      final enviosTrasStop = transporte.envios;

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(transporte.envios, enviosTrasStop);
    });
  });
}

class _FakeTransport implements DiscordTransport {
  bool _conectado = false;
  int envios = 0;
  final List<String> payloads = [];

  @override
  bool get conectado => _conectado;

  @override
  Future<bool> conectar(String clientId) async {
    _conectado = true;
    return true;
  }

  @override
  Future<bool> enviar(int opcode, String jsonStr) async {
    envios++;
    payloads.add(jsonStr);
    return true;
  }

  @override
  void atender() {}

  @override
  Future<void> desconectar() async {
    _conectado = false;
  }
}

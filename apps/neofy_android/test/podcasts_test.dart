import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/core/canal.dart';
import 'package:neofy_android/core/libre.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/web_api.dart';
import 'package:neofy_android/core/youtube.dart' show pistaDe;
import 'package:neofy_core/audio_stream_resolver.dart';
import 'package:neofy_core/podcast_matcher.dart';
import 'package:neofy_core/podcasts.dart';

const _hora = 3600000;
String _uri(int n) => 'spotify:episode:e$n';
Item _episodio(int n) => Item(
  uri: _uri(n),
  id: 'e$n',
  tipo: 'episode',
  nombre: 'Episodio $n',
  subtitulo: 'La hora azul',
  duracionMs: 4 * _hora,
);

ResolvedAudioStream _audio(String id, {bool caducada = false}) => ResolvedAudioStream(
  videoId: 'v$id',
  url: 'https://audio.test/$id',
  mimeType: 'audio/mp4',
  bitrate: 128000,
  expiresAt: DateTime.now().add(Duration(hours: caducada ? -1 : 5)),
  userAgent: 'agente',
  clientName: 'VISIONOS',
);

/// Motor de verdad con el lado nativo y YouTube de mentira.
class _Banco {
  _Banco({this.cuenta = 'free', this.sinAudio = const {}, this.dudosos = const {}}) {
    motor
      ..progreso = progreso
      ..procesar({'t': 'cuenta', 'tipo': cuenta})
      ..libre = libre;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('neofy/engine'),
      (m) => _nativo(m.method, (m.arguments as Map?)?.cast<String, Object?>() ?? const {}),
    );
  }

  final String cuenta;
  final Set<String> sinAudio;
  final Set<String> dudosos;
  bool sinRed = false;
  final motor = Motor();
  final progreso = ProgresoPodcasts();
  final cargas = <Map<String, Object?>>[];
  final siguientes = <Object?>[];
  final spotify = <(String, String)>[];
  final avisos = <(String, bool)>[];
  final terminados = <String>[];
  bool externo = false;
  final renovadas = <bool>[];

  Future<Object?> _nativo(String m, [Map<String, Object?> a = const {}]) async {
    switch (m) {
      case 'yt.cargar':
        cargas.add(a);
      case 'yt.siguiente':
        siguientes.add(a);
      case 'yt.seguir':
        return true;
      case 'externo':
        externo = a['v'] == true;
      case 'comando':
        spotify.add((a['cmd']! as String, a['arg']! as String));
      case 'publicar':
        motor.procesar(jsonDecode(a['json']! as String) as Map<String, dynamic>);
    }
    return null;
  }

  late final libre = ReproductorLibre(
    nativo: _nativo,
    buscar: (p, {excluir = const {}, renovar = false}) async {
      if (sinRed) throw const YouTubeNoResponde();
      renovadas.add(renovar);
      return sinAudio.contains(p.id) ? null : _audio(p.id);
    },
    ficha: (u) async => _episodio(int.parse(u.split(':e').last)),
    lista: (c) => Stream.fromIterable([
      [_episodio(1), _episodio(2)],
      [_episodio(3)],
    ]),
    progreso: progreso,
    programaDe: (_) async => 'spotify:show:s0',
    estadoDe: (u) => dudosos.contains(u) ? EstadoEpisodio.dudoso : EstadoEpisodio.noEsta,
    sinAudio: (e, {required dudoso}) => avisos.add((e.id, dudoso)),
    alTerminar: (e) => terminados.add(e.id),
    esperas: const [0, 0, 0],
  );

  Future<void> avisa(String e, {int pos = 0, int codigo = 0, int dur = 4 * _hora}) =>
      libre.evento({'t': 'yt', 'e': e, 'pos': pos, 'codigo': codigo, 'dur': dur, 'id': cargas.last['id']});
  String get suena => '${cargas.last['url']}'.split('/').last;
}

Future<void> _espera() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => podcastsDePrueba = true);
  tearDown(() => podcastsDePrueba = null);

  test('un episodio sigue donde se dejó y al acabar pasa al siguiente del programa', () async {
    final b = _Banco();
    b.progreso.anotar(pistaDe(_episodio(1)), _hora);
    await b.motor.reproducirContexto('spotify:show:s0', desde: _episodio(1).comoPista);
    await _espera();
    expect((b.suena, b.cargas.last['ms']), ('e1', _hora));
    await b.avisa('sonando', pos: _hora);
    expect(b.siguientes, isEmpty, reason: 'la dirección caducaría antes de llegar');

    await b.avisa('fin', pos: 4 * _hora);
    await _espera();
    expect(b.suena, 'e2');
    expect(b.cargas.last['ms'], 0);
    expect(b.progreso.escuchado(_uri(1)), isTrue);
    expect(b.terminados, ['e1']);
  });

  test('abierto suelto continúa con los que van detrás en su programa', () async {
    final b = _Banco();
    await b.motor.reproducirPistas([_uri(2)]);
    await _espera();
    await b.avisa('fin', pos: 4 * _hora);
    await _espera();
    expect(b.suena, 'e3');
  });

  test('un corte a mitad pide otra dirección y sigue en el mismo segundo', () async {
    final b = _Banco();
    await b.motor.reproducirContexto('spotify:show:s0');
    await _espera();
    for (final punto in [_hora, 2 * _hora, 3 * _hora]) {
      await b.avisa('sonando', pos: punto - 60000);
      await b.avisa('error', pos: punto, codigo: 403);
      expect((b.suena, b.cargas.last['ms']), ('e1', punto));
      expect(b.renovadas.last, isTrue);
    }
    // Un final a falta de media hora es otro corte.
    await b.avisa('sonando', pos: 3 * _hora);
    await b.avisa('fin', pos: 3 * _hora + _hora ~/ 2);
    expect((b.suena, b.cargas.last['ms']), ('e1', 3 * _hora + _hora ~/ 2));
    expect(b.progreso.escuchado(_uri(1)), isFalse);
  });

  test('sin red se queda en pausa en su minuto, sin saltar de episodio', () async {
    final b = _Banco();
    await b.motor.reproducirContexto('spotify:show:s0');
    await _espera();
    await b.avisa('sonando', pos: _hora);
    b.sinRed = true;
    await b.avisa('error', pos: _hora + 1000);
    expect(b.motor.estado, EstadoReproduccion.pausado);
    expect(b.motor.posicionMs, _hora + 1000);
    expect(b.motor.pista?.uri, _uri(1));
    expect(b.motor.error, contains('Pulsa reproducir para seguir donde estaba'));
    b.sinRed = false;
    await b.motor.comando('play');
    expect((b.suena, b.cargas.last['ms']), ('e1', _hora + 1000));
  });

  test('si no está en YouTube lo dice, y con dudas pide elegir', () async {
    final b = _Banco(sinAudio: {'e1', 'e3'}, dudosos: {_uri(3)});
    await b.motor.reproducirContexto('spotify:show:s0');
    await _espera();
    await b.motor.reproducirContexto('spotify:show:s0', desde: _episodio(3).comoPista);
    await _espera();
    expect(b.avisos, [('e1', false), ('e3', true)]);
    expect(b.cargas, isEmpty);
    expect(b.motor.pista?.uri, _uri(3));
  });

  test('la velocidad solo cambia los episodios y cuenta en el minuto', () async {
    final b = _Banco();
    await b.motor.fijarVelocidad(2);
    await b.motor.reproducirContexto('spotify:show:s0');
    await _espera();
    expect(b.cargas.last['vel'], 2.0);
    await b.avisa('sonando', pos: 10000);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(b.motor.posicionMs, inInclusiveRange(10550, 11400));
  });

  test('con Premium, el que Spotify bloquea suena de YouTube y se vuelve a Spotify', () async {
    final b = _Banco(cuenta: 'premium');
    b.progreso.anotar(pistaDe(_episodio(1)), _hora);
    await b.motor.reproducirContexto('spotify:show:s0', desde: _episodio(1).comoPista);
    expect(b.spotify.last, ('cargar', 'spotify:show:s0#${_uri(1)}'));
    b.motor.procesar({'t': 'bloqueado', 'uri': _uri(1)});
    await _espera();
    expect(b.spotify.last, ('pausa', ''));
    expect((b.externo, b.motor.usaLibre, b.motor.sinPremium), (true, true, false));
    expect((b.suena, b.cargas.last['ms']), ('e1', _hora));

    await b.avisa('fin', pos: 4 * _hora);
    await _espera();
    expect(b.spotify.last, ('cargarPistas', '0|${_uri(2)},${_uri(3)}'));
    expect((b.externo, b.motor.usaLibre), (false, false));
    expect(b.cargas, hasLength(1));
  });

  test('con Premium, Spotify también sigue en el minuto guardado', () async {
    final b = _Banco(cuenta: 'premium');
    b.progreso.anotar(pistaDe(_episodio(2)), _hora);
    b.motor.procesar({'t': 'pista', 'uri': _uri(2), 'nombre': 'Episodio 2', 'artistas': 'La hora azul', 'dur': 4 * _hora});
    b.motor.procesar({'t': 'estado', 's': 'playing', 'pos': 0});
    await _espera();
    expect(b.spotify.last, ('posicion', '$_hora'));
    b.motor.procesar({'t': 'estado', 's': 'playing', 'pos': _hora});
    expect(b.spotify, hasLength(1));
  });
}

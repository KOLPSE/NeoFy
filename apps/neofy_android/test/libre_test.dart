import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/core/libre.dart';
import 'package:neofy_android/core/web_api.dart';
import 'package:neofy_core/acceso_youtube.dart';
import 'package:neofy_core/audio_stream_resolver.dart';

Item cancion(String id, {String tipo = 'track'}) =>
    Item(uri: 'spotify:track:$id', id: id, tipo: tipo, nombre: 'C$id', subtitulo: 'Sol', duracionMs: 180000);

ResolvedAudioStream audio(String id, {String via = 'VISIONOS'}) => ResolvedAudioStream(
  videoId: 'v$id',
  url: 'https://audio.test/$id/$via',
  mimeType: 'audio/mp4',
  bitrate: 128000,
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
  userAgent: 'agente',
  clientName: via,
);

class Banco {
  Banco({this.sinAudio = const {}, this.pideCuenta = false});
  final Set<String> sinAudio;
  bool pideCuenta;
  final cargas = <Map<String, Object?>>[];
  final siguientes = <Map<String, Object?>>[];
  final eventos = <Map<String, dynamic>>[];
  final excluidas = <Set<String>>[];

  late final r = ReproductorLibre(
    nativo: (m, [args = const {}]) async {
      if (m == 'yt.cargar') cargas.add(args);
      if (m == 'yt.siguiente') siguientes.add(args);
      if (m == 'publicar') eventos.add(jsonDecode(args['json']! as String) as Map<String, dynamic>);
      return m == 'yt.seguir' ? true : null;
    },
    buscar: (p, {excluir = const {}, renovar = false}) async {
      if (pideCuenta) throw AccesoYouTube.inicioSesion;
      excluidas.add(excluir);
      return sinAudio.contains(p.id) ? null : audio(p.id, via: excluir.isEmpty ? 'VISIONOS' : 'ANDROID_VR');
    },
    ficha: (u) async => cancion(u.split(':').last),
    lista: (c) => Stream.fromIterable([
      [cancion('1'), cancion('2')],
      [cancion('3')],
    ]),
  );

  String? get sonando => (cargas.lastOrNull?['url'] as String?)?.split('/')[3];
  Map<String, dynamic> de(String t) => eventos.lastWhere((e) => e['t'] == t);
  Future<void> avisa(String e, {int pos = 0, int codigo = 0, String? id}) =>
      r.evento({'t': 'yt', 'e': e, 'pos': pos, 'codigo': codigo, 'id': id ?? cargas.last['id']});
  static String uris(List<String> ids) => ids.map((i) => 'spotify:track:$i').join(',');
}

void main() {
  test('suena la elegida, prepara la siguiente y enlaza sin volver a cargar', () async {
    final b = Banco();
    await b.r.comando('cargarPistas', '1|${Banco.uris(['1', '2', '3'])}');
    expect(b.sonando, '2');
    expect(b.de('pista')['nombre'], 'C2');
    await b.avisa('sonando');
    expect(b.de('estado')['s'], 'playing');
    expect(b.siguientes.last['url'], contains('/3/'));
    await b.avisa('cambio', id: b.siguientes.last['id']! as String);
    expect(b.de('pista')['nombre'], 'C3');
    expect(b.cargas, hasLength(1));
    await b.avisa('fin', id: b.siguientes.lastWhere((s) => s['id'] != null)['id']! as String);
    expect(b.de('estado')['s'], 'paused');
  });

  test('una lista por páginas suena desde la pulsada y completa la cola', () async {
    final b = Banco();
    await b.r.comando('cargar', 'spotify:playlist:x#spotify:track:2');
    await pumpEventQueue();
    expect(b.sonando, '2');
    expect(b.r.proximas, ['spotify:track:3']);
    await b.r.comando('encolar', 'spotify:track:9');
    expect(b.r.proximas, ['spotify:track:9', 'spotify:track:3']);
    await b.r.comando('siguiente', '');
    expect(b.sonando, '9');
    await b.r.comando('anterior', '');
    expect(b.sonando, '2');
  });

  test('salta la que no está en YouTube, pero no recorre toda la lista', () async {
    final b = Banco(sinAudio: {'1'});
    await b.r.comando('cargarPistas', '0|${Banco.uris(['1', '2'])}');
    expect(b.sonando, '2');
    expect(b.de('error')['m'], contains('C1'));
    final nada = Banco(sinAudio: {'1', '2', '3', '4', '5'});
    await nada.r.comando('cargarPistas', '0|${Banco.uris(['1', '2', '3', '4', '5'])}');
    expect(nada.cargas, isEmpty);
    expect(nada.eventos.where((e) => e['t'] == 'error'), hasLength(3));
  });

  test('si YouTube pide cuenta se detiene en la canción', () async {
    final b = Banco(pideCuenta: true);
    await b.r.comando('cargarPistas', '0|${Banco.uris(['1', '2'])}');
    expect(b.cargas, isEmpty);
    expect(b.r.actual, 'spotify:track:1');
    expect(b.de('error')['m'], contains('QR'));
    b.pideCuenta = false;
    await b.r.comando('play', '');
    expect(b.sonando, '1');
  });

  test('una dirección rechazada se busca por otra vía y sigue donde iba', () async {
    final b = Banco();
    await b.r.comando('cargarPistas', '0|${Banco.uris(['1', '2'])}');
    await b.avisa('sonando');
    await b.avisa('error', pos: 42000, codigo: 403);
    expect(b.cargas, hasLength(2));
    expect(b.cargas.last['url'], contains('ANDROID_VR'));
    expect(b.cargas.last['ms'], 42000);
    // Un aviso atrasado de la anterior no cambia nada.
    final antes = b.eventos.length;
    await b.avisa('fin', id: '${b.cargas.first['id']}');
    expect(b.eventos, hasLength(antes));
  });

  test('aleatorio y repetir conservan la canción que suena', () async {
    final b = Banco();
    await b.r.comando('cargarPistas', '1|${Banco.uris(['1', '2', '3', '4'])}');
    await b.r.comando('aleatorio', '1');
    expect(b.r.actual, 'spotify:track:2');
    expect(b.r.proximas.toSet(), {'spotify:track:1', 'spotify:track:3', 'spotify:track:4'});
    await b.r.comando('aleatorio', '0');
    expect(b.r.proximas, ['spotify:track:3', 'spotify:track:4']);
    await b.r.comando('repetirPista', '1');
    await b.avisa('fin');
    expect(b.sonando, '2');
    expect(b.cargas, hasLength(2));
  });
}

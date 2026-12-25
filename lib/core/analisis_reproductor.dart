import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Reproductor web de YouTube ya analizado por el solucionador de yt-dlp
/// (`yt-dlp/ejs`), listo para resolver sus retos con `qjs`.
///
/// Analizarlo lleva unos diez segundos y solo cambia con cada versión del
/// reproductor. Sin Flutter: lo usa también `tool/preparar_reto.dart`.
class AnalisisReproductor {
  const AnalisisReproductor._(this.archivo, this.id, this.marcaTiempo);

  /// Nombre con el que se incluye en el instalador.
  static const nombreIncluido = 'reproductor_youtube.js';

  static const _llamada = 'console.log(JSON.stringify(jsc.default(';
  static const _muestra = 'XdMZU55PZ-M3IhjN';
  static final _cabecera = RegExp(r'^// ([0-9a-f]{8})-(\d+)$');

  final File archivo;
  final String id;

  /// `signatureTimestamp`: YouTube lo exige en la petición cuyo reto se resuelve.
  final int marcaTiempo;

  static AnalisisReproductor? leer(File archivo) {
    try {
      final lector = archivo.openSync();
      final String linea;
      try {
        linea = latin1.decode(lector.readSync(64)).split('\n').first.trim();
      } finally {
        lector.closeSync();
      }
      final m = _cabecera.firstMatch(linea);
      if (m == null) return null;
      return AnalisisReproductor._(archivo, m.group(1)!, int.parse(m.group(2)!));
    } catch (_) {
      return null;
    }
  }

  static List<AnalisisReproductor> guardadosEn(Directory carpeta) => [
        if (carpeta.existsSync())
          for (final f in carpeta.listSync().whereType<File>())
            if (f.path.endsWith('.js')) ?leer(f),
      ];

  static Future<String> _bajar(http.Client cliente, String ruta) async {
    final res = await cliente
        .get(Uri.https('www.youtube.com', ruta))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('Respuesta ${res.statusCode} en $ruta');
    }
    return res.body;
  }

  /// Versión del reproductor que YouTube sirve ahora.
  static Future<String> idVigente(http.Client cliente) async {
    final id = RegExp(r'player\\?/([0-9a-f]{8})\\?/')
        .firstMatch(await _bajar(cliente, '/iframe_api'))
        ?.group(1);
    if (id == null) throw const FormatException('Reproductor no reconocido');
    return id;
  }

  static Future<AnalisisReproductor> generar({
    required http.Client cliente,
    required String id,
    required File biblioteca,
    required File nucleo,
    required File destino,
    required Future<String> Function(File guion) ejecutar,
  }) async {
    final reproductor =
        await _bajar(cliente, '/s/player/$id/player_es6_tcl.vflset/en_US/base.js');
    final marca = int.parse(
      RegExp(r'signatureTimestamp[:=](\d+)').firstMatch(reproductor)!.group(1)!,
    );
    final base = '// $id-$marca\n'
        '${await biblioteca.readAsString()}\n'
        'function require(n){return (lib.lib??lib)[n]}\n'
        'if(typeof structuredClone!=="function")'
        'globalThis.structuredClone=x=>JSON.parse(JSON.stringify(x));\n'
        '${await nucleo.readAsString()}\n';
    await destino.parent.create(recursive: true);
    final trabajo = File(p.join(destino.parent.path, 'analisis-$pid.tmp'));
    try {
      await _escribirPeticion(trabajo, base, reproductor);
      final salida = await ejecutar(trabajo);
      if (!await _escribirAnalisis(trabajo, base, salida)) {
        throw const FormatException('El solucionador no responde');
      }
      if (destino.existsSync()) destino.deleteSync();
      return leer(await trabajo.rename(destino.path))!;
    } finally {
      if (trabajo.existsSync()) trabajo.deleteSync();
    }
  }

  // Son varios megabytes de texto: fuera del hilo de la interfaz.
  static Future<void> _escribirPeticion(
    File archivo,
    String base,
    String reproductor,
  ) =>
      Isolate.run(() {
        final datos = jsonEncode({
          'type': 'player',
          'player': reproductor,
          'requests': [
            {
              'type': 'n',
              'challenges': [_muestra],
            },
          ],
          'output_preprocessed': true,
        });
        archivo.writeAsStringSync('$base$_llamada$datos)));');
      });

  static Future<bool> _escribirAnalisis(
    File archivo,
    String base,
    String salida,
  ) =>
      Isolate.run(() {
        if (leerSoluciones(salida)[_muestra] == null) return false;
        final analizado = (jsonDecode(salida) as Map)['preprocessed_player'];
        if (analizado is! String) return false;
        archivo.writeAsStringSync(
          '$base$_llamada'
          '{type:"preprocessed",preprocessed_player:${jsonEncode(analizado)},'
          'requests:JSON.parse(scriptArgs[scriptArgs.length-1])})));',
          flush: true,
        );
        return true;
      });

  /// Argumento con el que se piden a la vez el reto [n] y la [firma].
  static String peticion({String? n, String? firma}) => jsonEncode([
        if (n != null)
          {
            'type': 'n',
            'challenges': [n],
          },
        if (firma != null)
          {
            'type': 'sig',
            'challenges': [firma],
          },
      ]);

  /// Soluciones que ha escrito `qjs`, por reto.
  static Map<String, String> leerSoluciones(String salida) {
    final json = jsonDecode(salida.trim());
    final respuestas = json is Map ? json['responses'] : null;
    return {
      if (respuestas is List)
        for (final r in respuestas)
          if (r is Map && r['data'] is Map)
            for (final e in (r['data'] as Map).entries)
              if (e.value is String &&
                  (e.value as String).isNotEmpty &&
                  e.value != e.key)
                '${e.key}': e.value as String,
    };
  }
}

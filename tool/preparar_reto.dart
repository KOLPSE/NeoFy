import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:neofy/core/analisis_reproductor.dart';

/// Analiza el reproductor vigente de YouTube para incluirlo en el instalador,
/// de modo que la primera canción sin Premium no espere. Va después de
/// `tool/fetch_ytdlp`.
Future<void> main() async {
  const carpeta = 'tool/ytdlp-build/bin';
  final qjs = File('$carpeta/qjs${Platform.isWindows ? '.exe' : ''}').absolute;
  final cliente = http.Client();
  try {
    final analisis = await AnalisisReproductor.generar(
      cliente: cliente,
      id: await AnalisisReproductor.idVigente(cliente),
      biblioteca: File('$carpeta/yt.solver.lib.min.js'),
      nucleo: File('$carpeta/yt.solver.core.min.js'),
      destino: File('$carpeta/${AnalisisReproductor.nombreIncluido}').absolute,
      ejecutar: (guion) async {
        final res = await Process.run(
          qjs.path,
          ['--script', guion.path],
          stdoutEncoding: utf8,
        );
        if (res.exitCode != 0) throw ProcessException('qjs', [], '${res.stderr}');
        return res.stdout as String;
      },
    );
    stdout.writeln('Reproductor ${analisis.id} analizado en ${analisis.archivo.path}');
  } finally {
    cliente.close();
  }
}

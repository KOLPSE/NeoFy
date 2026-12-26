import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart' show kDebugMode;

import 'app_config.dart';

final String sufijoEjecutable = Platform.isWindows ? '.exe' : '';

/// Auxiliares de Windows: son DLL que ejecuta otra instancia de `neofy.exe`
/// (windows/runner/proceso_auxiliar.h). Al compartir ejecutable con la app, el
/// Administrador de tareas los muestra dentro del grupo de NeoFy.
///
/// Devuelve la DLL [nombre] si está junto al ejecutable; `null` en Linux o si
/// falta.
File? bibliotecaAuxiliar(String nombre) {
  if (!Platform.isWindows) return null;
  final f = File(p.join(p.dirname(Platform.resolvedExecutable), '$nombre.dll'));
  return f.existsSync() ? f : null;
}

bool esBiblioteca(File binario) =>
    p.extension(binario.path).toLowerCase() == '.dll';

/// Lanza un auxiliar: tal cual si es un ejecutable, o dentro de otra instancia
/// de NeoFy si es una DLL.
Future<Process> lanzarAuxiliar(
  File binario,
  List<String> args, {
  Map<String, String> entorno = const {},
}) {
  if (!esBiblioteca(binario)) {
    return Process.start(binario.path, args, environment: entorno);
  }
  return Process.start(
    Platform.resolvedExecutable,
    args,
    environment: {
      ...entorno,
      'NEOFY_PROCESO': p.basenameWithoutExtension(binario.path),
      'NEOFY_PADRE': '$pid',
    },
  );
}

final String _nul = String.fromCharCode(0);

Directory _dirDePids() {
  final base = Platform.environment['XDG_RUNTIME_DIR'];
  final dir = Directory(
    base != null && base.isNotEmpty && p.isAbsolute(base)
        ? p.join(base, 'neofy')
        : p.join(cacheDir().path, 'run'),
  );
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

File _ficheroDePid(String nombre) =>
    File(p.join(_dirDePids().path, '$nombre.pid'));

void anotarPid(String nombre, int pid) {
  if (Platform.isWindows) return;
  try {
    _ficheroDePid(nombre).writeAsStringSync('$pid');
  } catch (_) {}
}

void olvidarPid(String nombre) {
  if (Platform.isWindows) return;
  try {
    final f = _ficheroDePid(nombre);
    if (f.existsSync()) f.deleteSync();
  } catch (_) {}
}

Future<void> matarHuerfano(String nombre, File? binario) async {
  if (Platform.isWindows) {
    // Los auxiliares en DLL se cierran solos con NeoFy: no dejan huérfanos.
    if (binario != null && esBiblioteca(binario)) return;
    if (kDebugMode && Platform.environment['NEOFY_DEBUG_INSTANCE'] == '1') {
      return;
    }
    try {
      await Process.run('taskkill', ['/F', '/IM', '$nombre.exe']);
    } catch (_) {}
    return;
  }

  final fichero = _ficheroDePid(nombre);
  if (!fichero.existsSync()) return;

  int? pid;
  try {
    pid = int.tryParse(fichero.readAsStringSync().trim());
  } catch (_) {}
  try {
    fichero.deleteSync();
  } catch (_) {}
  if (pid == null || pid <= 0) return;

  if (!_esNuestro(pid, nombre, binario)) return;

  Process.killPid(pid, ProcessSignal.sigterm);
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!Directory('/proc/$pid').existsSync()) return;
  }
  Process.killPid(pid, ProcessSignal.sigkill);
}

bool _esNuestro(int pid, String nombre, File? binario) {
  try {
    final cmdline = File('/proc/$pid/cmdline').readAsStringSync();
    final argv0 = cmdline.split(_nul).first;
    if (argv0.isEmpty) return false;
    if (binario != null) return argv0 == binario.path;
    return p.basename(argv0) == nombre;
  } catch (_) {
    return false;
  }
}

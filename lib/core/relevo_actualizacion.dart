import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'registro_memoria.dart';

/// Con este argumento NeoFy solo enseña la pantalla mientras se instala.
const String kArgInstalacion = '--pantalla-instalacion';

/// Con este lo abre el instalador al terminar.
const String kArgTrasActualizar = '--tras-actualizar';

/// Lo que se pasan el NeoFy que se cierra, la pantalla que se queda mientras
/// se instala y el NeoFy nuevo, para que parezcan la misma ventana.
class DatosDeRelevo {
  const DatosDeRelevo({
    required this.version,
    required this.versionActual,
    required this.instalador,
    required this.programa,
    required this.ventana,
    required this.maximizada,
    required this.memoria,
    required this.mensaje,
    required this.sinPremium,
    required this.logoDesde,
  });

  DatosDeRelevo.deJson(Map<String, dynamic> j)
    : version = j['version'] as String,
      versionActual = j['versionActual'] as String,
      instalador = j['instalador'] as String,
      programa = j['programa'] as String,
      ventana = [for (final v in j['ventana'] as List) (v as num).toDouble()],
      maximizada = j['maximizada'] as bool,
      memoria = MemoriaPasada.deJson(j['memoria'] as Map<String, dynamic>),
      mensaje = j['mensaje'] as int,
      sinPremium = j['sinPremium'] as bool,
      logoDesde = DateTime.fromMillisecondsSinceEpoch(j['logoDesde'] as int);

  final String version;
  final String versionActual;
  final String instalador;

  /// El `neofy.exe` instalado, para volver a abrirlo si algo falla.
  final String programa;

  /// Izquierda, arriba, ancho y alto en píxeles de la pantalla.
  final List<double> ventana;
  final bool maximizada;

  final MemoriaPasada memoria;
  final int mensaje;
  final bool sinPremium;

  /// Cuándo empezó la animación del logo, para seguirla sin saltos.
  final DateTime logoDesde;

  DatosDeRelevo conVentana(List<double> ventana, {required bool maximizada}) =>
      DatosDeRelevo.deJson({
        ...aJson(),
        'ventana': ventana,
        'maximizada': maximizada,
      });

  Map<String, dynamic> aJson() => {
    'version': version,
    'versionActual': versionActual,
    'instalador': instalador,
    'programa': programa,
    'ventana': ventana,
    'maximizada': maximizada,
    'memoria': memoria.aJson(),
    'mensaje': mensaje,
    'sinPremium': sinPremium,
    'logoDesde': logoDesde.millisecondsSinceEpoch,
  };
}

class Relevo {
  Relevo([Directory? carpeta])
    : carpeta =
          carpeta ??
          Directory(p.join(Directory.systemTemp.path, 'NeoFy-actualizacion'));

  final Directory carpeta;

  static const _ejecutable = 'NeoFy-actualizacion.exe';

  File get _datos => File(p.join(carpeta.path, 'relevo.json'));

  /// La pantalla de instalación ya se ve: NeoFy puede cerrarse.
  File get pantallaLista => File(p.join(carpeta.path, 'lista'));

  /// Lo escribe el instalador, de 0 a 100.
  File get progreso => File(p.join(carpeta.path, 'progreso'));

  /// El NeoFy nuevo ya se ve: la pantalla puede cerrarse.
  File get neofyAbierto => File(p.join(carpeta.path, 'abierto'));

  /// Copia lo justo para poder pintar la pantalla desde otra carpeta: el
  /// instalador necesita sustituir los archivos de la original.
  Future<void> preparar(Directory programa) async {
    await borrar();
    await carpeta.create(recursive: true);
    final copias = <Future<void>>[];
    await for (final e in programa.list()) {
      final nombre = p.basename(e.path);
      if (e is File) {
        final minusculas = nombre.toLowerCase();
        if (minusculas == 'neofy.exe') {
          copias.add(e.copy(p.join(carpeta.path, _ejecutable)));
        } else if (minusculas.endsWith('.dll') &&
            !minusculas.startsWith('neofy_')) {
          copias.add(e.copy(p.join(carpeta.path, nombre)));
        }
      } else if (e is Directory && nombre == 'data') {
        copias.add(_copiarCarpeta(e, p.join(carpeta.path, nombre)));
      }
    }
    await Future.wait(copias);
    if (!await File(p.join(carpeta.path, _ejecutable)).exists()) {
      throw FileSystemException('Falta el ejecutable', carpeta.path);
    }
  }

  static Future<void> _copiarCarpeta(Directory de, String a) async {
    await Directory(a).create(recursive: true);
    await for (final e in de.list()) {
      final destino = p.join(a, p.basename(e.path));
      if (e is Directory) {
        await _copiarCarpeta(e, destino);
      } else if (e is File) {
        await e.copy(destino);
      }
    }
  }

  /// Abre la pantalla de instalación y espera a que se vea.
  Future<bool> abrirPantalla(
    DatosDeRelevo datos, {
    Duration espera = const Duration(seconds: 12),
  }) async {
    for (final f in [pantallaLista, progreso, neofyAbierto]) {
      if (await f.exists()) await f.delete();
    }
    await guardar(datos);
    final proceso = await Process.start(
      p.join(carpeta.path, _ejecutable),
      const [kArgInstalacion],
      workingDirectory: carpeta.path,
      mode: ProcessStartMode.detached,
    );
    if (await esperarA(pantallaLista, espera)) return true;
    proceso.kill();
    return false;
  }

  Future<void> guardar(DatosDeRelevo datos) =>
      _datos.writeAsString(jsonEncode(datos.aJson()), flush: true);

  Future<DatosDeRelevo?> leer() async {
    try {
      return DatosDeRelevo.deJson(
        jsonDecode(await _datos.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> avisar(File senal) async {
    try {
      await senal.writeAsString('1', flush: true);
    } on FileSystemException {
      // La carpeta puede haber desaparecido; el otro lado tiene un límite.
    }
  }

  static Future<bool> esperarA(File senal, Duration limite) async {
    final reloj = Stopwatch()..start();
    while (reloj.elapsed < limite) {
      if (await senal.exists()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    return false;
  }

  /// `null` si el instalador aún no ha escrito nada o lo está haciendo.
  Future<int?> leerProgreso() async {
    try {
      return int.tryParse((await progreso.readAsString()).trim());
    } on FileSystemException {
      return null;
    }
  }

  Future<void> borrar() async {
    if (await carpeta.exists()) await carpeta.delete(recursive: true);
  }
}

final _reInstalador = RegExp(
  r'^NeoFy-\d+\.\d+\.\d+(\.\d+)?-setup\.exe(\.part)?$',
);

/// Borra los instaladores que ya se usaron y la copia de la pantalla.
Future<void> limpiarActualizaciones({Directory? temporal}) async {
  final dir = temporal ?? Directory.systemTemp;
  try {
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File || !_reInstalador.hasMatch(p.basename(e.path))) continue;
      try {
        await e.delete();
      } on FileSystemException {
        // En uso: se borrará la próxima vez.
      }
    }
  } on FileSystemException {
    // Sin acceso a la carpeta temporal no hay nada que limpiar.
  }
  try {
    await Relevo(Directory(p.join(dir.path, 'NeoFy-actualizacion'))).borrar();
  } on FileSystemException {
    // La pantalla de instalación tarda un momento en cerrarse.
  }
}

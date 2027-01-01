import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'registro_memoria.dart';

/// Con este argumento NeoFy solo enseña la pantalla mientras se instala.
const String kArgInstalacion = '--pantalla-instalacion';

/// Con este se abre la versión nueva al terminar de instalarse.
const String kArgTrasActualizar = '--tras-actualizar';

/// Lo que el NeoFy que se actualiza le pasa al nuevo para que parezcan la misma
/// ventana. Si hace falta cerrarse para instalar, pasa antes por la pantalla
/// que se queda mientras tanto.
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
    this.sonaba = false,
    this.sigueAbierto = false,
    this.minimizada = false,
    this.enfocada = true,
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
      logoDesde = DateTime.fromMillisecondsSinceEpoch(j['logoDesde'] as int),
      // Las versiones anteriores a la 1.8.3.102 no los escriben.
      sonaba = j['sonaba'] as bool? ?? false,
      sigueAbierto = j['sigueAbierto'] as bool? ?? false,
      minimizada = j['minimizada'] as bool? ?? false,
      enfocada = j['enfocada'] as bool? ?? true;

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

  /// Sonaba música en este equipo: la versión nueva la retoma.
  final bool sonaba;

  /// El NeoFy anterior sigue abierto y cede el sitio cuando se lo piden.
  final bool sigueAbierto;

  final bool minimizada;

  /// Si el usuario estaba en otra ventana, la nueva no se pone delante.
  final bool enfocada;

  DatosDeRelevo conVentana(
    List<double> ventana, {
    required bool maximizada,
    bool? minimizada,
    bool? enfocada,
    bool? sonaba,
  }) => DatosDeRelevo.deJson({
    ...aJson(),
    'ventana': ventana,
    'maximizada': maximizada,
    'minimizada': ?minimizada,
    'enfocada': ?enfocada,
    'sonaba': ?sonaba,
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
    'sonaba': sonaba,
    'sigueAbierto': sigueAbierto,
    'minimizada': minimizada,
    'enfocada': enfocada,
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

  /// El NeoFy nuevo está cargado y espera a que el anterior le ceda el sitio.
  File get nuevoEsperando => File(p.join(carpeta.path, 'esperando'));

  /// El anterior ya ha guardado y soltado todo lo que comparten.
  File get cedido => File(p.join(carpeta.path, 'cedido'));

  /// El NeoFy nuevo ya se ve: la ventana anterior puede cerrarse.
  File get neofyAbierto => File(p.join(carpeta.path, 'abierto'));

  Future<void> _quitarSenales() async {
    for (final f in [
      pantallaLista,
      progreso,
      nuevoEsperando,
      cedido,
      neofyAbierto,
    ]) {
      if (await f.exists()) await f.delete();
    }
  }

  /// Ejecuta el instalador sin ventana y devuelve si ha terminado bien. Con
  /// [sinCerrar] aparta los archivos en uso en vez de cerrar NeoFy, y no abre la
  /// versión nueva: de eso se encarga quien llama.
  Future<bool> instalar(
    String instalador, {
    required bool sinCerrar,
    required void Function(int porcentaje) alAvanzar,
  }) async {
    await carpeta.create(recursive: true);
    await _quitarSenales();
    final mirando = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      final leido = await leerProgreso();
      if (leido != null) alAvanzar(leido);
    });
    try {
      final proceso = await Process.start(instalador, [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NOCANCEL',
        '/NORESTART',
        if (sinCerrar) ...['/SINCERRAR=1', '/NOCLOSEAPPLICATIONS'],
        '/PROGRESO=${progreso.path}',
      ]);
      unawaited(proceso.stdout.drain<void>());
      unawaited(proceso.stderr.drain<void>());
      final fin = proceso.exitCode.then((codigo) => codigo == 0);
      if (sinCerrar) return await fin;
      // El instalador abre NeoFy justo antes de terminar.
      return await Future.any([
        fin,
        esperarA(neofyAbierto, const Duration(minutes: 10)),
      ]);
    } on ProcessException {
      return false;
    } finally {
      mirando.cancel();
    }
  }

  /// Abre la versión recién instalada, que se queda esperando sin verse.
  /// `null` si no arranca.
  Future<Process?> abrirNuevo(
    DatosDeRelevo datos, {
    Duration espera = const Duration(seconds: 12),
  }) async {
    await guardar(datos);
    final Process proceso;
    try {
      proceso = await Process.start(
        datos.programa,
        const [kArgTrasActualizar],
        workingDirectory: p.dirname(datos.programa),
        mode: ProcessStartMode.detached,
      );
    } on ProcessException {
      return null;
    }
    if (await esperarA(nuevoEsperando, espera)) return proceso;
    proceso.kill();
    return null;
  }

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
    await _quitarSenales();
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

/// Aquí aparta el instalador los archivos que estaban en uso.
final _reAnterior = RegExp(r'^anterior-\d+$');

/// Borra los instaladores que ya se usaron, la copia de la pantalla y los
/// archivos de la versión anterior que quedaron en [programa].
Future<void> limpiarActualizaciones({
  Directory? temporal,
  Directory? programa,
}) async {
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
  if (programa == null) return;
  try {
    await for (final e in programa.list(followLinks: false)) {
      if (e is! Directory || !_reAnterior.hasMatch(p.basename(e.path))) continue;
      try {
        await e.delete(recursive: true);
      } on FileSystemException {
        // Algo sigue abierto: se borrará la próxima vez.
      }
    }
  } on FileSystemException {
    // Sin permisos: los borra el instalador en la siguiente actualización.
  }
}

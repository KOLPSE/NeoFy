import 'dart:io';

import 'app_config.dart' show kVersion;
import 'librespot.dart';

/// Datos que hacen falta para entender por qué el audio Premium va lento o no
/// suena en un equipo concreto (CPU justa, Windows recortado, driver raro).
class DatosDiagnosticoAudio {
  const DatosDiagnosticoAudio({
    required this.sistema,
    required this.nucleos,
    required this.bitrate,
    required this.modoRendimiento,
    required this.estadoLibrespot,
    required this.log,
    this.mmcss,
    this.servidorDeSonido,
    this.errorReproductor,
  });

  final String sistema;
  final int nucleos;
  final int bitrate;
  final bool modoRendimiento;
  final LibrespotStatus estadoLibrespot;
  final List<String> log;

  /// Estado del servicio «Programador de clases multimedia» de Windows
  /// (`RUNNING`, `STOPPED`, `DESACTIVADO`…); `null` fuera de Windows.
  final String? mmcss;

  /// Si contesta PulseAudio o PipeWire; `null` fuera de Linux o si no se sabe.
  final bool? servidorDeSonido;
  final String? errorReproductor;
}

/// Consejos concretos a partir del diagnóstico, en el orden en que conviene
/// probarlos.
List<String> recomendacionesAudio(DatosDiagnosticoAudio d) {
  final consejos = <String>[];
  final mmcss = d.mmcss?.toUpperCase();
  if (mmcss != null && mmcss != 'DESCONOCIDO' && !mmcss.contains('RUNNING')) {
    consejos.add(
      'El servicio MMCSS de Windows no está en marcha: sin él el audio no '
      'tiene prioridad y en CPU de 2 núcleos se corta. Suele pasar en '
      'Windows recortados (MiniOS, Tiny, LTSC modificados).',
    );
  }
  if (d.nucleos <= 4 && d.bitrate > 160) {
    consejos.add(
      'CPU con ${d.nucleos} hilos: prueba la calidad de streaming a 160 '
      'kbit/s en Ajustes → Audio.',
    );
  }
  final texto = d.log.join('\n').toLowerCase();
  if (d.log.any(LibrespotManager.esClaveAudioRechazada)) {
    consejos.add(
      'Spotify rechazó la clave de descifrado directo de una pista. '
      'Si pasa con todas, Spotify no las entrega a esta cuenta y reiniciar no '
      'lo arregla: NeoFy cambia al motor alternativo tras varios rechazos '
      'seguidos.',
    );
  }
  if (d.servidorDeSonido == false) {
    consejos.add(
      'El servidor de sonido no responde: inicia PipeWire (con '
      'pipewire-pulse) o PulseAudio y vuelve a reproducir.',
    );
  }
  if (texto.contains('underrun') || texto.contains('audclnt_e')) {
    consejos.add(
      'El log muestra fallos del driver de audio: prueba otro dispositivo '
      'de salida o actualiza el driver.',
    );
  }
  if (d.estadoLibrespot != LibrespotStatus.running) {
    if (d.log.any(LibrespotManager.esErrorSinPremium)) {
      consejos.add('Spotify Connect requiere Premium. Usa el modo Free.');
    } else if (d.errorReproductor == 'HTTP 403') {
      consejos.add(
        'Spotify devolvió un error 403. Comprueba el plan de tu cuenta. '
        'Si es Free, elige «Usar modo Free» en la barra de reproducción.',
      );
    } else {
      consejos.add('El motor de audio no está en marcha: pulsa «Reiniciar».');
    }
  }
  return consejos;
}

/// Texto para pegar en una incidencia: versión, equipo, ajustes y las
/// últimas líneas del log del motor de audio, sin credenciales.
String textoDiagnosticoAudio(DatosDiagnosticoAudio d) {
  final consejos = recomendacionesAudio(d);
  final b = StringBuffer()
    ..writeln('NeoFy $kVersion · diagnóstico de audio')
    ..writeln('Sistema: ${d.sistema}')
    ..writeln('Hilos de CPU: ${d.nucleos}')
    ..writeln('Calidad: ${d.bitrate} kbit/s')
    ..writeln('Modo rendimiento: ${d.modoRendimiento ? 'sí' : 'no'}')
    ..writeln('Motor de audio: ${d.estadoLibrespot.name}');
  if (d.mmcss != null) b.writeln('MMCSS: ${d.mmcss}');
  if (d.servidorDeSonido != null) {
    b.writeln(
      'Servidor de sonido: ${d.servidorDeSonido! ? 'responde' : 'no responde'}',
    );
  }
  if (d.errorReproductor != null) {
    b.writeln('Último error: ${_sinSecretos(d.errorReproductor!)}');
  }
  if (consejos.isNotEmpty) {
    b.writeln('\nConsejos:');
    for (final c in consejos) {
      b.writeln('- $c');
    }
  }
  b.writeln('\nÚltimas líneas de librespot:');
  for (final linea in d.log) {
    b.writeln(_sinSecretos(linea));
  }
  return b.toString().trimRight();
}

final _reSecretos = RegExp(
  r'\b(access_token|refresh_token|code|token|auth_data|password|sp_dc|sp_key|client_secret)'
  r'"?\s*[:=]\s*"?[^&\s";,}]+',
  caseSensitive: false,
);

final _reAutorizacion = RegExp(
  r'(?:authorization\s*:\s*|\b)(?:Bearer|Basic)\s+[^\s,;]+',
  caseSensitive: false,
);

String _sinSecretos(String linea) =>
    linea.replaceAll(_reAutorizacion, 'Authorization: ***')
        .replaceAllMapped(_reSecretos, (m) => '${m.group(1)}=***');

/// Lee el estado del servicio MMCSS con `sc query`. Devuelve `null` fuera de
/// Windows o si no se puede consultar.
Future<String?> estadoMmcss() async {
  if (!Platform.isWindows) return null;
  try {
    final r = await Process.run('sc', ['query', 'MMCSS']);
    final salida = '${r.stdout}';
    // El código de estado del servicio no depende del idioma de Windows.
    final estado = RegExp(r'(?:STATE|ESTADO)\s*:\s*(\d+)', caseSensitive: false)
        .firstMatch(salida)?.group(1);
    if (estado == '4') return 'RUNNING';
    if (estado == '1') return 'STOPPED';
    return r.exitCode == 1060 ? 'NO INSTALADO' : 'DESCONOCIDO';
  } catch (_) {
    return null;
  }
}

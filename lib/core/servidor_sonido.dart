import 'dart:io';

/// Dice si contesta el servidor de sonido de Linux (PulseAudio o
/// `pipewire-pulse`). Los dos escuchan en el mismo socket.
///
/// Devuelve `null` si no se puede saber: fuera de Linux, con un servidor remoto
/// o sin carpeta de ejecución.
Future<bool?> servidorDeSonidoResponde({Map<String, String>? entorno}) async {
  if (!Platform.isLinux) return null;
  final ruta = rutaDelServidorDeSonido(entorno ?? Platform.environment);
  if (ruta == null) return null;
  try {
    final socket = await Socket.connect(
      InternetAddress(ruta, type: InternetAddressType.unix),
      0,
      timeout: const Duration(seconds: 1),
    );
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

/// Socket local que usa libpulse con este [entorno]; `null` si no es local o no
/// se conoce.
String? rutaDelServidorDeSonido(Map<String, String> entorno) {
  final servidor = entorno['PULSE_SERVER'] ?? '';
  if (servidor.isNotEmpty) {
    if (servidor.startsWith('unix:')) return servidor.substring(5);
    return servidor.startsWith('/') ? servidor : null;
  }
  final propia = entorno['PULSE_RUNTIME_PATH'] ?? '';
  if (propia.isNotEmpty) return '$propia/native';
  final base = entorno['XDG_RUNTIME_DIR'] ?? '';
  return base.isEmpty ? null : '$base/pulse/native';
}

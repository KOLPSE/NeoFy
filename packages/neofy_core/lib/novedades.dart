import 'dart:io';

import 'package:path/path.dart' as p;

/// Resumen local de la versión instalada, independiente del canal consultado.
class Novedades {
  Novedades._(this.version, this.nuevas, this.correcciones, this._archivo);

  final String version;
  final List<String> nuevas;
  final List<String> correcciones;
  final File _archivo;

  /// En la primera migración reconocemos una instalación previa por sus
  /// ajustes. Un perfil vacío empieza con la versión actual ya registrada.
  static Future<Novedades?> pendientes({
    required Directory directorio,
    required String version,
    required Future<String> Function() leerNotas,
    required List<String> archivosPrevios,
    String? compilacion,
    bool instalacionActualizada = false,
  }) async {
    final archivo = File(p.join(directorio.path, 'novedades_vistas.txt'));
    final clave = compilacion == null || compilacion == 'local'
        ? version
        : '$version+$compilacion';
    try {
      final anteriores = await archivo.exists()
          ? (await archivo.readAsLines()).toSet()
          : <String>{};
      if (anteriores.contains(clave)) return null;
      final anterior =
          instalacionActualizada ||
          anteriores.isNotEmpty ||
          archivosPrevios.any(
            (nombre) => File(p.join(directorio.path, nombre)).existsSync(),
          );
      final resumen = Novedades._(version, [], [], archivo);
      if (anterior) {
        List<String>? grupo;
        for (final linea in (await leerNotas()).split('\n')) {
          final texto = linea.trim();
          if (texto.startsWith('## ')) {
            grupo = switch (texto.substring(3).toLowerCase()) {
              'features' || 'novedades' => resumen.nuevas,
              'fixes' || 'correcciones' => resumen.correcciones,
              _ => null,
            };
          } else if (grupo != null &&
              grupo.length < 3 &&
              texto.startsWith('- ') &&
              texto.length > 2) {
            final frase = texto
                .substring(2)
                .replaceAll(RegExp(r'[*_\x60]'), '');
            grupo.add(
              frase.length <= 110
                  ? frase
                  : '${frase.substring(0, 107).replaceFirst(RegExp(r'\s+\S*$'), '')}…',
            );
          }
        }
      }
      resumen._clave = clave;
      resumen._anteriores = anteriores;
      if (resumen.nuevas.isEmpty && resumen.correcciones.isEmpty) {
        await resumen.marcarVistas();
        return null;
      }
      return resumen;
    } catch (_) {
      // Un fallo de lectura de notas nunca impide entrar a la aplicación.
      return null;
    }
  }

  late final String _clave;
  late final Set<String> _anteriores;

  Future<void> marcarVistas() async {
    try {
      final temporal = File('${_archivo.path}.tmp');
      await temporal.parent.create(recursive: true);
      await temporal.writeAsString(
        {..._anteriores, _clave}.join('\n'),
        flush: true,
      );
      await temporal.rename(_archivo.path);
    } on FileSystemException {
      // El perfil se puede abrir en modo de sólo lectura.
    }
  }
}

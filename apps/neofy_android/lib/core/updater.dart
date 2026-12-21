import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'canal.dart';
import 'motor.dart';
import 'version.dart';

enum EstadoActualizacion {
  reposo,
  buscando,
  alDia,
  disponible,
  descargando,
  listaParaInstalar,
  fallo,
}

/// Misma metodologia que el actualizador de NeoFy Desktop: consulta las
/// releases de GitLab del portal, elige la mas nueva del canal, descarga el
/// instalador (aqui el `.apk`) solo desde el host de confianza y lo instala.
class Updater extends ChangeNotifier {
  Updater({
    required this.motor,
    http.Client? cliente,
    CanalActualizacion? canalInicial,
    String? versionActual,
  }) : _http = cliente ?? http.Client(),
       versionActual = versionActual ?? kVersion,
       _canal = canalInicial ?? canalDeVersion(versionActual ?? kVersion);

  final Motor motor;
  final http.Client _http;
  final String versionActual;
  CanalActualizacion _canal;
  int _generacion = 0;
  bool _disposed = false;

  EstadoActualizacion estado = EstadoActualizacion.reposo;
  String? versionDisponible;
  String? notas;
  String? error;
  double progreso = 0;
  String? _urlDescarga;
  File? _apk;

  CanalActualizacion get canal => _canal;
  CanalActualizacion get canalInstalado => canalDeVersion(versionActual);
  bool get ocupado =>
      estado == EstadoActualizacion.descargando ||
      estado == EstadoActualizacion.listaParaInstalar;

  /// Como en el escritorio: `%2F` sin volver a escapar o GitLab responde 404.
  static Uri uriReleases() => Uri.parse(
    'https://$kHostActualizaciones/api/v4/projects/'
    '${Uri.encodeComponent(kProyectoActualizaciones)}/releases?per_page=20',
  );

  Future<void> cambiarCanal(CanalActualizacion nuevo) async {
    if (nuevo == _canal || ocupado) return;
    _canal = nuevo;
    _generacion++;
    versionDisponible = null;
    notas = null;
    _urlDescarga = null;
    _apk = null;
    _cambiar(EstadoActualizacion.reposo);
    await buscar();
  }

  Future<void> buscar() async {
    if (ocupado) return;
    final generacion = ++_generacion;
    final canalConsulta = _canal;
    versionDisponible = null;
    notas = null;
    _urlDescarga = null;
    _apk = null;
    _cambiar(EstadoActualizacion.buscando);
    try {
      final res = await _http
          .get(uriReleases(), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (_disposed || generacion != _generacion) return;
      if (res.statusCode == 404) return _cambiar(EstadoActualizacion.alDia);
      if (res.statusCode != 200) {
        throw 'El servidor de actualizaciones respondió ${res.statusCode}';
      }
      final decoded = jsonDecode(res.body);
      if (decoded is! List) throw 'Respuesta inesperada del servidor';
      final release = seleccionarRelease(decoded, canalConsulta);
      if (release == null) return _cambiar(EstadoActualizacion.alDia);

      final version = ((release['tag_name'] as String?) ?? '').replaceFirst(
        RegExp('^v'),
        '',
      );
      if (version.isEmpty) throw 'La release no tiene versión';
      // Pasar de Preview a Estable permite cualquier version distinta; Android
      // solo instala encima si el versionCode sube, asi que aqui exigimos mas nueva.
      if (!esMasNueva(version, versionActual)) {
        return _cambiar(EstadoActualizacion.alDia);
      }
      final url = urlApk(release);
      if (url == null) throw 'La release $version no trae APK para Android';

      versionDisponible = version;
      notas = release['description'] as String?;
      _urlDescarga = url;
      _cambiar(EstadoActualizacion.disponible);
    } catch (e) {
      if (_disposed || generacion != _generacion) return;
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
    }
  }

  Future<void> descargar() async {
    final url = _urlDescarga;
    if (url == null) return;
    progreso = 0;
    _cambiar(EstadoActualizacion.descargando);
    try {
      final res = await _http
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw 'La descarga falló (${res.statusCode})';
      final tipo = (res.headers['content-type'] ?? '').toLowerCase();
      if (tipo.startsWith('text/html')) {
        throw 'La descarga devolvió una página HTML en lugar del APK';
      }
      final total = res.contentLength ?? 0;
      final cache = await motor.dirCache();
      final destino = File(p.join(cache, 'NeoFy-$versionDisponible.apk'));
      final temporal = File('${destino.path}.part');
      final sink = temporal.openWrite();
      var recibidos = 0;
      var ultimo = -1.0;
      try {
        await for (final trozo in res.stream) {
          sink.add(trozo);
          recibidos += trozo.length;
          if (total > 0) {
            progreso = (recibidos / total).clamp(0.0, 1.0);
            if (!_disposed && (progreso - ultimo >= 0.01 || progreso >= 1.0)) {
              ultimo = progreso;
              notifyListeners();
            }
          }
        }
        await sink.flush();
      } catch (_) {
        await sink.close();
        if (await temporal.exists()) await temporal.delete();
        rethrow;
      }
      await sink.close();
      if (await destino.exists()) await destino.delete();
      await temporal.rename(destino.path);
      _apk = destino;
      _cambiar(EstadoActualizacion.listaParaInstalar);
    } catch (e) {
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
    }
  }

  /// Pide al sistema instalar el APK descargado. Android muestra su propia
  /// confirmacion y reinicia la app al terminar.
  Future<bool> instalar() async {
    final apk = _apk;
    if (apk == null || !apk.existsSync()) return false;
    try {
      if (!await motor.puedeInstalar()) {
        await motor.permitirInstalar();
        error = 'Permite instalar desde NeoFy y vuelve a pulsar Instalar.';
        _cambiar(EstadoActualizacion.listaParaInstalar);
        return false;
      }
      await motor.instalarApk(apk.path);
      return true;
    } catch (e) {
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
      return false;
    }
  }

  /// La release mas nueva cuyo tag pertenece al canal.
  @visibleForTesting
  static Map<String, dynamic>? seleccionarRelease(
    List<dynamic> releases,
    CanalActualizacion canal,
  ) {
    Map<String, dynamic>? mejor;
    String? mejorVersion;
    for (final item in releases) {
      if (item is! Map<String, dynamic>) continue;
      final version = ((item['tag_name'] as String?)?.trim() ?? '')
          .replaceFirst(RegExp('^v'), '');
      if (!canal.coincideVersion(version)) continue;
      if (mejorVersion == null || esMasNueva(version, mejorVersion)) {
        mejor = item;
        mejorVersion = version;
      }
    }
    return mejor;
  }

  /// Enlace `.apk` de la release, solo si es https y del host de confianza.
  @visibleForTesting
  static String? urlApk(Map<String, dynamic> release) {
    final assets = release['assets'] as Map<String, dynamic>?;
    final enlaces = (assets?['links'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    for (final enlace in enlaces) {
      final url = enlace['url'] as String?;
      final uri = url == null ? null : Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != kHostActualizaciones) {
        continue;
      }
      if (uri.path.toLowerCase().endsWith('.apk')) return url;
    }
    return null;
  }

  void _cambiar(EstadoActualizacion nuevo) {
    estado = nuevo;
    if (nuevo != EstadoActualizacion.fallo) error = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _http.close();
    super.dispose();
  }
}

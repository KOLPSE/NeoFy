import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';

enum EstadoActualizacion {
  reposo,
  buscando,
  alDia,
  disponible,
  descargando,
  listaParaInstalar,
  fallo,
}

/// Una versión de NeoFy que se puede instalar desde Ajustes.
class VersionPublicada {
  const VersionPublicada({
    required this.version,
    required this.instalador,
    this.fecha,
    this.notas,
    this.portable,
  });

  final String version;
  final String instalador;

  /// La versión sin instalador, para abrirla aparte. `null` si no la hay.
  final String? portable;
  final DateTime? fecha;
  final String? notas;

  /// Antes de la 1.5.9 las actualizaciones se buscaban en GitHub, donde ya no
  /// se publica: desde ellas no se vuelve a una versión nueva sin descargarla.
  bool get seActualizaSola => !Updater.esMasNueva('1.5.9', version);
}

class Updater extends ChangeNotifier {
  Updater({
    http.Client? cliente,
    bool? instalaSolo,
    CanalActualizacion? canalInicial,
    String? versionActual,
  }) : _http = cliente ?? http.Client(),
       _httpPropio = cliente == null,
       _instalaSolo = instalaSolo ?? seInstalaSolo,
       _versionActual = versionActual ?? kVersion,
       _canal = canalInicial ?? canalDeVersion(versionActual ?? kVersion);

  final http.Client _http;
  final bool _httpPropio;
  final bool _instalaSolo;
  final String _versionActual;
  CanalActualizacion _canal;
  int _generacionBusqueda = 0;
  bool _disposed = false;

  static const _hostFiable = kHostActualizaciones;
  static final _rePrefijoV = RegExp('^v');
  static final _reSeparadorVersion = RegExp(r'[.+-]');

  /// URI de consulta de las últimas releases en GitLab para [canal]. Se construye
  /// con `Uri.parse` porque `Uri.https` vuelve a escapar `%2F` como `%252F` y
  /// GitLab responde 404.
  static Uri uriUltimaReleasePara(CanalActualizacion canal) => Uri.parse(
        'https://$kHostActualizaciones/api/v4/projects/'
        '${Uri.encodeComponent(canal.proyecto)}'
        '/releases?per_page=20',
      );

  static Uri get uriUltimaRelease =>
      uriUltimaReleasePara(CanalActualizacion.estable);

  static Uri get uriUltimaReleasePreview =>
      uriUltimaReleasePara(CanalActualizacion.preview);

  Uri get uriConsultaActual => uriUltimaReleasePara(_canal);

  EstadoActualizacion estado = EstadoActualizacion.reposo;
  String? versionDisponible;
  String? notas;
  String? error;
  double progreso = 0;

  String? _urlDescarga;
  File? _instalador;

  /// La versión a instalar la ha elegido el usuario en la lista.
  bool _elegida = false;

  File? get instalador => _instalador;

  CanalActualizacion get canal => _canal;
  bool get instalaSolo => _instalaSolo;
  String get versionActual => _versionActual;
  CanalActualizacion get canalInstalado => canalDeVersion(_versionActual);
  bool get esCambioAEstable =>
      canalInstalado == CanalActualizacion.preview &&
      _canal == CanalActualizacion.estable;
  bool get ocupado =>
      estado == EstadoActualizacion.descargando ||
      estado == EstadoActualizacion.listaParaInstalar;

  static bool get seInstalaSolo => Platform.isWindows;

  Future<void> cambiarCanal(
    CanalActualizacion nuevo, {
    bool buscarAhora = true,
  }) async {
    if (nuevo == _canal || ocupado) return;
    _canal = nuevo;
    _generacionBusqueda++;
    versionDisponible = null;
    notas = null;
    error = null;
    _urlDescarga = null;
    _instalador = null;
    progreso = 0;
    _cambiar(EstadoActualizacion.reposo);
    if (buscarAhora) {
      await buscar(forzar: true);
    }
  }

  Future<void> buscar({bool forzar = false}) async {
    if (ocupado) return;
    if (!forzar && estado == EstadoActualizacion.buscando) return;

    final generacion = ++_generacionBusqueda;
    final canalConsulta = _canal;
    final uri = uriUltimaReleasePara(canalConsulta);
    versionDisponible = null;
    notas = null;
    _urlDescarga = null;
    _instalador = null;
    _elegida = false;
    _cambiar(EstadoActualizacion.buscando);
    try {
      Map<String, dynamic>? seleccionada;
      // Stable y Preview comparten el proyecto. Puede haber varias páginas
      // completas de Preview desde la última versión estable.
      for (var pagina = 1; pagina <= 10; pagina++) {
        final res = await _http.get(
          pagina == 1 ? uri : uri.replace(queryParameters: {
            ...uri.queryParameters, 'page': '$pagina',
          }),
          headers: {'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 15));
        if (_disposed || generacion != _generacionBusqueda) return;
        if (res.statusCode == 404) break;
        if (res.statusCode != 200) {
          throw 'El servidor de actualizaciones respondió ${res.statusCode}';
        }
        final decoded = jsonDecode(res.body);
        if (decoded is! List) {
          throw 'Respuesta inesperada del servidor de actualizaciones';
        }
        seleccionada = _seleccionarReleaseParaCanal(decoded, canalConsulta);
        if (seleccionada != null || decoded.length < 20 ||
            res.headers['x-next-page'] == '') {
          break;
        }
      }
      if (seleccionada == null) {
        _cambiar(EstadoActualizacion.alDia);
        return;
      }

      final j = seleccionada;
      final etiqueta = (j['tag_name'] as String?) ?? '';
      final version = etiqueta.replaceFirst(_rePrefijoV, '');
      if (version.isEmpty) throw 'La release no tiene versión';

      final cambioAEstable =
          canalInstalado == CanalActualizacion.preview &&
          canalConsulta == CanalActualizacion.estable;
      final debeOfrecer = cambioAEstable
          ? version != _versionActual
          : esMasNueva(version, _versionActual);
      if (!debeOfrecer) {
        _cambiar(EstadoActualizacion.alDia);
        return;
      }

      versionDisponible = version;
      notas = j['description'] as String?;

      if (!_instalaSolo) {
        _cambiar(EstadoActualizacion.disponible);
        return;
      }

      _urlDescarga = _instaladorDe(j);
      _cambiar(EstadoActualizacion.disponible);
    } catch (e) {
      if (_disposed || generacion != _generacionBusqueda) return;
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
    }
  }

  /// Dirección del instalador de Windows de una release.
  static String _instaladorDe(Map<String, dynamic> release) {
    final assets = release['assets'] as Map<String, dynamic>?;
    final enlaces = (assets?['links'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    final exe = enlaces.where((enlace) {
      final url = enlace['url'] as String?;
      final uri = url == null ? null : Uri.tryParse(url);
      return uri != null && uri.path.toLowerCase().endsWith('.exe');
    });
    if (exe.isEmpty) throw 'La release no trae instalador';

    final url = exe.first['url'] as String;
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' || uri.host != _hostFiable) {
      throw 'La descarga no viene de $_hostFiable';
    }
    return url;
  }

  static final _uriProyecto =
      'https://$kHostActualizaciones/api/v4/projects/'
      '${Uri.encodeComponent(kProyectoActualizaciones)}';

  /// Las versiones que hay sin instalador.
  Future<Set<String>> _portables() async {
    try {
      final res = await _http.get(
        Uri.parse(
          '$_uriProyecto/packages?package_type=generic'
          '&package_name=$_paquetePortable&per_page=100',
        ),
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));
      return {
        for (final j in (jsonDecode(res.body) as List))
          if (j is Map && j['name'] == _paquetePortable) '${j['version']}',
      };
    } catch (_) {
      // Sin esta lista se pueden instalar igualmente.
      return const {};
    }
  }

  static const _paquetePortable = 'neofy-portable';

  /// Todas las versiones publicadas, de cualquier rama, de la más nueva a la más
  /// antigua y sin la que ya está puesta.
  Future<List<VersionPublicada>> otrasVersiones() async {
    final buscandoPortables = _portables();
    final uri = uriUltimaReleasePara(_canal);
    final versiones = <String, VersionPublicada>{};
    for (var pagina = 1; pagina <= 10; pagina++) {
      final res = await _http.get(
        uri.replace(queryParameters: {'per_page': '100', 'page': '$pagina'}),
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 404) break;
      if (res.statusCode != 200) {
        throw 'El servidor de actualizaciones respondió ${res.statusCode}';
      }
      final releases = jsonDecode(res.body);
      if (releases is! List) {
        throw 'Respuesta inesperada del servidor de actualizaciones';
      }
      for (final j in releases.whereType<Map<String, dynamic>>()) {
        final version = ((j['tag_name'] as String?)?.trim() ?? '')
            .replaceFirst(_rePrefijoV, '');
        if (version == _versionActual || !kRegexVersionValida.hasMatch(version)) {
          continue;
        }
        final String instalador;
        try {
          instalador = _instaladorDe(j);
        } catch (_) {
          // Sin un instalador fiable no se puede ofrecer.
          continue;
        }
        versiones[version] = VersionPublicada(
          version: version,
          instalador: instalador,
          fecha: DateTime.tryParse(j['released_at'] as String? ?? ''),
          notas: j['description'] as String?,
        );
      }
      if (releases.length < 100) break;
    }
    final portables = await buscandoPortables;
    return [
      for (final v in versiones.values)
        VersionPublicada(
          version: v.version,
          instalador: v.instalador,
          fecha: v.fecha,
          notas: v.notas,
          portable: portables.contains(v.version)
              ? '$_uriProyecto/packages/generic/$_paquetePortable/${v.version}'
                    '/NeoFy-${v.version}-windows-x64.zip'
              : null,
        ),
    ]..sort((a, b) => esMasNueva(a.version, b.version) ? -1 : 1);
  }

  /// Deja [elegida] lista para descargarse, aunque sea anterior a la instalada.
  bool elegir(VersionPublicada elegida) {
    if (ocupado || !_instalaSolo) return false;
    // Una búsqueda a medias no debe cambiar lo elegido.
    _generacionBusqueda++;
    versionDisponible = elegida.version;
    notas = elegida.notas;
    _urlDescarga = elegida.instalador;
    _instalador = null;
    progreso = 0;
    _elegida = true;
    _cambiar(EstadoActualizacion.disponible);
    return true;
  }

  Future<void> descargar() async {
    final url = _urlDescarga;
    if (url == null) return;
    progreso = 0;
    _cambiar(EstadoActualizacion.descargando);
    try {
      final req = http.Request('GET', Uri.parse(url));
      final res = await _http.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw 'La descarga falló (${res.statusCode})';
      final tipo = (res.headers['content-type'] ?? '').toLowerCase();
      if (tipo.startsWith('text/html')) {
        throw 'La descarga devolvió una página HTML en lugar del instalador';
      }

      final total = res.contentLength ?? 0;
      final destino = File(p.join(
          Directory.systemTemp.path, 'NeoFy-$versionDisponible-setup.exe'));
      final temporal = File('${destino.path}.part');
      final sink = temporal.openWrite();
      var recibidos = 0;
      var ultimoNotificado = -1.0;
      try {
        // Sin límite, una red que se corta a medias dejaba la barra parada.
        await for (final trozo in res.stream.timeout(
          const Duration(seconds: 30),
        )) {
          sink.add(trozo);
          recibidos += trozo.length;
          if (total > 0) {
            progreso = (recibidos / total).clamp(0.0, 1.0);
            if (!_disposed &&
                (progreso - ultimoNotificado >= 0.01 || progreso >= 1.0)) {
              ultimoNotificado = progreso;
              notifyListeners();
            }
          }
        }
        await sink.flush();
      } catch (_) {
        await sink.close();
        if (await temporal.exists()) {
          await temporal.delete().catchError((_) => temporal);
        }
        rethrow;
      }
      await sink.close();
      if (await destino.exists()) {
        await destino.delete().catchError((_) => destino);
      }
      await temporal.rename(destino.path);
      _instalador = destino;
      _cambiar(EstadoActualizacion.listaParaInstalar);
    } catch (e) {
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
    }
  }

  /// Vuelve a ofrecer la versión tras un fallo o si no se llegó a instalar.
  void volverAOfrecer() {
    if (_urlDescarga == null || estado == EstadoActualizacion.descargando) {
      return;
    }
    if (_elegida) {
      // La elegida a mano no es una novedad: se vuelve a mirar si hay alguna.
      _cambiar(EstadoActualizacion.reposo);
      unawaited(buscar());
      return;
    }
    _cambiar(EstadoActualizacion.disponible);
  }

  /// Instalación con la ventana del propio instalador. Solo se usa si no se
  /// puede abrir la pantalla de NeoFy.
  Future<bool> instalar() async {
    final exe = _instalador;
    if (exe == null || !exe.existsSync()) return false;
    try {
      await Process.start(
        exe.path,
        ['/SILENT', '/NOCANCEL', '/NORESTART'],
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (e) {
      error = '$e';
      _cambiar(EstadoActualizacion.fallo);
      return false;
    }
  }

  static Map<String, dynamic>? _seleccionarReleaseParaCanal(
    List<dynamic> releases,
    CanalActualizacion canal,
  ) {
    Map<String, dynamic>? mejor;
    String? mejorVersion;
    for (final item in releases) {
      if (item is! Map<String, dynamic>) continue;
      final etiqueta = (item['tag_name'] as String?)?.trim() ?? '';
      final version = etiqueta.replaceFirst(_rePrefijoV, '');
      if (!canal.coincideVersion(version)) continue;
      if (mejorVersion == null || esMasNueva(version, mejorVersion)) {
        mejor = item;
        mejorVersion = version;
      }
    }
    return mejor;
  }

  static bool esMasNueva(String candidata, String actual) {
    List<int> tramos(String v) => v
        .split(_reSeparadorVersion)
        .map((t) => int.tryParse(t) ?? 0)
        .toList();
    final a = tramos(candidata);
    final b = tramos(actual);
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  void _cambiar(EstadoActualizacion nuevo) {
    estado = nuevo;
    if (nuevo != EstadoActualizacion.fallo) error = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_httpPropio) _http.close();
    super.dispose();
  }
}

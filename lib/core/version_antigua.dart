import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// A esta dirección piden el token todas las versiones de NeoFy. Va entera en el
/// ejecutable, así que se puede cambiar por otra con las mismas letras.
const kDireccionSpotify = 'https://accounts.spotify.com/api/token';

/// La de este NeoFy, con las mismas letras si el puerto tiene cinco cifras.
String direccionPrestada(int puerto) =>
    'http://127.0.0.1:$puerto/neofy/api/token';

final _reDireccion = RegExp(
  '${RegExp.escape(kDireccionSpotify)}'
  r'|http://127\.0\.0\.1:\d{5}/neofy/api/token',
);

/// Lo que ha ido pidiendo cada versión: si falta uno, pide iniciar sesión.
const _permisos =
    'user-read-private user-read-email user-read-playback-state '
    'user-modify-playback-state user-read-currently-playing '
    'playlist-read-private playlist-read-collaborative '
    'playlist-modify-private playlist-modify-public user-library-read '
    'user-library-modify user-top-read user-read-recently-played '
    'user-follow-read user-follow-modify user-read-playback-position '
    'streaming';

/// Un NeoFy de otra época en su propia carpeta, con sus propios datos. Ni se
/// instala ni ve los ajustes y la sesión del actual.
class VersionAntigua {
  VersionAntigua({
    required this.version,
    required Directory raiz,
    http.Client? cliente,
  }) : carpeta = Directory(p.join(raiz.path, version)),
       _http = cliente ?? http.Client(),
       _httpPropio = cliente == null;

  final String version;
  final Directory carpeta;
  final http.Client _http;
  final bool _httpPropio;

  String get _programa => p.join(carpeta.path, 'programa');
  String get _datos => p.join(carpeta.path, 'datos');
  File get _ejecutable => File(p.join(_programa, 'neofy.exe'));

  /// `tar` se ha ejecutado entero.
  File get _completa => File(p.join(carpeta.path, 'completa'));

  bool get descargada => _completa.existsSync() && _ejecutable.existsSync();

  Future<void> descargar(
    String paquete,
    void Function(double fraccion) alAvanzar,
  ) async {
    await _quitarLasDemas();
    if (descargada) return;
    final programa = Directory(_programa);
    if (await programa.exists()) await programa.delete(recursive: true);
    await programa.create(recursive: true);
    final zip = File(p.join(carpeta.path, 'descarga.zip'));
    try {
      final res = await _http
          .send(http.Request('GET', Uri.parse(paquete)))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw 'La descarga falló (${res.statusCode})';
      final total = res.contentLength ?? 0;
      var recibidos = 0;
      final sink = zip.openWrite();
      try {
        await for (final trozo in res.stream.timeout(
          const Duration(seconds: 30),
        )) {
          sink.add(trozo);
          recibidos += trozo.length;
          if (total > 0) alAvanzar((recibidos / total).clamp(0.0, 1.0));
        }
      } finally {
        await sink.close();
      }
      // El de Windows: el de Git no abre archivos .zip.
      final tar = Platform.isWindows
          ? p.join(
              Platform.environment['SystemRoot'] ?? r'C:\Windows',
              'System32',
              'tar.exe',
            )
          : 'bsdtar';
      final r = await Process.run(tar, ['-xf', zip.path, '-C', _programa]);
      if (r.exitCode != 0 || !_ejecutable.existsSync()) {
        throw 'No se ha podido descomprimir NeoFy $version';
      }
      await _completa.writeAsString(version, flush: true);
    } finally {
      if (await zip.exists()) await zip.delete();
    }
  }

  /// Solo se guarda el programa de la última que se abre, que ocupa bastante. De
  /// las demás quedan sus datos.
  Future<void> _quitarLasDemas() async {
    if (!await carpeta.parent.exists()) return;
    await for (final e in carpeta.parent.list(followLinks: false)) {
      if (e is! Directory || p.equals(e.path, carpeta.path)) continue;
      for (final resto in [
        File(p.join(e.path, 'completa')),
        Directory(p.join(e.path, 'programa')),
      ]) {
        try {
          if (await resto.exists()) await resto.delete(recursive: true);
        } on FileSystemException {
          // Algo suyo sigue abierto: se quitará la próxima vez.
        }
      }
    }
  }

  /// Abre la versión. Con [token] se salta el login: en vez de a Spotify, le
  /// pide el token a este NeoFy, que sigue siendo el único con la sesión.
  Future<VersionAbierta> abrir({
    Future<String> Function()? token,
    String clientId = '',
    File? credencialesDeAudio,
  }) async {
    final datos = Directory(p.join(_datos, 'neofy'));
    await datos.create(recursive: true);
    final sesion = token == null ? null : await SesionPrestada.abrir(token);
    try {
      await _prepararLogin(datos, sesion, clientId);
      await _prepararAudio(
        datos,
        credencialesDeAudio,
        sinLogin: sesion != null,
      );
      final proceso = await Process.start(
        _ejecutable.path,
        const [],
        workingDirectory: _programa,
        environment: {
          'APPDATA': _datos,
          'LOCALAPPDATA': p.join(_datos, 'local'),
        },
      );
      unawaited(proceso.stdout.drain<void>());
      unawaited(proceso.stderr.drain<void>());
      return VersionAbierta._(proceso, sesion);
    } catch (_) {
      await sesion?.cerrar();
      rethrow;
    }
  }

  Future<void> _prepararLogin(
    Directory datos,
    SesionPrestada? sesion,
    String clientId,
  ) async {
    final tokens = File(p.join(datos.path, 'tokens.json'));
    final esta = await ponerDireccion(
      File(p.join(_programa, 'data', 'app.so')),
      sesion == null ? kDireccionSpotify : direccionPrestada(sesion.puerto),
    );
    if (sesion == null) {
      // La clave de la última vez ya no abre nada.
      if (await tokens.exists() &&
          (await tokens.readAsString()).contains(SesionPrestada.prefijo)) {
        await tokens.delete();
      }
      return;
    }
    if (!esta) throw 'NeoFy $version no permite saltarse el login';
    await tokens.writeAsString(
      jsonEncode({'refresh_token': sesion.clave, 'scope': _permisos}),
    );
    final config = File(p.join(datos.path, 'config.json'));
    if (!await config.exists()) {
      await config.writeAsString(jsonEncode({'clientId': clientId}));
    }
  }

  /// El audio tiene su propio login. Sin credenciales que dejarle se aparta
  /// librespot, o abriría el navegador para pedirlas.
  Future<void> _prepararAudio(
    Directory datos,
    File? credenciales, {
    required bool sinLogin,
  }) async {
    final hay = credenciales != null && await credenciales.exists();
    if (sinLogin && hay) {
      final destino = Directory(p.join(datos.path, 'librespot'));
      await destino.create(recursive: true);
      await credenciales.copy(p.join(destino.path, 'credentials.json'));
    }
    final librespot = File(p.join(_programa, 'librespot.exe'));
    final apartado = File('${librespot.path}.apartado');
    if (sinLogin && !hay) {
      if (await librespot.exists()) await librespot.rename(apartado.path);
    } else if (await apartado.exists()) {
      await apartado.rename(librespot.path);
    }
  }

  void cerrar() {
    if (_httpPropio) _http.close();
  }
}

/// Hace que un ejecutable pida el token a [direccion], venga de la de Spotify o
/// de la que se le puso la última vez. `false` si no tiene ninguna.
Future<bool> ponerDireccion(File ejecutable, String direccion) async {
  if (direccion.length != kDireccionSpotify.length) {
    throw ArgumentError('La dirección debe medir lo mismo que la de Spotify');
  }
  final bytes = await ejecutable.readAsBytes();
  final sitios = _reDireccion.allMatches(latin1.decode(bytes)).toList();
  if (sitios.isEmpty) return false;
  for (final sitio in sitios) {
    bytes.setAll(sitio.start, latin1.encode(direccion));
  }
  await ejecutable.writeAsBytes(bytes, flush: true);
  return true;
}

/// Da el token de este NeoFy a la versión antigua, y solo a ella: tiene que
/// enseñar una clave distinta cada vez. Nunca sale del equipo.
class SesionPrestada {
  SesionPrestada._(this._servidor, this.clave, this._token) {
    _servidor.listen((peticion) => unawaited(_atender(peticion)));
  }

  static const prefijo = 'neofy-prestada-';

  final HttpServer _servidor;
  final String clave;
  final Future<String> Function() _token;

  int get puerto => _servidor.port;

  static Future<SesionPrestada> abrir(Future<String> Function() token) async {
    final azar = Random.secure();
    final clave = List.generate(
      32,
      (_) => azar.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return SesionPrestada._(
      // Uno libre, el que dé el sistema: siempre son de cinco cifras.
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      '$prefijo$clave',
      token,
    );
  }

  Future<void> _atender(HttpRequest peticion) async {
    final res = peticion.response;
    try {
      // Con un 400 las versiones antiguas cierran la sesión: se evita.
      res.statusCode = HttpStatus.forbidden;
      if (peticion.method == 'POST' && peticion.uri.path.endsWith('/api/token')) {
        final datos = Uri.splitQueryString(
          await utf8.decodeStream(peticion.take(64)),
        );
        if (datos['refresh_token'] == clave) {
          final token = await _token();
          res
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'access_token': token,
                'token_type': 'Bearer',
                // Que vuelva pronto: al de verdad puede quedarle poco.
                'expires_in': 300,
                'scope': _permisos,
              }),
            );
        }
      }
    } catch (_) {
      // Sin sesión o sin conexión: entra igual, pero sin tu biblioteca.
      res.statusCode = HttpStatus.serviceUnavailable;
    } finally {
      await res.close().catchError((_) => res);
    }
  }

  Future<void> cerrar() => _servidor.close(force: true);
}

/// Una versión antigua en marcha.
class VersionAbierta {
  VersionAbierta._(this._proceso, this._sesion) {
    fin = _proceso.exitCode.then((_) => _sesion?.cerrar());
  }

  final Process _proceso;
  final SesionPrestada? _sesion;

  /// Se ha cerrado, desde aquí o desde su icono junto al reloj.
  late final Future<void> fin;

  /// La cierra con todo lo que haya abierto.
  Future<void> cerrar() async {
    if (Platform.isWindows) {
      await Process.run('taskkill', ['/PID', '${_proceso.pid}', '/T', '/F']);
    } else {
      _proceso.kill();
    }
    await fin.timeout(const Duration(seconds: 5), onTimeout: () {});
  }
}

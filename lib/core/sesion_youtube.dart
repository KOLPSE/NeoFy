import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:neofy_core/cuenta_youtube.dart';
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'spotify_web_auth.dart' show SpotifyWebAuth, WebviewFactory;

export 'package:neofy_core/cuenta_youtube.dart';

class SesionYouTubeException implements Exception {
  const SesionYouTubeException(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Almacén cifrado del sistema (DPAPI en Windows, el llavero en Linux).
abstract interface class AlmacenSeguro {
  Future<String?> leer(String clave);
  Future<void> guardar(String clave, String valor);
  Future<void> borrar(String clave);
}

class AlmacenDelSistema implements AlmacenSeguro {
  const AlmacenDelSistema();

  static const _almacen = FlutterSecureStorage();

  /// En Windows el almacén borra su archivo en cuanto no puede descifrarlo una
  /// vez, aunque sea un fallo pasajero o una escritura a medias al apagar el
  /// equipo. Se guarda al lado una copia, igual de cifrada, para recuperarlo.
  static File? get _archivo {
    final base = Platform.isWindows ? Platform.environment['APPDATA'] : null;
    return base == null
        ? null
        : File(p.join(base, 'xyz.neogex', 'NeoFy', 'flutter_secure_storage.dat'));
  }

  static File get _copia => File(p.join(appDataDir().path, 'youtube_sesion.bak'));

  static Future<void> _copiar(File origen, File destino) async {
    try {
      if (!await origen.exists()) return;
      await destino.parent.create(recursive: true);
      final tmp = await origen.copy('${destino.path}.tmp');
      await tmp.rename(destino.path);
    } catch (_) {}
  }

  @override
  Future<String?> leer(String clave) async {
    final archivo = _archivo;
    if (archivo == null) return _almacen.read(key: clave);
    try {
      final valor = await _almacen.read(key: clave);
      if (valor != null) {
        if (!await _copia.exists()) await _copiar(archivo, _copia);
        return valor;
      }
    } catch (_) {}
    if (!await _copia.exists()) return null;
    await _copiar(_copia, archivo);
    return _almacen.read(key: clave);
  }

  @override
  Future<void> guardar(String clave, String valor) async {
    await _almacen.write(key: clave, value: valor);
    if (_archivo case final archivo?) await _copiar(archivo, _copia);
  }

  @override
  Future<void> borrar(String clave) async {
    if (_archivo != null && await _copia.exists()) await _copia.delete();
    await _almacen.delete(key: clave);
  }
}

/// Cuenta de YouTube del modo sin Premium. Se inicia una vez en una ventana de
/// NeoFy, se guarda cifrada y se recupera al abrir la app.
class SesionYouTube extends ChangeNotifier with CuentaYouTube {
  SesionYouTube({
    this._almacen = const AlmacenDelSistema(),
    this._crearVentana,
    this._perfil,
  });

  static const String claveAlmacen = 'neofy_youtube_v1';
  static const String origen = CuentaYouTube.origen;

  static final String _urlAcceso = Uri.https(
    'accounts.google.com',
    '/ServiceLogin',
    {
      'service': 'youtube',
      'uilel': '3',
      'passive': 'true',
      'continue': 'https://www.youtube.com/signin'
          '?action_handle_signin=true&app=desktop&next=%2F',
    },
  ).toString();

  final AlmacenSeguro _almacen;
  final WebviewFactory? _crearVentana;
  final Directory? _perfil;

  Future<void>? _carga;
  Future<void>? _inicio;

  // ----------------------------------------------------------------- guardado

  /// Recupera la sesión guardada. Quien vaya a pedir audio la espera, para que
  /// la primera canción tras abrir la app ya salga con ella.
  @override
  Future<void> cargar() => _carga ??= _cargar();

  /// Lecturas fallidas seguidas: el llavero puede tardar en estar listo al
  /// iniciar el equipo, y darlo por vacío pedía iniciar sesión otra vez.
  int _lecturasFallidas = 0;

  Future<void> _cargar() async {
    try {
      final guardada = await _almacen.leer(claveAlmacen);
      if (guardada != null && guardada.isNotEmpty) {
        sesionDescodificada(guardada);
      }
    } catch (_) {
      // Llavero bloqueado o datos ilegibles: se vuelve a mirar con la
      // siguiente canción y, si no, se podrá iniciar sesión.
      if (++_lecturasFallidas < 5) {
        scheduleMicrotask(() => _carga = null);
        return;
      }
    }
    if (!activa) await _recuperarDelPerfil();
    if (activa) notifyListeners();
  }

  @override
  @protected
  Future<void> guardarSesion() => _escritura = _escritura
      .catchError((_) {})
      .then((_) async {
        if (activa) await _almacen.guardar(claveAlmacen, sesionCodificada());
      });

  /// Las cookies renovadas pueden llegar a la vez: se escriben por turnos.
  Future<void> _escritura = Future.value();

  Directory get _dirPerfil =>
      _perfil ?? Directory(p.join(cacheDir().path, 'youtube_web'));

  /// La 1.7.3.132 dejaba la sesión en el perfil de su ventana web. Se pasa al
  /// almacén cifrado para no pedirla otra vez.
  Future<void> _recuperarDelPerfil() async {
    if (_crearVentana == null && !Platform.isWindows) return;
    if (!_dirPerfil.existsSync()) return;
    Webview? ventana;
    try {
      ventana = await _abrir(oculta: true).timeout(const Duration(seconds: 15));
      aplicarSesion(await _leerCookies(ventana).timeout(const Duration(seconds: 5)));
      if (activa) await guardarSesion();
    } catch (_) {
    } finally {
      try {
        ventana?.close();
      } catch (_) {}
    }
    if (activa) unawaited(_borrarPerfil());
  }

  Future<void> _borrarPerfil() async {
    // WebView2 tarda un momento en soltar los archivos.
    for (var i = 0; i < 6; i++) {
      try {
        if (await _dirPerfil.exists()) await _dirPerfil.delete(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  // ------------------------------------------------------------------- acceso

  Future<Webview> _abrir({required bool oculta}) {
    final config = CreateConfiguration(
      title: 'YouTube · NeoFy',
      windowWidth: 960,
      windowHeight: 740,
      titleBarHeight: 0,
      userDataFolderWindows: _dirPerfil.path,
      openHidden: oculta,
    );
    final crear = _crearVentana;
    return crear != null
        ? crear(config)
        : WebviewWindow.create(configuration: config);
  }

  static Future<List<CookieYouTube>> _leerCookies(Webview ventana) async => CuentaYouTube.filtrar([
        for (final c in await ventana.getAllCookies())
          CookieYouTube(
            nombre: c.name,
            valor: c.value,
            dominio: c.domain,
            ruta: c.path,
            caduca: c.sessionOnly || c.expires == null
                ? null
                : c.expires!.millisecondsSinceEpoch ~/ 1000,
            segura: c.secure,
          ),
      ]);

  /// Abre la página de acceso de Google y termina cuando hay sesión.
  Future<void> iniciar() =>
      _inicio ??= _iniciar().whenComplete(() => _inicio = null);

  Future<void> _iniciar() async {
    await cargar();
    if (_crearVentana == null && !await WebviewWindow.isWebviewAvailable()) {
      throw SesionYouTubeException(
        Platform.isWindows
            ? 'Instala Microsoft Edge WebView2 para iniciar sesión en YouTube.'
            : 'Instala webkit2gtk-4.1 para iniciar sesión en YouTube.',
      );
    }
    final ventana = await _abrir(oculta: false);
    final fin = Completer<void>();
    unawaited(ventana.onClose.whenComplete(() {
      if (!fin.isCompleted) {
        fin.completeError(const SesionYouTubeException(
          'Se cerró la ventana antes de iniciar sesión en YouTube.',
        ));
      }
    }));
    var mirando = false;
    Future<void> mirar() async {
      if (mirando || fin.isCompleted) return;
      mirando = true;
      try {
        final pagina = SpotifyWebAuth.parseJsJsonResult(
          await ventana.evaluateJavaScript(jsPagina),
        );
        final host = pagina?['host']?.toString();
        if (host != 'www.youtube.com' && host != 'm.youtube.com') return;
        final cookies = await _leerCookies(ventana);
        if (!CuentaYouTube.suficientes(cookies) || fin.isCompleted) return;
        aplicarSesion(
          cookies,
          visitorData: pagina?['visitorData']?.toString(),
          datasyncId: pagina?['datasyncId']?.toString(),
          indice: pagina?['indice']?.toString(),
        );
        fin.complete();
      } catch (_) {
        // La página está cambiando: se vuelve a mirar enseguida.
      } finally {
        mirando = false;
      }
    }

    final sondeo = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => unawaited(mirar()),
    );
    try {
      ventana.launch(_urlAcceso);
      await fin.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw const SesionYouTubeException(
          'Se agotó el tiempo para iniciar sesión en YouTube.',
        ),
      );
    } finally {
      sondeo.cancel();
      try {
        ventana.close();
      } catch (_) {}
      // La sesión queda solo en el almacén cifrado. Un perfil abierto, además,
      // seguiría renovando las cookies e invalidaría las guardadas.
      unawaited(_borrarPerfil());
    }
    notifyListeners();
    try {
      await guardarSesion();
    } catch (_) {
      throw const SesionYouTubeException(
        'Sesión iniciada, pero el sistema no permite guardarla. Tendrás que repetirla al volver a abrir NeoFy.',
      );
    }
  }

  Future<void> cerrar() async {
    aplicarSesion(const []);
    notifyListeners();
    try {
      await _escritura;
    } catch (_) {}
    try {
      await _almacen.borrar(claveAlmacen);
    } catch (_) {}
    await _borrarPerfil();
  }

  @visibleForTesting
  static const String jsPagina = r'''
(()=>{const g=k=>window.ytcfg&&window.ytcfg.get?window.ytcfg.get(k)||'':'';
return JSON.stringify({host:location.hostname,visitorData:g('VISITOR_DATA'),
datasyncId:g('DATASYNC_ID'),indice:String(g('SESSION_INDEX')||'0')});})()
''';
}

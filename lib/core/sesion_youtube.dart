import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'spotify_web_auth.dart' show SpotifyWebAuth, WebviewFactory;

class SesionYouTubeException implements Exception {
  const SesionYouTubeException(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

@immutable
class CookieYouTube {
  const CookieYouTube({
    required this.nombre,
    required this.valor,
    required this.dominio,
    this.ruta = '/',
    this.caduca,
    this.segura = true,
  });

  final String nombre;
  final String valor;
  final String dominio;
  final String ruta;

  /// Segundos desde 1970, o `null` si dura lo que la sesión.
  final int? caduca;
  final bool segura;

  bool caducadaEn(int ahora) => caduca != null && caduca! > 0 && caduca! <= ahora;

  Map<String, dynamic> toJson() => {
        'name': nombre,
        'value': valor,
        'domain': dominio,
        'path': ruta,
        'expires': caduca,
        'secure': segura,
      };

  factory CookieYouTube.fromJson(Map<dynamic, dynamic> json) => CookieYouTube(
        nombre: json['name']?.toString() ?? '',
        valor: json['value']?.toString() ?? '',
        dominio: json['domain']?.toString() ?? '',
        ruta: json['path']?.toString() ?? '/',
        caduca: (json['expires'] as num?)?.toInt(),
        segura: json['secure'] != false,
      );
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

  @override
  Future<String?> leer(String clave) => _almacen.read(key: clave);
  @override
  Future<void> guardar(String clave, String valor) =>
      _almacen.write(key: clave, value: valor);
  @override
  Future<void> borrar(String clave) => _almacen.delete(key: clave);
}

/// Cuenta de YouTube del modo sin Premium. Se inicia una vez en una ventana de
/// NeoFy, se guarda cifrada y se recupera al abrir la app.
class SesionYouTube extends ChangeNotifier {
  SesionYouTube({
    this._almacen = const AlmacenDelSistema(),
    this._crearVentana,
    this._perfil,
  });

  static const String claveAlmacen = 'neofy_youtube_v1';
  static const String origen = 'https://www.youtube.com';

  static const _firmas = {'SAPISID', '__Secure-3PAPISID', '__Secure-1PAPISID'};
  static const _dominios = ['youtube.com', '.youtube.com', 'www.youtube.com'];
  static const _navegador =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
  static final _noImprimible = RegExp(r'[^\x21-\x7E]');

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

  List<CookieYouTube> _cookies = const [];
  String? _visitorData;
  String? _datasyncId;
  String _indice = '0';
  Future<void>? _carga;
  Future<void>? _inicio;

  bool get activa => suficientes(_cookies);
  String? get visitorData => _visitorData;
  String get indice => _indice;

  /// `DATASYNC_ID` es `canal||usuario` en un canal de marca y `usuario||` en el
  /// canal principal. Confundirlos hace que YouTube rechace la petición.
  ({String? canal, String? usuario}) get _identidad {
    final partes = (_datasyncId ?? '').split('||');
    final primero = partes.first.trim();
    final segundo = partes.length > 1 ? partes[1].trim() : '';
    if (segundo.isNotEmpty) {
      return (canal: primero.isEmpty ? null : primero, usuario: segundo);
    }
    return (canal: null, usuario: primero.isEmpty ? null : primero);
  }

  /// Canal de marca elegido en YouTube, si no es el principal.
  String? get canalDelegado => _identidad.canal;

  String? get _idUsuario => _identidad.usuario;

  static int _ahora() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  static bool suficientes(List<CookieYouTube> cookies) {
    final ahora = _ahora();
    final nombres = {
      for (final c in cookies)
        if (c.valor.isNotEmpty && !c.caducadaEn(ahora)) c.nombre,
    };
    return nombres.contains('LOGIN_INFO') && nombres.any(_firmas.contains);
  }

  /// Deja solo las cookies vigentes de YouTube, una por nombre. En Windows cada
  /// texto llega con un nulo final, que aquí se quita.
  static List<CookieYouTube> filtrar(Iterable<CookieYouTube> origen) {
    final ahora = _ahora();
    final porNombre = <String, CookieYouTube>{};
    for (final c in origen) {
      final dominio = c.dominio.replaceAll(_noImprimible, '').toLowerCase();
      final prioridad = _dominios.indexOf(dominio);
      final nombre = c.nombre.replaceAll(_noImprimible, '');
      final valor = c.valor.replaceAll(_noImprimible, '');
      if (prioridad < 0 || nombre.isEmpty || valor.isEmpty) continue;
      if (c.caducadaEn(ahora)) continue;
      final previa = porNombre[nombre];
      if (previa != null && _dominios.indexOf(previa.dominio) > prioridad) {
        continue;
      }
      final ruta = c.ruta.replaceAll(_noImprimible, '');
      porNombre[nombre] = CookieYouTube(
        nombre: nombre,
        valor: valor,
        dominio: dominio,
        ruta: ruta.isEmpty ? '/' : ruta,
        caduca: c.caduca,
        segura: c.segura,
      );
    }
    return List.unmodifiable(porNombre.values);
  }

  String? _valor(String nombre) {
    for (final c in _cookies) {
      if (c.nombre == nombre) return c.valor;
    }
    return null;
  }

  /// Cabeceras con las que la web de YouTube identifica a la cuenta.
  Map<String, String> cabeceras({int? segundos}) {
    final momento = segundos ?? _ahora();
    final usuario = _idUsuario;
    String? firma(String esquema, String? sid) {
      if (sid == null) return null;
      final texto = [?usuario, '$momento', sid, origen].join(' ');
      final resumen = sha1.convert(utf8.encode(texto));
      return '$esquema ${momento}_$resumen${usuario == null ? '' : '_u'}';
    }

    return {
      'Cookie': _cookies.map((c) => '${c.nombre}=${c.valor}').join('; '),
      'Authorization': [
        ?firma('SAPISIDHASH', _valor('SAPISID') ?? _valor('__Secure-3PAPISID')),
        ?firma('SAPISID1PHASH', _valor('__Secure-1PAPISID')),
        ?firma('SAPISID3PHASH', _valor('__Secure-3PAPISID')),
      ].join(' '),
      'X-Goog-AuthUser': _indice,
      'X-Goog-PageId': ?canalDelegado,
      'X-Origin': origen,
      'X-Youtube-Bootstrap-Logged-In': 'true',
    };
  }

  /// Las cookies en el formato que lee yt-dlp.
  String comoNetscape() {
    final respaldo = _ahora() + 86400;
    return [
      '# Netscape HTTP Cookie File',
      for (final c in _cookies)
        [
          c.dominio,
          c.dominio.startsWith('.') ? 'TRUE' : 'FALSE',
          c.ruta,
          c.segura ? 'TRUE' : 'FALSE',
          '${(c.caduca ?? 0) > 0 ? c.caduca : respaldo}',
          c.nombre,
          c.valor,
        ].join('\t'),
      '',
    ].join('\n');
  }

  // ----------------------------------------------------------------- guardado

  /// Recupera la sesión guardada. Quien vaya a pedir audio la espera, para que
  /// la primera canción tras abrir la app ya salga con ella.
  Future<void> cargar() => _carga ??= _cargar();

  Future<void> _cargar() async {
    try {
      final guardada = await _almacen.leer(claveAlmacen);
      if (guardada != null && guardada.isNotEmpty) {
        final json = jsonDecode(utf8.decode(base64Url.decode(guardada))) as Map;
        _aplicar(
          filtrar((json['cookies'] as List).whereType<Map>().map(CookieYouTube.fromJson)),
          visitorData: json['visitorData'] as String?,
          datasyncId: json['datasyncId'] as String?,
          indice: json['indice'] as String?,
        );
      }
    } catch (_) {
      // Llavero bloqueado o datos ilegibles: se podrá volver a iniciar sesión.
    }
    if (!activa) await _recuperarDelPerfil();
    if (activa) notifyListeners();
  }

  void _aplicar(
    List<CookieYouTube> cookies, {
    String? visitorData,
    String? datasyncId,
    String? indice,
  }) {
    _cookies = suficientes(cookies) ? cookies : const [];
    _visitorData = visitorData;
    _datasyncId = datasyncId;
    _indice = indice == null || indice.isEmpty ? '0' : indice;
  }

  Future<void> _guardar() => _almacen.guardar(
        claveAlmacen,
        base64Url.encode(utf8.encode(jsonEncode({
          'cookies': _cookies,
          'visitorData': _visitorData,
          'datasyncId': _datasyncId,
          'indice': _indice,
        }))),
      );

  Future<void>? _datos;

  /// Identificador de visitante de la cuenta. Es lo que permite usar las vías
  /// inmediatas: con uno anónimo YouTube pide demostrar que no es un bot. Si la
  /// sesión se guardó sin él, se lee de la portada de YouTube.
  Future<String?> visitante(http.Client cliente) async {
    await cargar();
    if (!activa) return null;
    if ((_visitorData ?? '').isEmpty) {
      await (_datos ??= _completar(cliente).whenComplete(() => _datos = null));
    }
    return _visitorData;
  }

  Future<void> _completar(http.Client cliente) async {
    try {
      final res = await cliente.get(
        Uri.https('www.youtube.com', '/'),
        headers: {'Cookie': cabeceras()['Cookie']!, 'User-Agent': _navegador},
      ).timeout(const Duration(seconds: 8));
      final html = res.body;
      String? dato(String clave) {
        final m = RegExp('"$clave":("(?:[^"\\\\]|\\\\.)*")').firstMatch(html);
        return m == null ? null : jsonDecode(m[1]!) as String;
      }

      final visitante = dato('VISITOR_DATA');
      if (!html.contains('"LOGGED_IN":true') || visitante == null) return;
      _visitorData = visitante;
      _datasyncId = dato('DATASYNC_ID') ?? _datasyncId;
      _indice = dato('SESSION_INDEX') ?? _indice;
      await _guardar();
    } catch (_) {
      // Sin red o página distinta: se reintenta con la siguiente canción.
    }
  }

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
      _aplicar(await _leerCookies(ventana).timeout(const Duration(seconds: 5)));
      if (activa) await _guardar();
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

  static Future<List<CookieYouTube>> _leerCookies(Webview ventana) async => filtrar([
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
        if (!suficientes(cookies) || fin.isCompleted) return;
        _aplicar(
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
      await _guardar();
    } catch (_) {
      throw const SesionYouTubeException(
        'Sesión iniciada, pero el sistema no permite guardarla. Tendrás que repetirla al volver a abrir NeoFy.',
      );
    }
  }

  Future<void> cerrar() async {
    _aplicar(const []);
    notifyListeners();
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

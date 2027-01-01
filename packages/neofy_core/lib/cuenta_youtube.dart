import 'dart:async';
import 'dart:convert';
import 'dart:io' show Cookie;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';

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

/// Cuenta de YouTube con la que suena la música sin Premium. Cada app pone
/// cómo se inicia y dónde se guarda cifrada.
mixin CuentaYouTube {
  static const String origen = 'https://www.youtube.com';

  static const _firmas = {'SAPISID', '__Secure-3PAPISID', '__Secure-1PAPISID'};
  static const _dominios = ['youtube.com', '.youtube.com', 'www.youtube.com'];
  static const _navegador =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
  static final _noImprimible = RegExp(r'[^\x21-\x7E]');


  List<CookieYouTube> _cookies = const [];
  String? _visitorData;
  String? _datasyncId;
  String _indice = '0';

  /// Espera a la sesión guardada, si la hay.
  Future<void> cargar();

  /// Escribe [sesionCodificada] en el almacén cifrado de la app.
  @protected
  Future<void> guardarSesion();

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

  /// Cambian en cada respuesta y no identifican a la cuenta: se usan las
  /// nuevas, pero no se escribe en el disco solo por ellas.
  static const _pasajeras = {'SIDCC', '__Secure-1PSIDCC', '__Secure-3PSIDCC'};

  /// YouTube va cambiando las cookies de la cuenta y al cabo de un tiempo deja
  /// de aceptar las viejas: quedarse con las del primer día obligaba a iniciar
  /// sesión cada poco.
  Future<void> renovarCookies(Iterable<CookieYouTube> recibidas) async {
    if (!activa) return;
    final nuevas = {
      for (final c in filtrar(recibidas))
        if (c.valor != 'EXPIRED') c.nombre: c,
    };
    var guardar = false;
    final juntas = <CookieYouTube>[];
    for (final c in _cookies) {
      final n = nuevas.remove(c.nombre);
      if (n == null || (n.valor == c.valor && n.caduca == c.caduca)) {
        juntas.add(c);
        continue;
      }
      juntas.add(_con(n, c.dominio));
      if (n.valor != c.valor && !_pasajeras.contains(c.nombre)) guardar = true;
    }
    for (final n in nuevas.values) {
      juntas.add(_con(n, '.youtube.com'));
      if (!_pasajeras.contains(n.nombre)) guardar = true;
    }
    if (!suficientes(juntas)) return;
    _cookies = List.unmodifiable(juntas);
    if (!guardar) return;
    try {
      await guardarSesion();
    } catch (_) {
      // Valen mientras la app siga abierta.
    }
  }

  static CookieYouTube _con(CookieYouTube c, String dominio) => CookieYouTube(
    nombre: c.nombre,
    valor: c.valor,
    dominio: dominio,
    ruta: c.ruta,
    caduca: c.caduca,
    segura: c.segura,
  );

  /// Cookies que trae una respuesta de YouTube pedida con [cabeceras].
  Future<void> renovarCon(http.BaseResponse respuesta) async {
    final recibidas = respuesta.headersSplitValues['set-cookie'];
    if (recibidas == null || recibidas.isEmpty) return;
    // Puede llegar tarde, con otra cuenta ya iniciada.
    final firma = _valor('SAPISID') ?? _valor('__Secure-3PAPISID');
    final enviadas = respuesta.request?.headers['Cookie'] ?? '';
    if (firma == null || !enviadas.contains(firma)) return;
    await renovarCookies([
      for (final texto in recibidas) ?_deSetCookie(texto),
    ]);
  }

  static CookieYouTube? _deSetCookie(String texto) {
    try {
      final c = Cookie.fromSetCookieValue(texto);
      final edad = c.maxAge;
      return CookieYouTube(
        nombre: c.name,
        valor: c.value,
        dominio: c.domain ?? 'www.youtube.com',
        ruta: c.path ?? '/',
        caduca: edad != null
            ? _ahora() + edad
            : c.expires == null
            ? null
            : c.expires!.millisecondsSinceEpoch ~/ 1000,
        segura: c.secure,
      );
    } catch (_) {
      return null;
    }
  }

  /// Cookies tal como las deja yt-dlp en su archivo al terminar.
  Future<void> renovarDesdeNetscape(String texto) => renovarCookies([
    for (final linea in const LineSplitter().convert(texto))
      if (linea.replaceFirst('#HttpOnly_', '').split('\t') case [
        final dominio,
        _,
        final ruta,
        final segura,
        final caduca,
        final nombre,
        final valor,
      ] when !dominio.startsWith('#'))
        CookieYouTube(
          nombre: nombre,
          valor: valor,
          dominio: dominio,
          ruta: ruta,
          caduca: int.tryParse(caduca),
          segura: segura == 'TRUE',
        ),
  ]);

  static const Duration _vigenciaComprobacion = Duration(minutes: 5);
  DateTime? _comprobadaEn;
  Future<bool?>? _comprobando;

  /// Pregunta a YouTube si la cuenta sigue iniciada; `null` si no se puede
  /// saber. Un aviso de bot o una canción sin audio no significan que haya
  /// caducado.
  Future<bool?> comprobar(http.Client cliente) async {
    await cargar();
    if (!activa) return false;
    final ultima = _comprobadaEn;
    if (ultima != null &&
        DateTime.now().difference(ultima) < _vigenciaComprobacion) {
      return true;
    }
    return _comprobando ??= _preguntar(cliente).whenComplete(() {
      _comprobando = null;
    });
  }

  Future<bool?> _preguntar(http.Client cliente) async {
    try {
      final html = (await _portada(cliente)).body;
      if (html.contains('"LOGGED_IN":true')) {
        _comprobadaEn = DateTime.now();
        return true;
      }
      return html.contains('"LOGGED_IN":false') ? false : null;
    } catch (_) {
      return null;
    }
  }

  Future<http.Response> _portada(http.Client cliente) async {
    final res = await cliente.get(
      Uri.https('www.youtube.com', '/'),
      headers: {'Cookie': cabeceras()['Cookie']!, 'User-Agent': _navegador},
    ).timeout(const Duration(seconds: 8));
    unawaited(renovarCon(res));
    return res;
  }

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
      final html = (await _portada(cliente)).body;
      String? dato(String clave) {
        final m = RegExp('"$clave":("(?:[^"\\\\]|\\\\.)*")').firstMatch(html);
        return m == null ? null : jsonDecode(m[1]!) as String;
      }

      final visitante = dato('VISITOR_DATA');
      if (!html.contains('"LOGGED_IN":true') || visitante == null) return;
      _visitorData = visitante;
      _datasyncId = dato('DATASYNC_ID') ?? _datasyncId;
      _indice = dato('SESSION_INDEX') ?? _indice;
      await guardarSesion();
    } catch (_) {
      // Sin red o página distinta: se reintenta con la siguiente canción.
    }
  }

  // -------------------------------------------------------------------- estado

  void aplicarSesion(
    List<CookieYouTube> cookies, {
    String? visitorData,
    String? datasyncId,
    String? indice,
  }) {
    _cookies = suficientes(cookies) ? cookies : const [];
    _comprobadaEn = null;
    _visitorData = visitorData;
    _datasyncId = datasyncId;
    _indice = indice == null || indice.isEmpty ? '0' : indice;
  }

  Map<String, dynamic> sesionAJson() => {
        'cookies': [for (final c in _cookies) c.toJson()],
        'visitorData': _visitorData,
        'datasyncId': _datasyncId,
        'indice': _indice,
      };

  void sesionDeJson(Map<dynamic, dynamic> json) => aplicarSesion(
        filtrar((json['cookies'] as List).whereType<Map>().map(CookieYouTube.fromJson)),
        visitorData: json['visitorData'] as String?,
        datasyncId: json['datasyncId'] as String?,
        indice: json['indice'] as String?,
      );

  String sesionCodificada() =>
      base64Url.encode(utf8.encode(jsonEncode(sesionAJson())));

  void sesionDescodificada(String texto) =>
      sesionDeJson(jsonDecode(utf8.decode(base64Url.decode(texto))) as Map);
}

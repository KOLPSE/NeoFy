import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'acceso_youtube.dart';
import 'audio_con_sesion.dart';
import 'procesos.dart';

/// Stream de audio directo resuelto y listo para el sidecar Rust.
@immutable
class ResolvedAudioStream {
  const ResolvedAudioStream({
    required this.videoId,
    required this.url,
    required this.mimeType,
    required this.bitrate,
    required this.expiresAt,
    required this.userAgent,
    required this.clientName,
    this.contentLength,
    this.durationMs,
  });

  final String videoId;
  final String url;
  final String mimeType;
  final int bitrate;
  final int? contentLength;
  final int? durationMs;
  final DateTime expiresAt;
  final String userAgent;
  final String clientName;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Map<String, dynamic> aJson() => {
        'id': videoId,
        'url': url,
        'tipo': mimeType,
        'kbps': bitrate,
        'ms': durationMs,
        'caduca': expiresAt.millisecondsSinceEpoch,
        'agente': userAgent,
        'via': clientName,
      };

  factory ResolvedAudioStream.deJson(Map<String, dynamic> j) =>
      ResolvedAudioStream(
        videoId: j['id'] as String,
        url: j['url'] as String,
        mimeType: j['tipo'] as String,
        bitrate: j['kbps'] as int,
        durationMs: j['ms'] as int?,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(j['caduca'] as int),
        userAgent: j['agente'] as String,
        clientName: j['via'] as String,
      );

  ResolvedAudioStream conUrl(String nueva) => ResolvedAudioStream(
        videoId: videoId,
        url: nueva,
        mimeType: mimeType,
        bitrate: bitrate,
        expiresAt: expiresAt,
        userAgent: userAgent,
        clientName: clientName,
        contentLength: contentLength,
        durationMs: durationMs,
      );
}

@immutable
class _InnertubePlayerClient {
  const _InnertubePlayerClient({
    required this.name,
    required this.version,
    required this.userAgent,
    required this.timeout,
    required this.clientPayload,
  });

  final String name;
  final String version;
  final String userAgent;
  final Duration timeout;
  final Map<String, dynamic> clientPayload;
}

typedef InnertubePlayerPostFn = Future<Map<String, dynamic>?> Function(
  String videoId,
  String clientName,
  Map<String, dynamic> body,
  Map<String, String> headers,
  Duration timeout,
);

/// Resuelve el audio con la cuenta de YouTube; `null` si no hay sesión.
typedef ResolverConSesion = Future<ResolvedAudioStream?> Function(
  String videoId, {
  Set<String> excluir,
});

typedef YtDlpResolverFn = Future<ResolvedAudioStream?> Function(String videoId);

/// Resuelve URLs directas de audio AAC/M4A desde YouTube sin dependencias de
/// navegador ni `libmpv`.
///
/// Usa la cascada Innertube `/youtubei/v1/player`:
/// `ANDROID_VR` -> `VISIONOS` -> `ANDROID`, con `visitorData` cacheado desde
/// `/sw.js_data` (tope de 120 ms la primera vez) y respaldo de `yt-dlp` cuando
/// los clientes Innertube fallan o devuelven HTTP 403. Si YouTube exige una
/// cuenta, se usa la del usuario ([AudioConSesion]).
class AudioStreamResolver {
  AudioStreamResolver({
    http.Client? httpClient,
    this._playerPostFn,
    this._ytDlpResolverFn,
    this._enableYtDlpFallback = true,
    this._conSesion,
    this._visitanteDeSesion,
    this._archivoCache,
    this._anotar,
    DateTime Function()? clock,
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _clock = clock ?? DateTime.now;

  final http.Client _http;
  final bool _ownsHttp;
  final InnertubePlayerPostFn? _playerPostFn;
  final YtDlpResolverFn? _ytDlpResolverFn;
  final bool _enableYtDlpFallback;
  final ResolverConSesion? _conSesion;

  /// Identificador de visitante de la cuenta, con el que YouTube entrega el
  /// audio al momento, sin reto ni espera (así arranca NeoTube Music).
  final Future<String?> Function()? _visitanteDeSesion;
  static const List<String> _clientesInmediatos = ['VISIONOS', 'ANDROID_VR'];
  static const Duration kPausaInmediata = Duration(minutes: 10);
  int _rechazosInmediatos = 0;
  bool _inmediataFunciona = false;

  /// Direcciones ya resueltas. En disco, para que al volver a abrir NeoFy las
  /// canciones recientes suenen sin preguntar otra vez a YouTube.
  final File? Function()? _archivoCache;
  Future<void>? _cargaCache;
  Timer? _guardadoCache;
  Future<void> _escrituraCache = Future.value();
  bool _cerrado = false;
  final void Function(String linea)? _anotar;
  DateTime? _inmediataDesde;

  /// La vía inmediata no funciona y las canciones tardan unos segundos: conviene
  /// prepararlas con más antelación.
  bool get viaLenta => _conSesion != null && !_inmediataFunciona;

  bool get _usarSesion {
    final hasta = _sesionHasta;
    return hasta != null && _clock().isBefore(hasta);
  }

  /// Tras un aviso de YouTube se va un rato directo a la sesión: repetir la
  /// consulta anónima solo retrasa la canción y alarga el bloqueo.
  static const Duration kPausaAnonima = Duration(minutes: 30);
  DateTime? _sesionHasta;
  final DateTime Function() _clock;

  final Map<String, ResolvedAudioStream> _cache =
      <String, ResolvedAudioStream>{};
  final Map<String, Future<ResolvedAudioStream?>> _enVuelo =
      <String, Future<ResolvedAudioStream?>>{};
  final Map<String, DateTime> _clientesEnCooldown = <String, DateTime>{};
  final Map<String, int> _fallos403Consecutivos = <String, int>{};
  final Map<String, DateTime> _clientesInnertubeEnCooldown =
      <String, DateTime>{};
  final Map<String, int> _fallosInnertubeConsecutivos = <String, int>{};
  String? _clientePreferido;

  String? _visitorData;
  Future<void>? _visitorFuture;

  static const int _kMaxCacheEntries = 300;
  static const Duration kCooldownCliente403 = Duration(minutes: 10);
  static const int kFallosParaCooldownSesion = 2;
  static const Duration kCooldownClienteInnertube = Duration(minutes: 5);
  static const int kFallosInnertubeParaCooldown = 2;

  static const List<_InnertubePlayerClient> _clientes = <_InnertubePlayerClient>[
    _InnertubePlayerClient(
      name: 'ANDROID_VR',
      version: '1.60.19',
      userAgent:
          'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
      timeout: Duration(milliseconds: 1400),
      clientPayload: <String, dynamic>{
        'clientName': 'ANDROID_VR',
        'clientVersion': '1.60.19',
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'osName': 'Android',
        'osVersion': '12L',
        'androidSdkVersion': 32,
        'hl': 'es',
        'gl': 'ES',
      },
    ),
    _InnertubePlayerClient(
      name: 'VISIONOS',
      version: '0.1',
      userAgent:
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
      timeout: Duration(milliseconds: 1500),
      clientPayload: <String, dynamic>{
        'clientName': 'VISIONOS',
        'clientVersion': '0.1',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice14,1',
        'osName': 'visionOS',
        'osVersion': '1.3.21O771',
        'hl': 'es',
        'gl': 'ES',
      },
    ),
    _InnertubePlayerClient(
      name: 'ANDROID',
      version: '20.10.38',
      userAgent:
          'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip',
      timeout: Duration(milliseconds: 2500),
      clientPayload: <String, dynamic>{
        'clientName': 'ANDROID',
        'clientVersion': '20.10.38',
        'deviceMake': 'Google',
        'deviceModel': 'Pixel 7',
        'osName': 'Android',
        'osVersion': '14',
        'androidSdkVersion': 34,
        'hl': 'es',
        'gl': 'ES',
      },
    ),
  ];

  void dispose() {
    _cerrado = true;
    _guardadoCache?.cancel();
    _guardadoCache = null;
    if (_ownsHttp) _http.close();
  }

  ResolvedAudioStream? cached(String videoId) {
    final item = _cache[videoId];
    if (item == null || item.isExpired) {
      if (item != null) _cache.remove(videoId);
      return null;
    }
    return item;
  }

  void invalidate(String videoId) {
    _cache.remove(videoId);
    _programarGuardado();
  }

  void clearCache() {
    _cache.clear();
    _programarGuardado();
  }

  /// Registra un rechazo HTTP 403 sobre [clientName]: invalida la caché de
  /// [videoId] y, tras fallos repetidos en la sesión, deja ese cliente en
  /// enfriamiento para no elegirlo primero en las siguientes pistas.
  void reportarErrorHttp403(String clientName, {String? videoId}) {
    if (videoId != null && videoId.isNotEmpty) {
      invalidate(videoId);
    }
    if (clientName.isEmpty) return;
    if (_clientePreferido == clientName) {
      _clientePreferido = null;
    }
    final cuenta = (_fallos403Consecutivos[clientName] ?? 0) + 1;
    _fallos403Consecutivos[clientName] = cuenta;
    if (cuenta >= kFallosParaCooldownSesion) {
      _clientesEnCooldown[clientName] = _clock().add(kCooldownCliente403);
    }
  }

  /// Limpia el contador de fallos y enfriamiento de un cliente tras reproducir
  /// audio con éxito.
  void reportarReproduccionExitosa(String clientName) {
    if (clientName.isEmpty) return;
    _fallos403Consecutivos.remove(clientName);
    _clientesEnCooldown.remove(clientName);
    _fallosInnertubeConsecutivos.remove(clientName);
    _clientesInnertubeEnCooldown.remove(clientName);
    if (_clientes.any((c) => c.name == clientName)) {
      _clientePreferido = clientName;
    }
  }

  bool estaEnCooldown(String clientName) {
    final hasta = _clientesEnCooldown[clientName];
    if (hasta == null) return false;
    if (!_clock().isBefore(hasta)) {
      _clientesEnCooldown.remove(clientName);
      _fallos403Consecutivos.remove(clientName);
      return false;
    }
    return true;
  }

  bool _estaEnCooldownInnertube(String clientName) {
    final hasta = _clientesInnertubeEnCooldown[clientName];
    if (hasta == null) return false;
    if (!_clock().isBefore(hasta)) {
      _clientesInnertubeEnCooldown.remove(clientName);
      _fallosInnertubeConsecutivos.remove(clientName);
      return false;
    }
    return true;
  }

  void _registrarFalloInnertube(String clientName) {
    if (_clientePreferido == clientName) {
      _clientePreferido = null;
    }
    final cuenta = (_fallosInnertubeConsecutivos[clientName] ?? 0) + 1;
    _fallosInnertubeConsecutivos[clientName] = cuenta;
    if (cuenta >= kFallosInnertubeParaCooldown) {
      _clientesInnertubeEnCooldown[clientName] =
          _clock().add(kCooldownClienteInnertube);
    }
  }

  void _registrarExitoInnertube(String clientName) {
    _fallosInnertubeConsecutivos.remove(clientName);
    _clientesInnertubeEnCooldown.remove(clientName);
    if (!estaEnCooldown(clientName)) {
      _clientePreferido = clientName;
    }
  }

  List<_InnertubePlayerClient> _clientesOrdenados() {
    final preferido = _clientePreferido;
    if (preferido == null) return _clientes;
    final idx = _clientes.indexWhere((c) => c.name == preferido);
    if (idx <= 0) return _clientes;
    return <_InnertubePlayerClient>[
      _clientes[idx],
      for (var i = 0; i < _clientes.length; i++)
        if (i != idx) _clientes[i],
    ];
  }

  void precache(String videoId) {
    if (videoId.isEmpty) return;
    if (cached(videoId) != null) return;
    unawaited(preparar(videoId));
  }

  final Map<String, Future<ResolvedAudioStream?>> _ligeras = {};

  /// Como [precache], pero termina cuando la dirección está lista. Si es
  /// [ligera] no recurre a yt-dlp, que ocuparía el equipo varios segundos por
  /// cada canción que quizá no se pulse.
  Future<void> preparar(String videoId, {bool ligera = false}) async {
    if (videoId.isEmpty) return;
    try {
      if (!ligera || _conSesion == null) {
        await resolve(videoId);
        return;
      }
      await (_cargaCache ??= _leerCache());
      if (cached(videoId) != null || _enVuelo.containsKey(videoId)) return;
      await (_ligeras[videoId] ??= _prepararLigera(videoId)
          .whenComplete(() {
        // Con bloque: devolver el futuro retirado haría que se esperase a sí mismo.
        _ligeras.remove(videoId);
      }));
    } catch (_) {
      // Al reproducirla se explicará el motivo.
    }
  }

  /// Precalienta `visitorData` en segundo plano para evitar esperas en la
  /// primera canción reproducida con el motor alternativo.
  /// Identificador de visitante, esperando a que llegue si hace falta.
  Future<String?> obtenerVisitorData() async {
    if (_visitorData == null) {
      await (_visitorFuture ??= _cargarSwJsData());
      // Si falló la red, la próxima vez se vuelve a pedir.
      if (_visitorData == null) _visitorFuture = null;
    }
    return _visitorData;
  }

  void precalentarSesion() {
    if (_visitorData != null || _playerPostFn != null) return;
    _visitorFuture ??= _cargarSwJsData();
  }

  /// Lanza [AccesoYouTube] si la pista requiere intervención del usuario.
  /// Una precarga simultánea tiene su propio resultado, incluso si falla.
  Future<ResolvedAudioStream?> resolve(
    String videoId, {
    bool forceRefresh = false,
    Set<String> excluirClientes = const <String>{},
  }) async {
    if (videoId.isEmpty) return null;
    await (_cargaCache ??= _leerCache());
    if (forceRefresh) {
      _cache.remove(videoId);
    } else {
      final hit = cached(videoId);
      if (hit != null &&
          !excluirClientes.contains(hit.clientName) &&
          !estaEnCooldown(hit.clientName)) {
        return hit;
      }
    }

    if (excluirClientes.isEmpty) {
      final activa = _enVuelo[videoId];
      if (activa != null) return activa;
      // Una preparación a medias ya lleva parte de la espera cumplida.
      final ligera = await _ligeras[videoId];
      if (ligera != null) return ligera;
      final otra = _enVuelo[videoId];
      if (otra != null) return otra;
    }

    final futura = _resolverInterno(
      videoId,
      excluirClientes: excluirClientes,
    );
    if (excluirClientes.isEmpty) {
      _enVuelo[videoId] = futura;
    }
    try {
      return await futura;
    } finally {
      if (excluirClientes.isEmpty && identical(_enVuelo[videoId], futura)) {
        _enVuelo.remove(videoId);
      }
    }
  }

  Future<ResolvedAudioStream?> _resolverInterno(
    String videoId, {
    Set<String> excluirClientes = const <String>{},
  }) async {
    final excluidos = {
      ...excluirClientes,
      for (final c in const ['TV', 'YTDLP'])
        if (estaEnCooldown(c)) c,
    };
    final inmediato = await _porViaInmediata(videoId, excluirClientes);
    if (inmediato != null) {
      _sesionHasta = null;
      _guardarEnCache(inmediato);
      return inmediato;
    }
    if (_conSesion != null && _usarSesion) {
      final conSesion = await _conSesion(videoId, excluir: excluidos);
      if (conSesion != null) {
        _guardarEnCache(conSesion);
        return conSesion;
      }
    }
    try {
      return await _resolverAnonimo(videoId, excluirClientes: excluirClientes);
    } on AccesoYouTube {
      final conSesion = await _conSesion?.call(videoId, excluir: excluidos);
      if (conSesion == null) rethrow;
      _sesionHasta = _clock().add(kPausaAnonima);
      _guardarEnCache(conSesion);
      return conSesion;
    }
  }

  Future<ResolvedAudioStream?> _prepararLigera(String videoId) async {
    try {
      final audio = await _porViaInmediata(videoId, const {}) ??
          await _conSesion!(videoId, excluir: {
            'YTDLP',
            if (estaEnCooldown('TV')) 'TV',
          });
      if (audio != null) _guardarEnCache(audio);
      return audio;
    } catch (_) {
      return null;
    }
  }

  Future<void> _leerCache() async {
    try {
      final f = _archivoCache?.call();
      if (f == null || !await f.exists()) return;
      final json = jsonDecode(await f.readAsString());
      if (json is! List) return;
      for (final j in json.whereType<Map<String, dynamic>>()) {
        final audio = ResolvedAudioStream.deJson(j);
        if (!audio.isExpired) _cache.putIfAbsent(audio.videoId, () => audio);
      }
    } catch (_) {
      // Un archivo ilegible solo obliga a preguntar otra vez.
    }
  }

  void _programarGuardado() {
    if (_archivoCache == null || _cerrado) return;
    _guardadoCache?.cancel();
    _guardadoCache = Timer(const Duration(seconds: 2), () {
      unawaited(guardarPendientes());
    });
  }

  /// Al salir o actualizar, no perder los últimos cambios del intervalo
  /// de guardado ni escribir dos veces a la vez en el mismo temporal.
  Future<void> guardarPendientes() {
    if (_guardadoCache == null) return _escrituraCache;
    _guardadoCache!.cancel();
    _guardadoCache = null;
    return _escrituraCache = _escrituraCache.then((_) async {
      try {
        final f = _archivoCache?.call();
        if (f == null) return;
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode([
          for (final a in _cache.values)
            if (!a.isExpired) a.aJson(),
        ]));
        await tmp.rename(f.path);
      } catch (_) {}
    });
  }

  Future<ResolvedAudioStream?> _porViaInmediata(
    String videoId,
    Set<String> excluir,
  ) async {
    final desde = _inmediataDesde;
    if (desde != null && _clock().isBefore(desde)) return null;
    final visitante = await _visitanteDeSesion?.call();
    if (visitante == null || visitante.isEmpty) return null;
    var rechazada = false;
    for (final nombre in _clientesInmediatos) {
      if (excluir.contains(nombre) || estaEnCooldown(nombre)) continue;
      try {
        final res = await _consultarClienteConEstado(
          videoId,
          _clientes.firstWhere((c) => c.name == nombre),
          visitante: visitante,
        );
        if (res.stream != null) {
          _rechazosInmediatos = 0;
          _inmediataFunciona = true;
          return res.stream;
        }
      } on AccesoYouTube {
        rechazada = true;
      }
    }
    if (rechazada) {
      _inmediataFunciona = false;
      _anotar?.call('inmediata=rechazada');
    }
    if (rechazada && ++_rechazosInmediatos >= 3) {
      _rechazosInmediatos = 0;
      _inmediataDesde = _clock().add(kPausaInmediata);
    }
    return null;
  }

  Future<ResolvedAudioStream?> _resolverAnonimo(
    String videoId, {
    required Set<String> excluirClientes,
  }) async {
    if (_playerPostFn == null) {
      await _asegurarVisitorDataConTope();
    }

    var pideSesion = false;

    final diferidos = <_InnertubePlayerClient>[];
    for (final cliente in _clientesOrdenados()) {
      if (excluirClientes.contains(cliente.name)) continue;
      if (estaEnCooldown(cliente.name) ||
          _estaEnCooldownInnertube(cliente.name)) {
        diferidos.add(cliente);
        continue;
      }
      final res = await _consultarClienteConEstado(videoId, cliente);
      if (res.stream != null) {
        _registrarExitoInnertube(cliente.name);
        _guardarEnCache(res.stream!);
        return res.stream;
      }
      _registrarFalloInnertube(cliente.name);
      pideSesion |= res.pideSesion;
    }

    if (_enableYtDlpFallback && !excluirClientes.contains('YTDLP')) {
      final ytdlp = _ytDlpResolverFn != null
          ? await _ytDlpResolverFn(videoId)
          : (_playerPostFn == null
              ? await _resolverConYtDlpSistema(videoId)
              : null);
      if (ytdlp != null) {
        _guardarEnCache(ytdlp);
        return ytdlp;
      }
    }

    // Último recurso si yt-dlp no está disponible: probar clientes en
    // enfriamiento de sesión (nunca los excluidos explícitamente en este reintento).
    for (final cliente in diferidos) {
      final res = await _consultarClienteConEstado(videoId, cliente);
      if (res.stream != null) {
        _registrarExitoInnertube(cliente.name);
        _guardarEnCache(res.stream!);
        return res.stream;
      }
      pideSesion |= res.pideSesion;
    }
    if (pideSesion) throw AccesoYouTube.inicioSesion;
    return null;
  }

  void _guardarEnCache(ResolvedAudioStream stream) {
    if (_cache.length >= _kMaxCacheEntries && !_cache.containsKey(stream.videoId)) {
      _cache.remove(_cache.keys.first);
    }
    _cache[stream.videoId] = stream;
    _programarGuardado();
  }

  Future<void> _asegurarVisitorDataConTope() async {
    if (_visitorData != null) return;
    _visitorFuture ??= _cargarSwJsData();
    try {
      await _visitorFuture!.timeout(const Duration(milliseconds: 120));
    } catch (_) {
      // No bloquear la reproduccion mas de 120 ms la primera vez.
    }
  }

  /// Extrae y decodifica `visitorData` desde la respuesta de `/sw.js_data`.
  ///
  /// YouTube suele incluir sufijos `%3D` / `==`, por lo que primero se lee la
  /// estructura JSON (`deviceInfo[13]`) y solo si cambia se usa el respaldo regex.
  @visibleForTesting
  static String? extraerVisitorDataDeSwJsData(String body) {
    if (body.isEmpty) return null;
    try {
      var cuerpo = body;
      if (cuerpo.startsWith(")]}'")) {
        final nl = cuerpo.indexOf('\n');
        cuerpo = nl >= 0 ? cuerpo.substring(nl + 1).trimLeft() : '';
      }
      final decoded = jsonDecode(cuerpo);
      if (decoded is List && decoded.isNotEmpty) {
        final bloque = decoded[0];
        if (bloque is List && bloque.length >= 3) {
          final ytcfg = bloque[2];
          if (ytcfg is List && ytcfg.isNotEmpty) {
            final nivel1 = ytcfg[0];
            if (nivel1 is List && nivel1.isNotEmpty) {
              final info = nivel1[0];
              if (info is List &&
                  info.length > 13 &&
                  info[13] is String &&
                  (info[13] as String).isNotEmpty) {
                return Uri.decodeComponent(info[13] as String);
              }
            }
          }
        }
      }
    } catch (_) {}

    final match = RegExp(r'"(Cg[A-Za-z0-9_%+=-]{8,})"').firstMatch(body);
    if (match == null) return null;
    final raw = match.group(1)!;
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  @visibleForTesting
  static bool esBloqueoBot(Map<String, dynamic> json) {
    final playability = json['playabilityStatus'];
    if (playability is! Map) return false;
    return AccesoYouTube.esAvisoDeBot(playability['reason']?.toString() ?? '');
  }

  Future<void> _cargarSwJsData() async {
    try {
      final resp = await _http
          .get(
            Uri.https('www.youtube.com', '/sw.js_data'),
            headers: const <String, String>{
              'User-Agent':
                  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 3));
      if (resp.statusCode != 200) return;
      final vd = extraerVisitorDataDeSwJsData(resp.body);
      if (vd != null && vd.isNotEmpty) {
        _visitorData = vd;
      }
    } catch (_) {}
  }

  Future<({ResolvedAudioStream? stream, bool pideSesion})>
      _consultarClienteConEstado(
    String videoId,
    _InnertubePlayerClient cliente, {
    String? visitante,
  }) async {
    final visitorData = visitante ?? _visitorData;
    final clientMap = Map<String, dynamic>.from(cliente.clientPayload);
    if (visitorData != null && visitorData.isNotEmpty) {
      clientMap['visitorData'] = visitorData;
    }

    final body = <String, dynamic>{
      'context': <String, dynamic>{'client': clientMap},
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': cliente.userAgent,
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
    };

    final json = _playerPostFn != null
        ? await _playerPostFn(
            videoId,
            cliente.name,
            body,
            headers,
            cliente.timeout,
          )
        : await _postPlayer(body, headers, cliente.timeout);

    if (json == null) return (stream: null, pideSesion: false);

    final playability = json['playabilityStatus'];
    if (playability is Map) {
      final status = playability['status']?.toString();
      // Detener los intentos cuando YouTube pide una acción explícita.
      // Sin motivo, LOGIN_REQUIRED puede ser un fallo de un único cliente.
      if (esBloqueoBot(json)) throw AccesoYouTube.verificacion;
      if (status == 'LOGIN_REQUIRED') {
        final motivo = playability['reason']?.toString().trim() ?? '';
        if (motivo.isNotEmpty) throw AccesoYouTube.inicioSesion;
        return (stream: null, pideSesion: true);
      }
      if (status == 'UNPLAYABLE' || status == 'ERROR') {
        return (stream: null, pideSesion: false);
      }
    }

    return (
      stream: selectBestAudioFormat(
        videoId: videoId,
        json: json,
        userAgent: cliente.userAgent,
        clientName: cliente.name,
      ),
      pideSesion: false,
    );
  }

  Future<Map<String, dynamic>?> _postPlayer(
    Map<String, dynamic> body,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    try {
      final resp = await _http
          .post(
            Uri.https('www.youtube.com', '/youtubei/v1/player', const {
              'prettyPrint': 'false',
            }),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(timeout);
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic>
          ? decoded
          : (decoded is Map ? decoded.cast<String, dynamic>() : null);
    } catch (_) {
      return null;
    }
  }

  /// Hasta cuándo sirve [url], con margen para oír la canción entera. YouTube lo
  /// indica en `expire`; suelen ser seis horas.
  static DateTime caducidadDe(String url, {int? segundos}) {
    final ahora = DateTime.now();
    final expire = int.tryParse(
      Uri.tryParse(url)?.queryParameters['expire'] ?? '',
    );
    final quedan = expire != null
        ? DateTime.fromMillisecondsSinceEpoch(expire * 1000).difference(ahora)
        : Duration(seconds: segundos ?? 3600);
    final util = quedan - const Duration(minutes: 30);
    return ahora.add(util > const Duration(minutes: 5) ? util : const Duration(minutes: 5));
  }

  /// Elige el mejor formato directo de `streamingData.adaptiveFormats`
  /// compatible con decodificacion pura en Rust (`symphonia`: `audio/mp4` AAC
  /// o `audio/webm` Vorbis, priorizando AAC/M4A por compatibilidad y bitrate).
  static ResolvedAudioStream? selectBestAudioFormat({
    required String videoId,
    required Map<String, dynamic> json,
    required String userAgent,
    required String clientName,
  }) {
    final streaming = json['streamingData'];
    if (streaming is! Map) return null;
    final adaptive = streaming['adaptiveFormats'];
    if (adaptive is! List) return null;

    final segundos = int.tryParse(
      streaming['expiresInSeconds']?.toString() ?? '',
    );

    Map<String, dynamic>? mejorMp4;
    var mejorBitrateMp4 = -1;
    Map<String, dynamic>? mejorVorbis;
    var mejorBitrateVorbis = -1;

    for (final raw in adaptive) {
      if (raw is! Map) continue;
      final f = raw.cast<String, dynamic>();
      final url = f['url']?.toString();
      if (url == null || url.isEmpty) continue;
      final mime = (f['mimeType']?.toString() ?? '').toLowerCase();
      if (!mime.startsWith('audio/')) continue;

      // Penalizamos variantes DRC/dobladas si ya existe una pista estandar.
      final audioTrack = f['audioTrack'];
      if (audioTrack is Map &&
          audioTrack['audioIsDefault'] == false &&
          mejorMp4 != null) {
        continue;
      }

      final bitrate = (f['averageBitrate'] as num?)?.toInt() ??
          (f['bitrate'] as num?)?.toInt() ??
          0;
      if (mime.contains('audio/mp4') || mime.contains('mp4a')) {
        if (bitrate > mejorBitrateMp4) {
          mejorBitrateMp4 = bitrate;
          mejorMp4 = f;
        }
      } else if (mime.contains('vorbis')) {
        if (bitrate > mejorBitrateVorbis) {
          mejorBitrateVorbis = bitrate;
          mejorVorbis = f;
        }
      }
    }

    final elegido = mejorMp4 ?? mejorVorbis;
    if (elegido == null) return null;

    return ResolvedAudioStream(
      videoId: videoId,
      url: elegido['url'] as String,
      mimeType: elegido['mimeType']?.toString() ?? 'audio/mp4',
      bitrate: (elegido['averageBitrate'] as num?)?.toInt() ??
          (elegido['bitrate'] as num?)?.toInt() ??
          128000,
      contentLength: int.tryParse(elegido['contentLength']?.toString() ?? ''),
      durationMs: int.tryParse(elegido['approxDurationMs']?.toString() ?? ''),
      expiresAt: caducidadDe(elegido['url'] as String, segundos: segundos),
      userAgent: userAgent,
      clientName: clientName,
    );
  }

  /// yt-dlp sin cuenta. El cliente `visionos` no necesita resolver retos, así
  /// que contesta en un par de segundos.
  Future<ResolvedAudioStream?> _resolverConYtDlpSistema(String videoId) async {
    final ytDlp = buscarPrograma('yt-dlp$sufijoEjecutable');
    if (ytDlp == null) return null;
    try {
      final res = await ejecutarPrograma(
        ytDlp.path,
        [
          ...AudioConSesion.argumentosYtDlp,
          '--extractor-args',
          'youtube:player_client=visionos',
          'https://www.youtube.com/watch?v=$videoId',
        ],
        const Duration(seconds: 7),
      );
      return res.exitCode == 0
          ? AudioConSesion.leerSalidaYtDlp('${res.stdout}', videoId)
          : null;
    } catch (_) {
      return null;
    }
  }
}

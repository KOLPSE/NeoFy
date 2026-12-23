import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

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

typedef YtDlpResolverFn = Future<ResolvedAudioStream?> Function(String videoId);

/// Resuelve URLs directas de audio AAC/M4A desde YouTube sin dependencias de
/// navegador ni `libmpv`.
///
/// Usa la cascada Innertube `/youtubei/v1/player`:
/// `ANDROID_VR` -> `VISIONOS` -> `ANDROID`, con `visitorData` cacheado desde
/// `/sw.js_data` (tope de 120 ms la primera vez) y respaldo de `yt-dlp` del
/// sistema cuando los clientes Innertube fallan o devuelven HTTP 403.
class AudioStreamResolver {
  AudioStreamResolver({
    http.Client? httpClient,
    this._playerPostFn,
    this._ytDlpResolverFn,
    this._enableYtDlpFallback = true,
    DateTime Function()? clock,
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        _clock = clock ?? DateTime.now;

  final http.Client _http;
  final bool _ownsHttp;
  final InnertubePlayerPostFn? _playerPostFn;
  final YtDlpResolverFn? _ytDlpResolverFn;
  final bool _enableYtDlpFallback;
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
  bool _ultimoBloqueoBot = false;

  /// Verdadero cuando la última resolución falló porque YouTube pidió
  /// confirmar que no eres un bot en todos los clientes consultados.
  bool get ultimoBloqueoBot => _ultimoBloqueoBot;

  static const int _kMaxCacheEntries = 64;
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
  }

  void clearCache() {
    _cache.clear();
  }

  /// Registra un rechazo HTTP 403 sobre [clientName]: invalida la caché de
  /// [videoId] y, tras fallos repetidos en la sesión, deja ese cliente en
  /// enfriamiento para no elegirlo primero en las siguientes pistas.
  void reportarErrorHttp403(String clientName, {String? videoId}) {
    if (videoId != null && videoId.isNotEmpty) {
      _cache.remove(videoId);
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
    unawaited(resolve(videoId).catchError((_) => null));
  }

  /// Precalienta `visitorData` en segundo plano para evitar esperas en la
  /// primera canción reproducida con el motor alternativo.
  void precalentarSesion() {
    if (_visitorData != null || _playerPostFn != null) return;
    _visitorFuture ??= _cargarSwJsData();
  }

  Future<ResolvedAudioStream?> resolve(
    String videoId, {
    bool forceRefresh = false,
    Set<String> excluirClientes = const <String>{},
  }) async {
    if (videoId.isEmpty) return null;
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
    if (_playerPostFn == null) {
      await _asegurarVisitorDataConTope();
    }

    _ultimoBloqueoBot = false;
    var intentosInnertube = 0;
    var bloqueosBot = 0;

    final diferidos = <_InnertubePlayerClient>[];
    for (final cliente in _clientesOrdenados()) {
      if (excluirClientes.contains(cliente.name)) continue;
      if (estaEnCooldown(cliente.name) ||
          _estaEnCooldownInnertube(cliente.name)) {
        diferidos.add(cliente);
        continue;
      }
      intentosInnertube++;
      final res = await _consultarClienteConEstado(videoId, cliente);
      if (res.stream != null) {
        _ultimoBloqueoBot = false;
        _registrarExitoInnertube(cliente.name);
        _guardarEnCache(res.stream!);
        return res.stream;
      }
      _registrarFalloInnertube(cliente.name);
      if (res.bloqueoBot) bloqueosBot++;
    }

    if (_enableYtDlpFallback && !excluirClientes.contains('YTDLP')) {
      final ytdlp = _ytDlpResolverFn != null
          ? await _ytDlpResolverFn(videoId)
          : (_playerPostFn == null
              ? await _resolverConYtDlpSistema(videoId)
              : null);
      if (ytdlp != null) {
        _ultimoBloqueoBot = false;
        _guardarEnCache(ytdlp);
        return ytdlp;
      }
    }

    // Último recurso si yt-dlp no está disponible: probar clientes en
    // enfriamiento de sesión (nunca los excluidos explícitamente en este reintento).
    for (final cliente in diferidos) {
      intentosInnertube++;
      final res = await _consultarClienteConEstado(videoId, cliente);
      if (res.stream != null) {
        _ultimoBloqueoBot = false;
        _registrarExitoInnertube(cliente.name);
        _guardarEnCache(res.stream!);
        return res.stream;
      }
      if (res.bloqueoBot) bloqueosBot++;
    }
    _ultimoBloqueoBot = intentosInnertube > 0 && bloqueosBot == intentosInnertube;
    return null;
  }

  void _guardarEnCache(ResolvedAudioStream stream) {
    if (_cache.length >= _kMaxCacheEntries && !_cache.containsKey(stream.videoId)) {
      _cache.remove(_cache.keys.first);
    }
    _cache[stream.videoId] = stream;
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
    final status = playability['status']?.toString() ?? '';
    if (status == 'LOGIN_REQUIRED') return true;
    final reason = (playability['reason']?.toString() ?? '').toLowerCase();
    return reason.contains('not a bot') || reason.contains('no eres un bot');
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

  Future<({ResolvedAudioStream? stream, bool bloqueoBot})>
      _consultarClienteConEstado(
    String videoId,
    _InnertubePlayerClient cliente,
  ) async {
    final clientMap = Map<String, dynamic>.from(cliente.clientPayload);
    if (_visitorData != null && _visitorData!.isNotEmpty) {
      clientMap['visitorData'] = _visitorData;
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
      if (_visitorData != null && _visitorData!.isNotEmpty)
        'X-Goog-Visitor-Id': _visitorData!,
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

    if (json == null) return (stream: null, bloqueoBot: false);

    final playability = json['playabilityStatus'];
    if (playability is Map) {
      final status = playability['status']?.toString();
      if (status == 'LOGIN_REQUIRED' ||
          status == 'UNPLAYABLE' ||
          status == 'ERROR') {
        return (stream: null, bloqueoBot: esBloqueoBot(json));
      }
    }

    return (
      stream: selectBestAudioFormat(
        videoId: videoId,
        json: json,
        userAgent: cliente.userAgent,
        clientName: cliente.name,
      ),
      bloqueoBot: false,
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

    final expiresInSec = int.tryParse(
          streaming['expiresInSeconds']?.toString() ?? '',
        ) ??
        21600;
    final ttl = Duration(
      seconds: (expiresInSec - 600).clamp(300, 2700),
    );
    final expiresAt = DateTime.now().add(ttl);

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
      expiresAt: expiresAt,
      userAgent: userAgent,
      clientName: clientName,
    );
  }

  Future<ResolvedAudioStream?> _resolverConYtDlpSistema(String videoId) async {
    const uaPorDefecto =
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
    try {
      final result = await Process.run(
        'yt-dlp',
        <String>[
          '--no-playlist',
          '--no-warnings',
          '-f',
          'bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]',
          '--print',
          '%(http_headers.User-Agent)s',
          '--print',
          '%(url)s',
          'https://music.youtube.com/watch?v=$videoId',
        ],
      ).timeout(const Duration(seconds: 7));
      if (result.exitCode != 0) return null;
      final lineas = (result.stdout as String)
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList(growable: false);
      final url = lineas.firstWhere(
        (l) => l.startsWith('http'),
        orElse: () => '',
      );
      if (url.isEmpty) return null;
      final ua = lineas.isNotEmpty &&
              !lineas.first.startsWith('http') &&
              lineas.first != 'NA' &&
              lineas.first != 'None'
          ? lineas.first
          : uaPorDefecto;
      return ResolvedAudioStream(
        videoId: videoId,
        url: url,
        mimeType: 'audio/mp4',
        bitrate: 128000,
        expiresAt: _clock().add(const Duration(minutes: 45)),
        userAgent: ua,
        clientName: 'YTDLP',
      );
    } catch (_) {
      return null;
    }
  }
}

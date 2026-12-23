import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'idiomas_spotify.dart';
import 'models.dart';
import 'procesos.dart';
import 'settings.dart' show modoRendimiento;

class MetadataSidecar extends ChangeNotifier {
  static const int puerto = 8900;

  MetadataSidecar({
    String Function()? localeEfectivo,
    this.puedeArrancar,
    this.tiempoInactividad = const Duration(seconds: 35),
    this.tiempoInactividadRendimiento = const Duration(seconds: 15),
  }) : _localeEfectivo = localeEfectivo ?? localeSpotifyDesdePc;

  final String Function() _localeEfectivo;
  final bool Function()? puedeArrancar;
  final Duration tiempoInactividad;
  final Duration tiempoInactividadRendimiento;

  Process? _proc;
  bool _ready = false;
  String? _error;
  bool _stopping = false;
  bool _disposed = false;
  StreamSubscription<String>? _subOut;
  StreamSubscription<String>? _subErr;
  Future<bool>? _arrancando;
  int _peticionesActivas = 0;
  Timer? _timerInactividad;

  final http.Client _http = http.Client();
  final Map<String, CreditosDePista> _cacheCreditos = {};
  final Map<String, InfoArtistaExtendida> _cacheInsights = {};
  final Map<String, CanvasDePista> _cacheCanvas = {};
  static const int _maxCacheMetadatos = 20;

  void _guardarEnCache<V>(Map<String, V> cache, String clave, V valor) {
    cache.remove(clave);
    if (cache.length >= _maxCacheMetadatos) {
      cache.remove(cache.keys.first);
    }
    cache[clave] = valor;
  }

  bool get ready => _ready;
  bool get puedeUsarse => _ready || (puedeArrancar?.call() ?? false);
  String? get error => _error;

  int? get pid => _proc?.pid;

  static File? findBinary() {
    final dll = bibliotecaAuxiliar('neofy_metadatos');
    if (dll != null) return dll;
    final nombre = 'metadata-sidecar$sufijoEjecutable';
    final candidatos = <File>[
      File(p.join(p.dirname(Platform.resolvedExecutable), nombre)),
      File(p.join(Directory.current.path, 'tool', 'metadata-sidecar', 'target',
          'release', nombre)),
      File(p.join(Directory.current.path, 'tool', 'metadata-sidecar', 'target',
          'debug', nombre)),
    ].where((f) => f.existsSync()).toList();
    if (candidatos.isEmpty) return null;
    candidatos.sort(
        (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return candidatos.first;
  }

  Future<void> start() async {
    if (_proc != null) return;
    _stopping = false;

    final bin = findBinary();
    if (bin == null) {
      _error = 'No se encuentra metadata-sidecar$sufijoEjecutable.';
      notifyListeners();
      return;
    }

    await matarHuerfano('metadata-sidecar', bin);

    try {
      final proc = await lanzarAuxiliar(bin, ['$puerto']);
      _proc = proc;
      anotarPid('metadata-sidecar', proc.pid);

      final listo = Completer<bool>();
      _subOut = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        if (line.startsWith('READY') && !listo.isCompleted) listo.complete(true);
      });
      _subErr = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        _error = line;
      });

      unawaited(proc.exitCode.then((code) {
        _proc = null;
        _ready = false;
        if (!_stopping) {
          _error ??= 'El sidecar de metadatos se cerró (código $code).';
        }
        if (!listo.isCompleted) listo.complete(false);
        if (!_disposed) notifyListeners();
      }));

      _ready = await listo.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => false,
      );
      if (_ready) {
        _error = null;
        if (puedeArrancar != null && _peticionesActivas == 0) {
          _programarInactividad();
        }
      }
      if (!_disposed) notifyListeners();
    } catch (e) {
      _error = 'No se pudo lanzar el sidecar de metadatos: $e';
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> asegurarListo() async {
    if (_disposed) return false;
    if (_ready) {
      _programarInactividad();
      return true;
    }
    final puede = puedeArrancar;
    if (puede == null || !puede()) return false;
    final enCurso = _arrancando;
    if (enCurso != null) return await enCurso;

    final futuro = () async {
      await start();
      if (_ready) _programarInactividad();
      return _ready;
    }();
    _arrancando = futuro;
    try {
      return await futuro;
    } finally {
      if (identical(_arrancando, futuro)) _arrancando = null;
    }
  }

  void _programarInactividad() {
    _timerInactividad?.cancel();
    _timerInactividad = null;
    if (_disposed || _proc == null || _peticionesActivas > 0) return;
    final espera = modoRendimiento.value
        ? tiempoInactividadRendimiento
        : tiempoInactividad;
    _timerInactividad = Timer(espera, () {
      _timerInactividad = null;
      unawaited(detenerSiInactivo(inmediato: true));
    });
  }

  Future<void> detenerSiInactivo({bool inmediato = false}) async {
    if (_proc == null) return;
    if (_peticionesActivas > 0) {
      if (!inmediato) _programarInactividad();
      return;
    }
    if (inmediato) {
      _timerInactividad?.cancel();
      _timerInactividad = null;
      await stop();
    } else {
      _programarInactividad();
    }
  }

  Future<ApiPage<Track>> playlistItems(String id, {int offset = 0, int limit = 50}) async {
    final j = await _getJson('/playlist/${idDeSpotify(id)}', query: {
      'offset': '$offset',
      'limit': '$limit',
    });
    final total = (j['total'] as num?)?.toInt() ?? 0;
    final items = ((j['items'] as List<dynamic>?) ?? const [])
        .map((t) => Track.fromJson(t as Map<String, dynamic>?))
        .whereType<Track>()
        .toList();

    final consumidas = (total - offset).clamp(0, limit);
    return ApiPage(
      items: items,
      hasMore: offset + consumidas < total,
      rawCount: consumidas,
    );
  }

  Future<PerfilDeArtista> artista(String id) async {
    final locale = _localeEfectivo();
    final j = await _getJson('/artist/${idDeSpotify(id)}', query: {
      'locale': locale,
    });
    return PerfilDeArtista.desdeJson(j, locale: locale);
  }

  Future<List<Track>> albumTracks(String id) async {
    final j = await _getJson('/album/${idDeSpotify(id)}');
    final tracks = j['tracks'] as Map<String, dynamic>?;
    final raw = (tracks?['items'] as List<dynamic>?) ?? const [];
    return [
      for (final t in raw) Track.fromJson(t as Map<String, dynamic>?)
    ].whereType<Track>().toList();
  }

  Future<CreditosDePista?> creditosDePista(String trackId) async {
    final id = idDeSpotify(trackId);
    if (id.isEmpty) return null;
    final cacheado = _cacheCreditos.remove(id);
    if (cacheado != null) {
      _cacheCreditos[id] = cacheado;
      return cacheado;
    }
    final j = await _getJson('/track/$id/credits');
    final creditos = CreditosDePista.fromJson(j);
    _guardarEnCache(_cacheCreditos, id, creditos);
    return creditos;
  }

  Future<InfoArtistaExtendida?> infoArtistaExtendida(String artistId) async {
    final id = idDeSpotify(artistId);
    if (id.isEmpty) return null;
    final locale = _localeEfectivo();
    final clave = '$id|$locale';
    final cacheado = _cacheInsights.remove(clave);
    if (cacheado != null) {
      _cacheInsights[clave] = cacheado;
      return cacheado;
    }
    final j = await _getJson('/artist/$id/insights', query: {'locale': locale});
    final info = InfoArtistaExtendida.fromJson(j, locale: locale);
    if (info != null) _guardarEnCache(_cacheInsights, clave, info);
    return info;
  }

  Future<CanvasDePista?> canvasDePista(String trackId) async {
    final id = idDeSpotify(trackId);
    if (id.isEmpty) return null;
    final cacheado = _cacheCanvas.remove(id);
    if (cacheado != null) {
      _cacheCanvas[id] = cacheado;
      return cacheado;
    }
    final j = await _getJson('/track/$id/canvas');
    final canvas = CanvasDePista.fromJson(j);
    _guardarEnCache(_cacheCanvas, id, canvas);
    return canvas;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    if (!_ready && !await asegurarListo()) {
      throw StateError('El sidecar de metadatos no está listo.');
    }

    _timerInactividad?.cancel();
    _timerInactividad = null;
    _peticionesActivas++;
    try {
      final uri = Uri.http('127.0.0.1:$puerto', path, query);
      final res = await _http.get(uri).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) {
        throw Exception('El sidecar devolvió ${res.statusCode}: ${res.body}');
      }
      return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } finally {
      _peticionesActivas--;
      if (_peticionesActivas == 0 && _ready) _programarInactividad();
    }
  }

  Future<void> stop() async {
    _stopping = true;
    _timerInactividad?.cancel();
    _timerInactividad = null;
    await _subOut?.cancel();
    await _subErr?.cancel();
    _subOut = null;
    _subErr = null;
    final proc = _proc;
    _proc = null;
    _ready = false;
    if (proc != null) {
      proc.kill();
      await proc.exitCode.timeout(const Duration(seconds: 2), onTimeout: () => -1);
      olvidarPid('metadata-sidecar');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timerInactividad?.cancel();
    _timerInactividad = null;
    _http.close();
    unawaited(stop());
    super.dispose();
  }
}

class PerfilDeArtista {
  const PerfilDeArtista({
    required this.artista,
    this.top = const [],
    this.albumes = const [],
    this.singles = const [],
    this.apareceEn = const [],
    this.relacionados = const [],
  });

  final Artist artista;
  final List<Track> top;
  final List<Album> albumes;
  final List<Album> singles;
  final List<Album> apareceEn;
  final List<Artist> relacionados;

  static PerfilDeArtista desdeJson(Map<String, dynamic> j, {String? locale}) {
    final artista = Artist.fromJson(j, locale: locale) ??
        Artist(id: '', uri: '', name: '', art: null);
    return PerfilDeArtista(
      artista: artista,
      top: _pistas(j['top_tracks']),
      albumes: _albumes(j['albums']),
      singles: _albumes(j['singles']),
      apareceEn: _albumes(j['appears_on']),
      relacionados: [
        for (final raw in (j['related'] as List<dynamic>?) ?? const [])
          Artist.fromJson(raw as Map<String, dynamic>?)
      ].whereType<Artist>().where((a) => a.id.isNotEmpty).toList(),
    );
  }

  static List<Track> _pistas(Object? raw) => [
        for (final t in (raw as List<dynamic>?) ?? const [])
          Track.fromJson(t as Map<String, dynamic>?)
      ].whereType<Track>().toList();

  static List<Album> _albumes(Object? raw) => [
        for (final a in (raw as List<dynamic>?) ?? const [])
          Album.fromJson(a as Map<String, dynamic>?)
      ].whereType<Album>().toList();
}

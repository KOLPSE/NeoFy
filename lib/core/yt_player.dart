import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'automix/audio_analyzer.dart';
import 'automix/automix_engine.dart';
import 'automix/automix_models.dart';
import 'crossfade_engine.dart';
import 'procesos.dart' show sufijoEjecutable;
import 'yt_models.dart';

class YtPlayerException implements Exception {
  final String message;
  YtPlayerException(this.message);
  @override
  String toString() => message;
}

class YtPlayer extends ChangeNotifier {
  YtPlayer({
    int volumenInicial = 60,
    CrossfadeConfig crossfadeConfig = const CrossfadeConfig(),
    AudioDeck Function()? deckFactory,
  }) : volumen = volumenInicial.clamp(0, 100),
       _crossfadeConfig = crossfadeConfig {
    final factory =
        deckFactory ?? (libmpvDisponible ? MediaKitAudioDeck.new : null);
    if (factory == null) {
      _dualDeck = null;
      error = motivoSinLibmpv;
      return;
    }
    final dual = DualDeckCrossfadeController<YtTrack>(
      deckFactory: factory,
      resolveNextTrack: _resolverSiguienteParaPrebuffer,
      resolveSource: (track) => _resolverUrl(track.videoId),
      planTransition: _planificarAutoMix,
      config: crossfadeConfig,
      initialVolume: volumen.toDouble(),
    );
    dual.onTrackPromoted = _alPromoverPistaPorCrossfade;
    _dualDeck = dual;
    _subCompletado = dual.completedStream.listen((_) {
      if (!_cambiando && cola.isNotEmpty) {
        unawaited(siguiente(automatico: true));
      }
    });
    _subError = dual.errorStream.listen((e) {
      error = 'Error de reproducción: $e';
      notifyListeners();
    });
  }

  static bool libmpvDisponible = true;

  static String motivoSinLibmpv =
      'No se encuentra libmpv, la librería que reproduce el audio de NeoTube. '
      'Instala el paquete de tu distribución (Arch: mpv · Debian/Ubuntu: '
      'libmpv2 · Fedora: mpv-libs) y vuelve a abrir NeoFy.';

  DualDeckCrossfadeController<YtTrack>? _dualDeck;
  CrossfadeConfig _crossfadeConfig;

  StreamSubscription<void>? _subCompletado;
  StreamSubscription<String>? _subError;

  bool get disponible => _dualDeck != null;

  bool get sonando => _dualDeck?.playing ?? false;

  Stream<bool> get cambiosDeSonando =>
      _dualDeck?.playingStream ?? const Stream<bool>.empty();

  Duration get posicion => _dualDeck?.position ?? Duration.zero;

  Stream<Duration> get cambiosDePosicion =>
      _dualDeck?.positionStream ?? const Stream<Duration>.empty();

  Duration get duracion => _dualDeck?.duration ?? Duration.zero;

  CrossfadeConfig get crossfadeConfig => _crossfadeConfig;
  bool get enCrossfade => _dualDeck?.isCrossfading ?? false;
  bool get siguientePrebuffeada => _dualDeck?.hasPrebufferedTrack ?? false;

  @visibleForTesting
  DualDeckCrossfadeController<YtTrack>? get dualDeckForTest => _dualDeck;

  void setCrossfadeConfig(CrossfadeConfig config) {
    if (_crossfadeConfig == config) return;
    _crossfadeConfig = config;
    _dualDeck?.updateConfig(config);
    if (!_disposed) notifyListeners();
  }

  static CrossfadeConfig configurarTransicion(
    ModoTransicion modo,
    int segundos,
  ) => CrossfadeConfig(
    enabled: modo != ModoTransicion.desactivado,
    automix: modo == ModoTransicion.automix,
    duration: Duration(
      seconds: segundos.clamp(kCrossfadeMinSegundos, kCrossfadeMaxSegundos),
    ),
  );

  Future<TransitionPlan?> _planificarAutoMix(
    String urlActual,
    Duration duracion,
    PrebufferedTrack<YtTrack> siguiente,
  ) async {
    final actualId = actual?.videoId ?? '';
    final albumOrdenado = siguienteEsDelAlbum?.call() ?? false;
    final analisis = await Future.wait([
      AudioAnalyzer.analyzeMedia(
        urlActual,
        trackId: actualId,
        trackEnd: duracion,
      ),
      AudioAnalyzer.analyzeMedia(
        siguiente.source,
        trackId: siguiente.track.videoId,
      ),
    ]);
    final saliente = analisis[0];
    final entrante = analisis[1];
    if (saliente == null || entrante == null) return null;

    final duracionDesfase = _crossfadeConfig.duration.inMilliseconds;
    final plan =
        AutoMixEngine(
          config: AutoMixConfig(
            defaultCrossfadeMs: duracionDesfase,
            minMixDurationMs: kCrossfadeMinSegundos * 1000,
            maxMixDurationMs: kCrossfadeMaxSegundos * 1000,
          ),
        ).planTransition(
          outgoing: saliente,
          incoming: entrante,
          isContinuousAlbum:
              albumOrdenado &&
              saliente.energyProfile.isNotEmpty &&
              entrante.energyProfile.isNotEmpty &&
              saliente.energyProfile.last > 0.01 &&
              entrante.energyProfile.first > 0.01,
        );
    return plan.strategy == AutoMixStrategy.smoothCrossfade ? null : plan;
  }

  Future<void> Function()? alEmpezarAReproducir;
  Future<YtTrack?> Function()? obtenerSiguientePista;
  bool Function()? siguienteEsDelAlbum;
  void Function(YtTrack pista)? alPromoverPorCrossfade;

  List<YtTrack> cola = const [];
  int indice = -1;

  String? contexto;

  YtTrack? get actual =>
      (indice >= 0 && indice < cola.length) ? cola[indice] : null;
  bool get hayNada => actual == null;
  bool get puedeSaltar => indice + 1 < cola.length;
  bool get puedeVolver => cola.isNotEmpty;

  String? resolviendo;
  String? error;

  bool _cambiando = false;
  int _cambio = 0;

  final Map<String, ({String url, DateTime hasta})> _urls = {};
  static const _vidaDeUrl = Duration(minutes: 45);
  static File? _ytDlpCache;
  bool _disposed = false;

  static File? findYtDlpBinary() {
    final cache = _ytDlpCache;
    if (cache != null && cache.existsSync()) return cache;
    final nombre = 'yt-dlp$sufijoEjecutable';
    for (final c in [
      p.join(p.dirname(Platform.resolvedExecutable), nombre),
      p.join(Directory.current.path, 'tool', 'ytdlp-build', 'bin', nombre),
    ]) {
      final f = File(c);
      if (f.existsSync()) {
        _ytDlpCache = f;
        return f;
      }
    }
    final enPath = _enElPath(nombre);
    if (enPath != null) _ytDlpCache = enPath;
    return enPath;
  }

  static File? _enElPath(String nombre) {
    final path = Platform.environment['PATH'];
    if (path == null) return null;
    for (final dir in path.split(Platform.isWindows ? ';' : ':')) {
      if (dir.trim().isEmpty) continue;
      try {
        final f = File(p.join(dir, nombre));
        if (f.existsSync()) return f;
      } catch (_) {}
    }
    return null;
  }

  static String get _pathMinimo => Platform.isWindows
      ? [
          '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\system32',
          Platform.environment['SystemRoot'] ?? r'C:\Windows',
        ].join(';')
      : '/usr/bin:/bin';

  static Future<ProcessResult> _ejecutar(String ruta, List<String> args) async {
    final res = await Process.run(
      ruta,
      args,
    ).timeout(const Duration(seconds: 25));
    if (res.exitCode == 0) return res;
    final salida = '${res.stderr}';
    final esDelPath =
        salida.contains('untrusted mount point') ||
        salida.contains('WinError 448');
    if (!esDelPath) return res;
    debugPrint(
      '[NeoTube] yt-dlp no pudo recorrer el PATH; reintento con uno mínimo',
    );
    return Process.run(
      ruta,
      args,
      environment: {'PATH': _pathMinimo},
    ).timeout(const Duration(seconds: 25));
  }

  static Future<String?> versionDeYtDlp() async {
    final bin = findYtDlpBinary();
    if (bin == null) return null;
    try {
      final res = await _ejecutar(bin.path, ['--version']);
      if (res.exitCode != 0) return null;
      final v = (res.stdout as String).trim();
      return v.isEmpty ? null : v;
    } catch (_) {
      return null;
    }
  }

  Future<String> _resolverUrl(String videoId) async {
    final guardada = _urls[videoId];
    if (guardada != null && guardada.hasta.isAfter(DateTime.now())) {
      return guardada.url;
    }

    final bin = findYtDlpBinary();
    if (bin == null) {
      throw YtPlayerException(
        'No se encuentra yt-dlp. Ejecuta tool/fetch_ytdlp.ps1 (o .sh en Linux).',
      );
    }
    final res = await _ejecutar(bin.path, [
      '-f',
      'bestaudio',
      '-g',
      'https://www.youtube.com/watch?v=$videoId',
    ]);
    if (res.exitCode != 0) {
      throw YtPlayerException(
        'yt-dlp no pudo resolver el vídeo: ${res.stderr}',
      );
    }
    final url = (res.stdout as String).trim().split('\n').first.trim();
    if (url.isEmpty) throw YtPlayerException('yt-dlp no devolvió ninguna URL.');

    if (_urls.length > 12) _urls.clear();
    _urls[videoId] = (url: url, hasta: DateTime.now().add(_vidaDeUrl));
    return url;
  }

  Future<YtTrack?> _resolverSiguienteParaPrebuffer() async {
    if (indice + 1 < cola.length) {
      return cola[indice + 1];
    }
    final proveedor = obtenerSiguientePista;
    if (proveedor != null) {
      return proveedor();
    }
    return null;
  }

  void _alPromoverPistaPorCrossfade(YtTrack promovida) {
    if (indice + 1 < cola.length &&
        cola[indice + 1].videoId == promovida.videoId) {
      indice++;
      if (!_disposed) notifyListeners();
      _adelantarSiguiente();
      return;
    }
    cola = List.unmodifiable([promovida]);
    indice = 0;
    alPromoverPorCrossfade?.call(promovida);
    if (!_disposed) notifyListeners();
  }

  Future<void> invalidarTransicion() async {
    _cambio++;
    _cambiando = false;
    resolviendo = null;
    await _dualDeck?.invalidatePrebuffer(defer: true);
  }

  void reanudarPreparacion() => _dualDeck?.resumePrebuffer();

  void _adelantarSiguiente() {
    final proxima = indice + 1 < cola.length ? cola[indice + 1] : null;
    if (proxima == null) return;
    final guardada = _urls[proxima.videoId];
    if (guardada != null && guardada.hasta.isAfter(DateTime.now())) return;
    unawaited(_resolverUrl(proxima.videoId).catchError((_) => ''));
  }

  Future<void> reproducirLista(
    List<YtTrack> pistas, {
    int desde = 0,
    String? contexto,
  }) async {
    if (pistas.isEmpty || !disponible) return;
    cola = List.unmodifiable(pistas);
    this.contexto = contexto;
    indice = desde.clamp(0, pistas.length - 1);
    await _abrirActual();
  }

  Future<void> reproducirPista(YtTrack t) => reproducirLista([t]);

  Future<void> _abrirActual() async {
    final t = actual;
    final dual = _dualDeck;
    if (t == null || dual == null) return;
    final cambio = ++_cambio;
    _cambiando = true;
    resolviendo = t.videoId;
    error = null;
    notifyListeners();
    try {
      await dual.invalidatePrebuffer(defer: true);
      if (_disposed || cambio != _cambio) return;
      await alEmpezarAReproducir?.call();
      final url = await _resolverUrl(t.videoId);
      if (_disposed || cambio != _cambio) return;
      await dual.openTrack(url);
      _adelantarSiguiente();
    } catch (e) {
      if (!_disposed && cambio == _cambio) {
        error = '$e';
        rethrow;
      }
    } finally {
      if (!_disposed && cambio == _cambio) {
        reanudarPreparacion();
        resolviendo = null;
        _cambiando = false;
        notifyListeners();
      }
    }
  }

  Future<void> Function()? alAcabarLaCola;

  Future<void> siguiente({bool automatico = false}) async {
    final dual = _dualDeck;
    if (dual == null) return;
    if (!puedeSaltar) {
      if (!automatico) return;
      if (alAcabarLaCola != null) {
        await alAcabarLaCola!();
        return;
      }
      await dual.pause();
      await dual.seek(Duration.zero);
      return;
    }
    indice++;
    try {
      await _abrirActual();
    } catch (_) {
      if (automatico && puedeSaltar) await siguiente(automatico: true);
    }
  }

  Future<void> anterior() async {
    final dual = _dualDeck;
    if (dual == null) return;
    if (dual.position.inSeconds > 3 || indice <= 0) {
      await dual.seek(Duration.zero);
      return;
    }
    indice--;
    await _abrirActual();
  }

  Future<void> alternar() async {
    final dual = _dualDeck;
    if (dual == null) return;
    if (!dual.playing &&
        actual != null &&
        dual.position >= dual.duration &&
        dual.duration > Duration.zero) {
      await dual.seek(Duration.zero);
    }
    await (dual.playing ? dual.pause() : dual.play());
  }

  void Function(int ms)? onSalto;

  int volumen;

  void Function(int volumen)? onVolumenFijado;

  Future<void> setVolumen(int v) async {
    final nuevo = v.clamp(0, 100);
    if (nuevo == volumen) return;
    volumen = nuevo;
    if (!_disposed) notifyListeners();
    onVolumenFijado?.call(nuevo);
    await _dualDeck?.setMasterVolume(nuevo.toDouble());
  }

  Future<void> pause() async => _dualDeck?.pause();
  Future<void> resume() async => _dualDeck?.play();

  Future<void> seek(Duration d) async {
    final dual = _dualDeck;
    if (dual == null) return;
    await dual.seek(d);
    onSalto?.call(d.inMilliseconds);
  }

  Future<void> stop() async {
    _cambio++;
    _cambiando = false;
    resolviendo = null;
    await _dualDeck?.stop();
    cola = const [];
    indice = -1;
    contexto = null;
    error = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subCompletado?.cancel());
    unawaited(_subError?.cancel());
    unawaited(_dualDeck?.dispose());
    super.dispose();
  }
}

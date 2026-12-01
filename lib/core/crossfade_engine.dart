import 'dart:async';
import 'dart:math' as math;

import 'package:media_kit/media_kit.dart';

/// Configuración del motor de transición simple por desfase (crossfade).
class CrossfadeConfig {
  const CrossfadeConfig({
    this.enabled = false,
    this.duration = const Duration(seconds: 5),
    this.prebufferWindow = const Duration(seconds: 8),
    this.tickInterval = const Duration(milliseconds: 50),
  });

  /// Activa o desactiva el crossfade entre pistas consecutivas.
  final bool enabled;

  /// Duración del solapamiento entre la pista saliente y la entrante.
  final Duration duration;

  /// Antelación mínima antes del final de la pista activa para iniciar
  /// el prebuffering y la decodificación anticipada de la siguiente pista.
  final Duration prebufferWindow;

  /// Intervalo de actualización de la curva de volumen durante el crossfade.
  final Duration tickInterval;

  /// Ventana efectiva de prebuffering: siempre al menos tan grande como
  /// [prebufferWindow] y al menos 2 segundos por delante de [duration].
  Duration get effectivePrebufferLead {
    final minLead = duration + const Duration(seconds: 2);
    return prebufferWindow > minLead ? prebufferWindow : minLead;
  }

  CrossfadeConfig copyWith({
    bool? enabled,
    Duration? duration,
    Duration? prebufferWindow,
    Duration? tickInterval,
  }) {
    return CrossfadeConfig(
      enabled: enabled ?? this.enabled,
      duration: duration ?? this.duration,
      prebufferWindow: prebufferWindow ?? this.prebufferWindow,
      tickInterval: tickInterval ?? this.tickInterval,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CrossfadeConfig &&
        other.enabled == enabled &&
        other.duration == duration &&
        other.prebufferWindow == prebufferWindow &&
        other.tickInterval == tickInterval;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, duration, prebufferWindow, tickInterval);
}

/// Curva de volumen equal-power para evitar la caída percibida de ~3 dB
/// en el punto medio del solapamiento.
class EqualPowerCurve {
  const EqualPowerCurve._();

  /// Ganancia de la pista saliente en `[0.0, 1.0]` para un progreso `t` en `[0.0, 1.0]`.
  static double outgoingGain(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return math.cos(clamped * (math.pi / 2.0));
  }

  /// Ganancia de la pista entrante en `[0.0, 1.0]` para un progreso `t` en `[0.0, 1.0]`.
  static double incomingGain(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return math.sin(clamped * (math.pi / 2.0));
  }
}

/// Abstracción mínima de un reproductor individual (Deck A / Deck B)
/// para permitir pruebas deterministas sin depender de libmpv.
abstract class AudioDeck {
  bool get playing;
  Duration get position;
  Duration get duration;

  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<String> get errorStream;

  Future<void> open(String source, {bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> stop();
  Future<void> dispose();
}

/// Implementación de [AudioDeck] respaldada por `media_kit.Player` (libmpv).
class MediaKitAudioDeck implements AudioDeck {
  MediaKitAudioDeck() : _player = Player();

  final Player _player;

  @override
  bool get playing => _player.state.playing;

  @override
  Duration get position => _player.state.position;

  @override
  Duration get duration => _player.state.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Future<void> open(String source, {bool play = true}) =>
      _player.open(Media(source), play: play);

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 100.0));

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// Identificador de la pista prebuffeada en el reproductor en espera.
class PrebufferedTrack<T> {
  const PrebufferedTrack({
    required this.track,
    required this.source,
  });

  final T track;
  final String source;
}

/// Controlador de doble reproductor (Player A activo / Player B en espera)
/// con prebuffering anticipado, curva equal-power y limpieza del deck saliente.
class DualDeckCrossfadeController<T> {
  DualDeckCrossfadeController({
    required AudioDeck Function() deckFactory,
    required this.resolveNextTrack,
    required this.resolveSource,
    required this.trackKey,
    CrossfadeConfig config = const CrossfadeConfig(),
    double initialVolume = 60.0,
    DateTime Function()? now,
  })  : // ignore: prefer_initializing_formals
        _deckFactory = deckFactory,
        // ignore: prefer_initializing_formals
        _config = config,
        _masterVolume = initialVolume.clamp(0.0, 100.0),
        _now = now ?? DateTime.now {
    _activeDeck = _deckFactory();
    _standbyDeck = _deckFactory();
    unawaited(_activeDeck.setVolume(_masterVolume));
    unawaited(_standbyDeck.setVolume(0.0));
    _bindActiveDeckStreams();
  }

  final AudioDeck Function() _deckFactory;

  /// Devuelve la siguiente pista a reproducir tras la actual, o `null` si no hay.
  final Future<T?> Function() resolveNextTrack;

  /// Resuelve la URL o ruta reproducible de una pista.
  final Future<String> Function(T track) resolveSource;

  /// Identificador único de una pista para evitar prebufferear dos veces la misma.
  final String Function(T track) trackKey;

  final DateTime Function() _now;

  CrossfadeConfig _config;
  CrossfadeConfig get config => _config;

  double _masterVolume;
  double get masterVolume => _masterVolume;

  late AudioDeck _activeDeck;
  late AudioDeck _standbyDeck;

  AudioDeck get activeDeck => _activeDeck;
  AudioDeck get standbyDeck => _standbyDeck;

  final _playingCtrl = StreamController<bool>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _completedCtrl = StreamController<void>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  Stream<bool> get playingStream => _playingCtrl.stream;
  Stream<Duration> get positionStream => _positionCtrl.stream;
  Stream<void> get completedStream => _completedCtrl.stream;
  Stream<String> get errorStream => _errorCtrl.stream;

  /// Se invoca cuando el crossfade termina (o cuando el deck en espera pasa
  /// a ser el deck activo) con la pista que ha pasado a primer plano.
  FutureOr<void> Function(T nextTrack)? onTrackPromoted;

  /// Se invoca cuando comienza el crossfade hacia [nextTrack].
  void Function(T nextTrack)? onCrossfadeStarted;

  StreamSubscription<bool>? _subPlaying;
  StreamSubscription<Duration>? _subPosition;
  StreamSubscription<bool>? _subCompleted;
  StreamSubscription<String>? _subError;

  PrebufferedTrack<T>? _prebuffered;
  String? _prebufferingKey;
  bool _prebuffering = false;
  bool _crossfading = false;
  bool _openingActive = false;
  bool _disposed = false;

  Timer? _fadeTimer;
  DateTime? _fadeStartedAt;
  Duration _fadeElapsedBeforePause = Duration.zero;
  double _lastFadeProgress = 0.0;
  T? _crossfadingTarget;

  bool get isCrossfading => _crossfading;
  bool get hasPrebufferedTrack => _prebuffered != null;
  PrebufferedTrack<T>? get prebufferedTrack => _prebuffered;

  bool get playing => _activeDeck.playing;
  Duration get position => _activeDeck.position;
  Duration get duration => _activeDeck.duration;

  void updateConfig(CrossfadeConfig newConfig) {
    _config = newConfig;
  }

  void _bindActiveDeckStreams() {
    unawaited(_subPlaying?.cancel());
    unawaited(_subPosition?.cancel());
    unawaited(_subCompleted?.cancel());
    unawaited(_subError?.cancel());

    _subPlaying = _activeDeck.playingStream.listen((val) {
      if (!_disposed) _playingCtrl.add(val);
    });
    _subPosition = _activeDeck.positionStream.listen((pos) {
      if (_disposed) return;
      _positionCtrl.add(pos);
      _evaluateTiming(pos, _activeDeck.duration);
    });
    _subCompleted = _activeDeck.completedStream.listen((completed) {
      if (_disposed || !completed || _openingActive || _crossfading) return;
      _completedCtrl.add(null);
    });
    _subError = _activeDeck.errorStream.listen((err) {
      if (!_disposed) _errorCtrl.add(err);
    });
  }

  /// Abre una pista en el reproductor activo, cancelando cualquier crossfade
  /// o prebuffering previo.
  Future<void> openTrack(String source, {bool play = true}) async {
    if (_disposed) return;
    _openingActive = true;
    try {
      await _cancelCrossfadeAndResetStandby();
      await _activeDeck.setVolume(_masterVolume);
      await _activeDeck.open(source, play: play);
    } finally {
      _openingActive = false;
    }
  }

  /// Limpia el estado de prebuffering del reproductor en espera (p. ej. al
  /// cambiar la cola).
  Future<void> invalidatePrebuffer() async {
    if (_crossfading) return;
    _prebuffered = null;
    _prebufferingKey = null;
    await _standbyDeck.stop();
    await _standbyDeck.setVolume(0.0);
  }

  Future<void> play() async {
    if (_disposed) return;
    await _activeDeck.play();
    if (_crossfading) {
      await _standbyDeck.play();
      _resumeFadeTimer();
    }
  }

  Future<void> pause() async {
    if (_disposed) return;
    await _activeDeck.pause();
    if (_crossfading) {
      await _standbyDeck.pause();
      _pauseFadeTimer();
    }
  }

  Future<void> seek(Duration target) async {
    if (_disposed) return;
    if (_crossfading) {
      await _cancelCrossfadeAndResetStandby();
      await _activeDeck.setVolume(_masterVolume);
    }
    await _activeDeck.seek(target);
  }

  Future<void> stop() async {
    if (_disposed) return;
    await _cancelCrossfadeAndResetStandby();
    await _activeDeck.stop();
    await _activeDeck.setVolume(_masterVolume);
  }

  Future<void> setMasterVolume(double volume) async {
    final clamped = volume.clamp(0.0, 100.0);
    _masterVolume = clamped;
    if (_disposed) return;
    if (_crossfading) {
      await _applyFadeVolumes(_lastFadeProgress);
    } else {
      await _activeDeck.setVolume(clamped);
    }
  }

  void _evaluateTiming(Duration pos, Duration dur) {
    if (_disposed || _openingActive || _crossfading) return;
    if (dur <= Duration.zero) return;
    final remaining = dur - pos;
    if (remaining <= Duration.zero) return;

    final lead = _config.effectivePrebufferLead;
    if (remaining <= lead && !_prebuffering && _prebuffered == null) {
      unawaited(_prebufferNextIfAvailable());
    }

    if (_config.enabled &&
        _config.duration > Duration.zero &&
        dur > _config.duration &&
        _activeDeck.playing &&
        remaining <= _config.duration) {
      unawaited(_startCrossfadeIfReady());
    }
  }

  Future<void> _prebufferNextIfAvailable() async {
    if (_disposed || _prebuffering || _crossfading) return;
    _prebuffering = true;
    try {
      final next = await resolveNextTrack();
      if (_disposed || next == null) return;
      final key = trackKey(next);
      if (_prebuffered != null && trackKey(_prebuffered!.track) == key) {
        return;
      }
      _prebufferingKey = key;
      final src = await resolveSource(next);
      if (_disposed || _prebufferingKey != key || _crossfading) return;

      await _standbyDeck.setVolume(0.0);
      await _standbyDeck.open(src, play: false);
      if (_disposed || _prebufferingKey != key || _crossfading) return;
      _prebuffered = PrebufferedTrack<T>(track: next, source: src);
    } catch (_) {
      // Si falla el prebuffering, el reproductor caerá en el flujo normal al terminar.
    } finally {
      _prebuffering = false;
    }
  }

  Future<void> _startCrossfadeIfReady() async {
    if (_disposed || _crossfading || !_config.enabled) return;
    final pre = _prebuffered;
    if (pre == null) return;

    _crossfading = true;
    _crossfadingTarget = pre.track;
    _lastFadeProgress = 0.0;
    _fadeElapsedBeforePause = Duration.zero;
    _fadeStartedAt = _now();

    try {
      await _standbyDeck.setVolume(0.0);
      await _standbyDeck.play();
      onCrossfadeStarted?.call(pre.track);
      _startFadeTimer();
    } catch (_) {
      await _cancelCrossfadeAndResetStandby();
      await _activeDeck.setVolume(_masterVolume);
    }
  }

  void _startFadeTimer() {
    _fadeTimer?.cancel();
    _fadeTimer = Timer.periodic(_config.tickInterval, (_) {
      unawaited(_onFadeTick());
    });
  }

  void _pauseFadeTimer() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (_fadeStartedAt != null) {
      _fadeElapsedBeforePause += _now().difference(_fadeStartedAt!);
      _fadeStartedAt = null;
    }
  }

  void _resumeFadeTimer() {
    if (!_crossfading || _fadeTimer != null) return;
    _fadeStartedAt = _now();
    _startFadeTimer();
  }

  Future<void> _onFadeTick() async {
    if (_disposed || !_crossfading) return;
    final totalMs = _config.duration.inMilliseconds;
    if (totalMs <= 0) {
      await _completeCrossfade();
      return;
    }
    final currentRun =
        _fadeStartedAt != null ? _now().difference(_fadeStartedAt!) : Duration.zero;
    final elapsed = _fadeElapsedBeforePause + currentRun;
    final t = (elapsed.inMilliseconds / totalMs).clamp(0.0, 1.0);
    _lastFadeProgress = t;

    await _applyFadeVolumes(t);

    if (t >= 1.0) {
      await _completeCrossfade();
    }
  }

  /// Permite avanzar manualmente un paso del crossfade en pruebas unitarias
  /// usando el reloj inyectado.
  Future<void> stepCrossfadeForTest() => _onFadeTick();

  Future<void> _applyFadeVolumes(double t) async {
    final outVol = _masterVolume * EqualPowerCurve.outgoingGain(t);
    final inVol = _masterVolume * EqualPowerCurve.incomingGain(t);
    await _activeDeck.setVolume(outVol);
    await _standbyDeck.setVolume(inVol);
  }

  Future<void> _completeCrossfade() async {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeStartedAt = null;
    _fadeElapsedBeforePause = Duration.zero;

    if (!_crossfading) return;
    final promotedTrack = _crossfadingTarget;

    final outgoing = _activeDeck;
    final incoming = _standbyDeck;

    // Intercambiamos roles: el deck entrante pasa a ser el activo.
    _activeDeck = incoming;
    _standbyDeck = outgoing;
    _crossfading = false;
    _crossfadingTarget = null;
    _prebuffered = null;
    _prebufferingKey = null;

    await _activeDeck.setVolume(_masterVolume);
    _bindActiveDeckStreams();

    // Limpiamos y liberamos recursos del reproductor saliente.
    await outgoing.stop();
    await outgoing.setVolume(0.0);

    if (promotedTrack != null) {
      await onTrackPromoted?.call(promotedTrack);
    }
  }

  Future<void> _cancelCrossfadeAndResetStandby() async {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeStartedAt = null;
    _fadeElapsedBeforePause = Duration.zero;
    _lastFadeProgress = 0.0;
    _crossfading = false;
    _crossfadingTarget = null;
    _prebuffered = null;
    _prebufferingKey = null;
    await _standbyDeck.stop();
    await _standbyDeck.setVolume(0.0);
  }

  Future<void> dispose() async {
    _disposed = true;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    await _subPlaying?.cancel();
    await _subPosition?.cancel();
    await _subCompleted?.cancel();
    await _subError?.cancel();
    await _activeDeck.dispose();
    await _standbyDeck.dispose();
    await _playingCtrl.close();
    await _positionCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
  }
}

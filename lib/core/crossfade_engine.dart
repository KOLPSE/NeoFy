import 'dart:async';
import 'dart:math' as math;

import 'package:media_kit/media_kit.dart';

import 'automix/automix_models.dart';

/// Configuración del motor de transición simple por desfase (crossfade).
class CrossfadeConfig {
  const CrossfadeConfig({
    this.enabled = false,
    this.automix = false,
    this.duration = const Duration(seconds: 5),
    this.prebufferWindow = const Duration(seconds: 8),
    this.tickInterval = const Duration(milliseconds: 50),
  });

  /// Activa o desactiva el crossfade entre pistas consecutivas.
  final bool enabled;
  final bool automix;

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
    bool? automix,
    Duration? duration,
    Duration? prebufferWindow,
    Duration? tickInterval,
  }) {
    return CrossfadeConfig(
      enabled: enabled ?? this.enabled,
      automix: automix ?? this.automix,
      duration: duration ?? this.duration,
      prebufferWindow: prebufferWindow ?? this.prebufferWindow,
      tickInterval: tickInterval ?? this.tickInterval,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CrossfadeConfig &&
        other.enabled == enabled &&
        other.automix == automix &&
        other.duration == duration &&
        other.prebufferWindow == prebufferWindow &&
        other.tickInterval == tickInterval;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, automix, duration, prebufferWindow, tickInterval);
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
abstract interface class TempoAudioDeck {
  Future<void> setRate(double rate);
}

class MediaKitAudioDeck implements AudioDeck, TempoAudioDeck {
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
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// Identificador de la pista prebuffeada en el reproductor en espera.
class PrebufferedTrack<T> {
  const PrebufferedTrack({required this.track, required this.source});

  final T track;
  final String source;
}

/// Controlador de doble reproductor (Player A activo / Player B en espera)
/// con prebuffering anticipado, curva equal-power y limpieza del deck saliente.
class DualDeckCrossfadeController<T> {
  DualDeckCrossfadeController({
    required this._deckFactory,
    required this.resolveNextTrack,
    required this.resolveSource,
    this.planTransition,
    this._config = const CrossfadeConfig(),
    double initialVolume = 60.0,
    DateTime Function()? now,
  }) : _masterVolume = initialVolume.clamp(0.0, 100.0),
       _now = now ?? DateTime.now {
    _activeDeck = _deckFactory();
    _bindActiveDeckStreams();
  }

  final AudioDeck Function() _deckFactory;

  /// Devuelve la siguiente pista a reproducir tras la actual, o `null` si no hay.
  final Future<T?> Function() resolveNextTrack;

  /// Resuelve la URL o ruta reproducible de una pista.
  final Future<String> Function(T track) resolveSource;

  final Future<TransitionPlan?> Function(
    String outgoingSource,
    Duration outgoingDuration,
    PrebufferedTrack<T> incoming,
  )?
  planTransition;

  final DateTime Function() _now;

  CrossfadeConfig _config;
  CrossfadeConfig get config => _config;

  double _masterVolume;
  double get masterVolume => _masterVolume;

  late AudioDeck _activeDeck;
  AudioDeck? _standbyDeck;

  AudioDeck get activeDeck => _activeDeck;
  AudioDeck get standbyDeck => _standbyDeck ??= _deckFactory();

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
  void Function(T nextTrack)? onTrackPromoted;

  /// Se invoca cuando comienza el crossfade hacia [nextTrack].
  void Function(T nextTrack)? onCrossfadeStarted;

  StreamSubscription<bool>? _subPlaying;
  StreamSubscription<Duration>? _subPosition;
  StreamSubscription<bool>? _subCompleted;
  StreamSubscription<String>? _subError;
  StreamSubscription<String>? _subStandbyError;

  PrebufferedTrack<T>? _prebuffered;
  String? _activeSource;
  TransitionPlan? _plan;
  int _generation = 0;
  Future<void> _operations = Future.value();
  bool _timingQueued = false;
  bool _tickQueued = false;
  bool _deferPrebuffer = false;
  Duration? _retryAfter;
  ({Duration start, Duration duration, double from, double to})? _rateRestore;
  bool _prebuffering = false;
  bool _crossfading = false;
  bool _openingActive = false;
  bool _disposed = false;

  Timer? _fadeTimer;
  DateTime? _fadeStartedAt;
  Duration _fadeElapsedBeforePause = Duration.zero;
  Duration _fadeDuration = Duration.zero;
  double _lastFadeProgress = 0.0;
  T? _crossfadingTarget;

  bool get isCrossfading => _crossfading;
  bool get hasPrebufferedTrack => _prebuffered != null;
  PrebufferedTrack<T>? get prebufferedTrack => _prebuffered;

  bool get playing => _activeDeck.playing;
  Duration get position => _activeDeck.position;
  Duration get duration => _activeDeck.duration;

  void updateConfig(CrossfadeConfig newConfig) {
    if (_config == newConfig) return;
    _config = newConfig;
    _inBackground(invalidatePrebuffer());
  }

  Future<void> _run(Future<void> Function() action) {
    final operation = _operations.then((_) => action());
    _operations = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  void _inBackground(Future<void> operation) {
    unawaited(
      operation.then<void>(
        (_) {},
        onError: (Object error, StackTrace _) {
          if (!_disposed) _errorCtrl.add(error.toString());
        },
      ),
    );
  }

  void _bindActiveDeckStreams() {
    unawaited(_subPlaying?.cancel());
    unawaited(_subPosition?.cancel());
    unawaited(_subCompleted?.cancel());
    unawaited(_subError?.cancel());

    final deck = _activeDeck;
    _subPlaying = deck.playingStream.listen((val) {
      if (!_disposed && identical(deck, _activeDeck)) _playingCtrl.add(val);
    });
    _subPosition = deck.positionStream.listen((pos) {
      if (_disposed || !identical(deck, _activeDeck)) return;
      _positionCtrl.add(pos);
      if (!_timingQueued &&
          (_config.enabled || _rateRestore != null) &&
          !_deferPrebuffer) {
        _timingQueued = true;
        _inBackground(
          _run(() async {
            _timingQueued = false;
            if (identical(deck, _activeDeck)) await _evaluateTiming();
          }),
        );
      }
    });
    _subCompleted = deck.completedStream.listen((completed) {
      if (_disposed || !completed || _openingActive) return;
      final generation = _generation;
      _inBackground(
        _run(() async {
          if (_disposed ||
              _deferPrebuffer ||
              generation != _generation ||
              !identical(deck, _activeDeck)) {
            return;
          }
          if (_crossfading) {
            await _completeCrossfade();
          } else if (_plan?.strategy == AutoMixStrategy.gaplessCut &&
              _prebuffered != null) {
            if (await _startCrossfade(Duration.zero, _plan)) return;
            _completedCtrl.add(null);
          } else {
            _completedCtrl.add(null);
          }
        }),
      );
    });
    _subError = deck.errorStream.listen((err) {
      if (!_disposed && identical(deck, _activeDeck)) _errorCtrl.add(err);
    });
  }

  Future<void> openTrack(String source, {bool play = true}) {
    final generation = ++_generation;
    return _run(() async {
      if (_disposed) return;
      _openingActive = true;
      try {
        await _resetStandby();
        await _activeDeck.setVolume(_masterVolume);
        _rateRestore = null;
        await _setRate(_activeDeck, 1.0);
        await _activeDeck.open(source, play: play);
        _activeSource = source;
      } finally {
        _openingActive = false;
        if (generation == _generation) _deferPrebuffer = false;
      }
    });
  }

  /// Descarta la pista preparada y cualquier resolución en curso.
  Future<void> invalidatePrebuffer({bool defer = false}) {
    _generation++;
    if (defer) _deferPrebuffer = true;
    return _run(() async {
      if (!_disposed) await _resetStandby();
    });
  }

  void resumePrebuffer() => _deferPrebuffer = false;

  Future<void> play() => _run(() async {
    if (_disposed) return;
    await _activeDeck.play();
    if (_crossfading) {
      await standbyDeck.play();
      _fadeStartedAt = _now();
      _startFadeTimer();
    }
  });

  Future<void> pause() => _run(() async {
    if (_disposed) return;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    final startedAt = _fadeStartedAt;
    if (startedAt != null) {
      _fadeElapsedBeforePause += _now().difference(startedAt);
      _fadeStartedAt = null;
    }
    await _activeDeck.pause();
    if (_crossfading) await standbyDeck.pause();
  });

  Future<void> seek(Duration target) {
    _generation++;
    return _run(() async {
      if (_disposed) return;
      await _resetStandby();
      _rateRestore = null;
      await _setRate(_activeDeck, 1.0);
      await _activeDeck.seek(target);
    });
  }

  Future<void> stop() {
    _generation++;
    return _run(() async {
      if (_disposed) return;
      await _resetStandby();
      _rateRestore = null;
      _activeSource = null;
      await _activeDeck.stop();
      _deferPrebuffer = false;
    });
  }

  Future<void> setMasterVolume(double volume) {
    _masterVolume = volume.clamp(0.0, 100.0);
    return _run(() async {
      if (_disposed) return;
      if (_crossfading) {
        await _applyFadeVolumes(_lastFadeProgress);
      } else {
        await _activeDeck.setVolume(_masterVolume);
      }
    });
  }

  Future<void> _evaluateTiming() async {
    final restore = _rateRestore;
    if (restore != null && !_disposed && _activeDeck.playing) {
      final elapsed = position - restore.start;
      final t = (elapsed.inMilliseconds / restore.duration.inMilliseconds)
          .clamp(0.0, 1.0);
      final eased = (1 - math.cos(math.pi * t)) / 2;
      await _setRate(
        _activeDeck,
        restore.from + (restore.to - restore.from) * eased,
      );
      if (t >= 1.0) _rateRestore = null;
    }
    if (_disposed ||
        _openingActive ||
        _deferPrebuffer ||
        !_config.enabled ||
        _crossfading ||
        !_activeDeck.playing) {
      return;
    }
    final pos = _activeDeck.position;
    final dur = _activeDeck.duration;
    final remaining = dur - pos;
    if (_config.duration <= Duration.zero ||
        dur <= _config.duration ||
        remaining <= Duration.zero ||
        _activeSource == null) {
      return;
    }

    final lead = _config.automix
        ? const Duration(seconds: 35)
        : _config.effectivePrebufferLead;
    final retryAfter = _retryAfter;
    if (remaining <= lead &&
        !_prebuffering &&
        _prebuffered == null &&
        (retryAfter == null || pos >= retryAfter)) {
      unawaited(_prebufferNext(dur));
    }

    var plan = _plan;
    if (_prebuffered == null || plan?.strategy == AutoMixStrategy.gaplessCut) {
      return;
    }
    if (plan != null && pos.inMilliseconds - plan.mixOutStartMs > 750) {
      plan = null;
    }
    final start = plan == null
        ? dur - _config.duration
        : Duration(milliseconds: plan.mixOutStartMs);
    if (pos < start) return;
    final planned = plan == null
        ? _config.duration
        : Duration(milliseconds: plan.transitionDurationMs);
    final fade = planned - (pos - start);
    if (fade > const Duration(milliseconds: 100)) {
      await _startCrossfade(fade, plan);
    }
  }

  Future<void> _prebufferNext(Duration currentDuration) async {
    final generation = _generation;
    final outgoing = _activeSource!;
    final analyze = _config.automix ? planTransition : null;
    _prebuffering = true;
    try {
      final next = await resolveNextTrack();
      if (!_isCurrent(generation) || next == null) return;
      final source = await resolveSource(next);
      if (!_isCurrent(generation)) return;
      final track = PrebufferedTrack(track: next, source: source);
      await _run(() async {
        if (!_isCurrent(generation)) return;
        final deck = standbyDeck;
        await _subStandbyError?.cancel();
        _subStandbyError = deck.errorStream.listen((_) {
          if (_isCurrent(generation)) {
            _inBackground(
              _run(() async {
                if (!_isCurrent(generation)) return;
                final ended =
                    _crossfading &&
                    !_activeDeck.playing &&
                    position >= duration;
                _generation++;
                await _resetStandby();
                _retryAfter = position + const Duration(seconds: 2);
                if (ended) _completedCtrl.add(null);
              }),
            );
          }
        });
        await deck.setVolume(0.0);
        await _setRate(deck, 1.0);
        await deck.open(source, play: false);
        if (_isCurrent(generation)) _prebuffered = track;
      });
      if (analyze != null && _isCurrent(generation)) {
        final plan = await analyze(outgoing, currentDuration, track);
        if (_isCurrent(generation) && !_crossfading) _plan = plan;
      }
    } on Exception {
      // La precarga es opcional: al terminar se usa el avance normal.
    } finally {
      if (_isCurrent(generation)) {
        _retryAfter = position + const Duration(seconds: 2);
      }
      _prebuffering = false;
    }
  }

  bool _isCurrent(int generation) =>
      !_disposed &&
      generation == _generation &&
      _config.enabled &&
      !_deferPrebuffer;

  Future<bool> _startCrossfade(Duration fade, TransitionPlan? plan) async {
    final pre = _prebuffered;
    if (pre == null) return false;
    final generation = _generation;
    try {
      if (plan != null && plan.mixInStartMs > 0) {
        await standbyDeck.seek(Duration(milliseconds: plan.mixInStartMs));
      }
      await _setRate(standbyDeck, plan?.incomingInitialRate ?? 1.0);
      await standbyDeck.play();
    } on Exception {
      _generation++;
      await _resetStandby();
      return false;
    }
    if (!_isCurrent(generation)) return false;

    _crossfading = true;
    _crossfadingTarget = pre.track;
    _fadeDuration = fade;
    _plan = plan;
    _fadeStartedAt = _now();
    onCrossfadeStarted?.call(pre.track);
    if (fade == Duration.zero) {
      await _completeCrossfade();
    } else {
      _startFadeTimer();
    }
    return true;
  }

  void _startFadeTimer() {
    _fadeTimer?.cancel();
    final generation = _generation;
    _fadeTimer = Timer.periodic(_config.tickInterval, (_) {
      if (_tickQueued) return;
      _tickQueued = true;
      _inBackground(
        _run(() async {
          _tickQueued = false;
          if (_isCurrent(generation)) await _onFadeTick();
        }),
      );
    });
  }

  Future<void> _onFadeTick() async {
    if (_disposed || !_crossfading || _fadeStartedAt == null) return;
    final generation = _generation;
    final elapsed =
        _fadeElapsedBeforePause + _now().difference(_fadeStartedAt!);
    final t = (elapsed.inMicroseconds / _fadeDuration.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    _lastFadeProgress = t;
    await _applyFadeVolumes(t);
    if (t >= 1.0 && _isCurrent(generation)) await _completeCrossfade();
  }

  /// Avanza un paso con el reloj inyectado en las pruebas.
  Future<void> stepCrossfadeForTest() => _run(_onFadeTick);

  Future<void> _applyFadeVolumes(double t) async {
    await _activeDeck.setVolume(
      _masterVolume * EqualPowerCurve.outgoingGain(t),
    );
    await standbyDeck.setVolume(
      _masterVolume * EqualPowerCurve.incomingGain(t),
    );
  }

  Future<void> _completeCrossfade() async {
    final track = _crossfadingTarget;
    final source = _prebuffered?.source;
    if (track == null || source == null) return;
    final generation = _generation;
    final outgoing = _activeDeck;
    final incoming = standbyDeck;
    final plan = _plan;

    await _subStandbyError?.cancel();
    _subStandbyError = null;
    await incoming.setVolume(_masterVolume);
    if (!_isCurrent(generation)) return;
    _generation++;
    _activeDeck = incoming;
    _activeSource = source;
    _standbyDeck = outgoing;
    _clearTransition();
    _rateRestore =
        plan != null && plan.usesTimeStretch && plan.rateRestoreDurationMs > 0
        ? (
            start: incoming.position,
            duration: Duration(milliseconds: plan.rateRestoreDurationMs),
            from: plan.incomingInitialRate,
            to: plan.incomingFinalRate,
          )
        : null;
    _bindActiveDeckStreams();
    onTrackPromoted?.call(track);
    _positionCtrl.add(incoming.position);
    _playingCtrl.add(incoming.playing);
    await outgoing.stop();
    await outgoing.setVolume(0.0);
  }

  void _clearTransition() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeStartedAt = null;
    _fadeElapsedBeforePause = Duration.zero;
    _lastFadeProgress = 0.0;
    _crossfading = false;
    _crossfadingTarget = null;
    _prebuffered = null;
    _plan = null;
    _retryAfter = null;
  }

  Future<void> _resetStandby() async {
    final wasCrossfading = _crossfading;
    _clearTransition();
    await _subStandbyError?.cancel();
    _subStandbyError = null;
    if (wasCrossfading) await _activeDeck.setVolume(_masterVolume);
    final standby = _standbyDeck;
    if (standby == null) return;
    await standby.setVolume(0.0);
    await standby.stop();
    await _setRate(standby, 1.0);
  }

  Future<void> _setRate(AudioDeck deck, double rate) async {
    if (deck is TempoAudioDeck) await (deck as TempoAudioDeck).setRate(rate);
  }

  Future<void> dispose() {
    _disposed = true;
    _fadeTimer?.cancel();
    return _run(() async {
      await _subPlaying?.cancel();
      await _subPosition?.cancel();
      await _subCompleted?.cancel();
      await _subError?.cancel();
      await _subStandbyError?.cancel();
      await _activeDeck.dispose();
      await _standbyDeck?.dispose();
      await _playingCtrl.close();
      await _positionCtrl.close();
      await _completedCtrl.close();
      await _errorCtrl.close();
    });
  }
}

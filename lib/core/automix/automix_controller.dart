library;

import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'automix_engine.dart';
import 'automix_models.dart';

abstract class AutoMixDeck {
  Duration get position;
  Duration get duration;

  /// Volume in [0.0, 100.0].
  Future<void> setVolume(double volume);

  /// Playback rate (1.0 = normal). When [preservePitch] is true,
  /// pitch-preserving time-stretching (e.g. scaletempo2) is requested.
  Future<void> setRate(double rate, {bool preservePitch = true});

  Future<void> seek(Duration position);
  Future<void> play();
  Future<void> pause();
}

class MediaKitAutoMixDeck implements AutoMixDeck {
  MediaKitAutoMixDeck(this.player);

  final Player player;
  bool _scaletempoConfigured = false;

  @override
  Duration get position => player.state.position;

  @override
  Duration get duration => player.state.duration;

  @override
  Future<void> setVolume(double volume) =>
      player.setVolume(volume.clamp(0.0, 100.0));

  @override
  Future<void> setRate(double rate, {bool preservePitch = true}) async {
    if (preservePitch && !_scaletempoConfigured) {
      _scaletempoConfigured = true;
      try {
        final dynamic native = player.platform;
        await native?.setProperty('af', 'scaletempo2');
      } catch (_) {
        // Fallback if platform backend does not expose mpv properties.
      }
    }
    await player.setRate(rate.clamp(0.5, 2.0));
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();
}

class AutoMixController {
  AutoMixController({
    this.tickInterval = const Duration(milliseconds: 50),
  });

  final Duration tickInterval;

  Timer? _blendTimer;
  Timer? _rateTimer;
  bool _running = false;

  bool get isTransitioning => _running;

  /// Executes [plan] from [outgoing] to [incoming] at [masterVolume] (0..100).
  Future<void> executeTransition({
    required TransitionPlan plan,
    required AutoMixDeck outgoing,
    required AutoMixDeck incoming,
    required double masterVolume,
    void Function()? onComplete,
  }) async {
    cancel();
    _running = true;
    final clampedVol = masterVolume.clamp(0.0, 100.0);

    if (plan.mixInStartMs > 0) {
      await incoming.seek(Duration(milliseconds: plan.mixInStartMs));
    }

    if (plan.strategy == AutoMixStrategy.gaplessCut ||
        plan.transitionDurationMs <= 0) {
      await incoming.setRate(1.0, preservePitch: true);
      await incoming.setVolume(clampedVol);
      await incoming.play();
      await outgoing.pause();
      await outgoing.setVolume(clampedVol);
      _running = false;
      onComplete?.call();
      return;
    }

    await incoming.setRate(plan.incomingInitialRate, preservePitch: true);
    await incoming.setVolume(0.0);
    await incoming.play();

    final completer = Completer<void>();
    final totalMs = plan.transitionDurationMs;
    final sw = Stopwatch()..start();

    _blendTimer = Timer.periodic(tickInterval, (timer) async {
      if (!_running) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
        return;
      }

      final elapsed = sw.elapsedMilliseconds;
      final t = (elapsed / totalMs).clamp(0.0, 1.0);
      final outGain = AutoMixCurves.equalPowerOut(t);
      final inGain = AutoMixCurves.equalPowerIn(t);

      await outgoing.setVolume(clampedVol * outGain);
      await incoming.setVolume(clampedVol * inGain);

      if (t >= 1.0) {
        timer.cancel();
        await outgoing.pause();
        await outgoing.setVolume(clampedVol);
        await incoming.setVolume(clampedVol);
        _running = false;

        if ((plan.incomingInitialRate - plan.incomingFinalRate).abs() > 0.001 &&
            plan.rateRestoreDurationMs > 0) {
          _startRateRestore(incoming, plan);
        } else {
          await incoming.setRate(plan.incomingFinalRate, preservePitch: true);
        }

        if (!completer.isCompleted) completer.complete();
        onComplete?.call();
      }
    });

    return completer.future;
  }

  void _startRateRestore(AutoMixDeck incoming, TransitionPlan plan) {
    _rateTimer?.cancel();
    final restoreMs = plan.rateRestoreDurationMs;
    final sw = Stopwatch()..start();

    _rateTimer = Timer.periodic(tickInterval, (timer) async {
      final t = (sw.elapsedMilliseconds / restoreMs).clamp(0.0, 1.0);
      final rate = AutoMixCurves.rateRestoreRamp(
        plan.incomingInitialRate,
        plan.incomingFinalRate,
        t,
      );
      await incoming.setRate(rate, preservePitch: true);
      if (t >= 1.0) {
        timer.cancel();
      }
    });
  }

  void cancel() {
    _running = false;
    _blendTimer?.cancel();
    _blendTimer = null;
    _rateTimer?.cancel();
    _rateTimer = null;
  }

  void dispose() {
    cancel();
  }
}

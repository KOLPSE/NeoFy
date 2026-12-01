library;

import 'dart:math' as math;

import '../models.dart';
import 'automix_models.dart';
import 'harmonic_matcher.dart';

class AutoMixConfig {
  const AutoMixConfig({
    this.maxStretchPercent = 0.06,
    this.minMixDurationMs = 4000,
    this.maxMixDurationMs = 16000,
    this.defaultCrossfadeMs = 6000,
    this.minBpmConfidence = 0.25,
    this.minKeyConfidence = 0.20,
    this.rateRestoreDurationMs = 8000,
  });

  /// Maximum pitch-preserving tempo stretch allowed (e.g. 0.06 = +/- 6%).
  final double maxStretchPercent;
  final int minMixDurationMs;
  final int maxMixDurationMs;
  final int defaultCrossfadeMs;
  final double minBpmConfidence;
  final double minKeyConfidence;
  final int rateRestoreDurationMs;
}

class AutoMixCurves {
  const AutoMixCurves._();

  /// Equal-power fade-out gain in [0.0, 1.0] for normalized progress t in [0, 1].
  static double equalPowerOut(double t) {
    final x = t.clamp(0.0, 1.0);
    return math.cos(x * math.pi * 0.5);
  }

  /// Equal-power fade-in gain in [0.0, 1.0] for normalized progress t in [0, 1].
  static double equalPowerIn(double t) {
    final x = t.clamp(0.0, 1.0);
    return math.sin(x * math.pi * 0.5);
  }

  /// Smooth cosine ease-in-out interpolation from [initialRate] to [finalRate].
  static double rateRestoreRamp(
    double initialRate,
    double finalRate,
    double t,
  ) {
    final x = t.clamp(0.0, 1.0);
    final eased = 0.5 * (1.0 - math.cos(math.pi * x));
    return initialRate + (finalRate - initialRate) * eased;
  }
}

class AutoMixEngine {
  const AutoMixEngine({this.config = const AutoMixConfig()});

  final AutoMixConfig config;

  /// Computes a [TransitionPlan] between [outgoing] and [incoming].
  ///
  /// Handles:
  /// 1. Continuous album detection -> [AutoMixStrategy.gaplessCut]
  /// 2. Beat-matched + harmonic DJ mix -> [AutoMixStrategy.beatMatchedHarmonic] / [AutoMixStrategy.beatMatched]
  /// 3. Phrase/silence-aligned mix -> [AutoMixStrategy.phraseAligned]
  /// 4. Graceful fallback -> [AutoMixStrategy.smoothCrossfade]
  TransitionPlan planTransition({
    required TrackAudioAnalysis? outgoing,
    required TrackAudioAnalysis? incoming,
    Track? outgoingTrack,
    Track? incomingTrack,
    bool isContinuousAlbum = false,
  }) {
    final outId = outgoing?.trackId ?? outgoingTrack?.id ?? 'outgoing';
    final inId = incoming?.trackId ?? incomingTrack?.id ?? 'incoming';
    final outDuration = outgoing?.durationMs ?? outgoingTrack?.durationMs ?? 0;
    final inDuration = incoming?.durationMs ?? incomingTrack?.durationMs ?? 0;

    final continuous = isContinuousAlbum ||
        _isSameContinuousAlbum(outgoingTrack, incomingTrack);

    final outEndMs = outgoing?.outroSilenceStartMs ?? outDuration;
    final inStartMs = incoming?.introAudioStartMs ?? 0;

    if (continuous) {
      return TransitionPlan(
        strategy: AutoMixStrategy.gaplessCut,
        outgoingTrackId: outId,
        incomingTrackId: inId,
        mixOutStartMs: outEndMs,
        mixInStartMs: inStartMs,
        transitionDurationMs: 0,
        outgoingTargetRate: 1.0,
        incomingInitialRate: 1.0,
        incomingFinalRate: 1.0,
        rateRestoreDurationMs: 0,
        reason: 'Álbum continuo detectado: corte gapless sin solapamiento.',
      );
    }

    if (outgoing == null ||
        incoming == null ||
        outDuration <= 0 ||
        inDuration <= 0) {
      final dur = _clampMixDuration(
        config.defaultCrossfadeMs,
        outEndMs,
        inDuration - inStartMs,
      );
      return TransitionPlan(
        strategy: AutoMixStrategy.smoothCrossfade,
        outgoingTrackId: outId,
        incomingTrackId: inId,
        mixOutStartMs: math.max(0, outEndMs - dur),
        mixInStartMs: inStartMs,
        transitionDurationMs: dur,
        outgoingTargetRate: 1.0,
        incomingInitialRate: 1.0,
        incomingFinalRate: 1.0,
        rateRestoreDurationMs: 0,
        reason: 'Sin análisis completo: fallback a crossfade suave equal-power.',
      );
    }

    // Evaluate harmonic compatibility if both keys are confident.
    HarmonicMatch? harmonic;
    final outKey = outgoing.musicalKey;
    final inKey = incoming.musicalKey;
    if (outKey != null &&
        inKey != null &&
        outKey.confidence >= config.minKeyConfidence &&
        inKey.confidence >= config.minKeyConfidence) {
      harmonic = HarmonicMatcher.evaluate(outKey, inKey);
    }

    // Check if beat-matching with pitch-preserving time-stretching is viable.
    final outGrid = outgoing.beatGrid;
    final inGrid = incoming.beatGrid;
    if (outGrid != null &&
        inGrid != null &&
        outGrid.confidence >= config.minBpmConfidence &&
        inGrid.confidence >= config.minBpmConfidence &&
        outGrid.bpm > 0 &&
        inGrid.bpm > 0) {
      final matched = _matchTempo(outGrid.bpm, inGrid.bpm);
      if (matched != null) {
        // Choose bar-aligned mix duration: longer for harmonic matches, shorter for clashes.
        final desiredBars =
            (harmonic != null && !harmonic.isCompatible) ? 2 : 4;
        final barMs = (60000.0 / matched.targetBpm) * outGrid.beatsPerBar;
        final rawMixMs = (barMs * desiredBars).round();
        final mixDurationMs = _clampMixDuration(
          rawMixMs,
          outEndMs - outgoing.introAudioStartMs,
          inDuration - inStartMs,
        );

        // Align mix-out to a phrase/downbeat near the trimmed outro.
        final idealOutStart = _pickPhraseOutStartMs(
          outgoing,
          desiredStartMs: math.max(outgoing.introAudioStartMs, outEndMs - mixDurationMs),
        );
        final alignedOutStart = outGrid
            .nearestDownbeatMs(idealOutStart)
            .clamp(
              outgoing.introAudioStartMs,
              math.max(outgoing.introAudioStartMs, outEndMs - 500),
            )
            .toInt();

        // Align mix-in to the first non-silent downbeat of the incoming track.
        final alignedInStart = inGrid
            .nearestDownbeatMs(inStartMs)
            .clamp(inStartMs, math.max(inStartMs, inDuration - mixDurationMs))
            .toInt();

        final actualMixDuration = math.min(
          mixDurationMs,
          math.min(
            math.max(500, outEndMs - alignedOutStart),
            math.max(500, inDuration - alignedInStart),
          ),
        );

        final isHarmonic = harmonic != null && harmonic.isCompatible;
        return TransitionPlan(
          strategy: isHarmonic
              ? AutoMixStrategy.beatMatchedHarmonic
              : AutoMixStrategy.beatMatched,
          outgoingTrackId: outId,
          incomingTrackId: inId,
          mixOutStartMs: alignedOutStart,
          mixInStartMs: alignedInStart,
          transitionDurationMs: actualMixDuration,
          outgoingTargetRate: 1.0,
          incomingInitialRate: matched.incomingRate,
          incomingFinalRate: 1.0,
          rateRestoreDurationMs: config.rateRestoreDurationMs,
          harmonicMatch: harmonic,
          effectiveBpm: matched.targetBpm,
          reason: isHarmonic
              ? 'AutoMix armónico (${outGrid.bpm} -> ${inGrid.bpm} BPM, ${harmonic.description}).'
              : 'AutoMix por beat-matching (${outGrid.bpm} -> ${inGrid.bpm} BPM, rate ${matched.incomingRate.toStringAsFixed(3)}x).',
        );
      }
    }

    // Phrase-aligned fallback when BPMs are too far apart or unconfident.
    final phraseOutStart = _pickPhraseOutStartMs(
      outgoing,
      desiredStartMs: math.max(
        outgoing.introAudioStartMs,
        outEndMs - config.defaultCrossfadeMs,
      ),
    );
    final hasPhrases = outgoing.phrases.isNotEmpty ||
        outgoing.introAudioStartMs > 0 ||
        outEndMs < outDuration;

    final dur = _clampMixDuration(
      (harmonic != null && !harmonic.isCompatible)
          ? math.min(config.defaultCrossfadeMs, 4500)
          : config.defaultCrossfadeMs,
      math.max(500, outEndMs - phraseOutStart),
      math.max(500, inDuration - inStartMs),
    );

    return TransitionPlan(
      strategy: hasPhrases
          ? AutoMixStrategy.phraseAligned
          : AutoMixStrategy.smoothCrossfade,
      outgoingTrackId: outId,
      incomingTrackId: inId,
      mixOutStartMs: math.max(outgoing.introAudioStartMs, outEndMs - dur),
      mixInStartMs: inStartMs,
      transitionDurationMs: dur,
      outgoingTargetRate: 1.0,
      incomingInitialRate: 1.0,
      incomingFinalRate: 1.0,
      rateRestoreDurationMs: 0,
      harmonicMatch: harmonic,
      reason: hasPhrases
          ? 'Transición alineada a frase y recorte de silencios.'
          : 'Fallback a crossfade suave equal-power.',
    );
  }

  ({double targetBpm, double incomingRate})? _matchTempo(
    double outBpm,
    double inBpm,
  ) {
    // Check direct, half-time (0.5x), and double-time (2.0x) equivalents.
    final candidates = [inBpm, inBpm * 2.0, inBpm * 0.5];
    double? bestCandidate;
    var bestDiff = double.infinity;
    for (final c in candidates) {
      final relDiff = (outBpm - c).abs() / c;
      if (relDiff < bestDiff) {
        bestDiff = relDiff;
        bestCandidate = c;
      }
    }
    if (bestCandidate == null || bestDiff > config.maxStretchPercent) {
      return null;
    }
    final rate = (outBpm / bestCandidate).clamp(
      1.0 - config.maxStretchPercent,
      1.0 + config.maxStretchPercent,
    );
    return (targetBpm: outBpm, incomingRate: rate);
  }

  int _pickPhraseOutStartMs(
    TrackAudioAnalysis analysis, {
    required int desiredStartMs,
  }) {
    if (analysis.phrases.isEmpty) return desiredStartMs;
    var best = desiredStartMs;
    var bestDist = 4000; // Only snap to phrase boundaries within 4s of desired.
    for (final seg in analysis.phrases) {
      if (seg.isSilence) continue;
      final d = (seg.startMs - desiredStartMs).abs();
      if (d < bestDist) {
        bestDist = d;
        best = seg.startMs;
      }
    }
    return best;
  }

  int _clampMixDuration(int desiredMs, int availOutMs, int availInMs) {
    final maxAvail = math.min(availOutMs, availInMs);
    if (maxAvail <= 0) return 0;
    final upper = math.min(config.maxMixDurationMs, maxAvail);
    final lower = math.min(config.minMixDurationMs, upper);
    return desiredMs.clamp(lower, upper);
  }

  static bool _isSameContinuousAlbum(Track? a, Track? b) {
    if (a == null || b == null) return false;
    final albumA = a.album.trim().toLowerCase();
    final albumB = b.album.trim().toLowerCase();
    if (albumA.isEmpty || albumA != albumB) return false;
    final artistA = a.artists.trim().toLowerCase();
    final artistB = b.artists.trim().toLowerCase();
    return artistA.isNotEmpty && artistA == artistB;
  }
}

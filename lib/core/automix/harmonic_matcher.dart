library;

import 'dart:math' as math;

import 'automix_models.dart';

class HarmonicMatcher {
  const HarmonicMatcher._();

  static HarmonicMatch evaluate(MusicalKey a, MusicalKey b) {
    final numA = a.camelotNumber;
    final numB = b.camelotNumber;
    final letA = a.camelotLetter;
    final letB = b.camelotLetter;

    final diff = ((numB - numA) % 12 + 12) % 12;
    final circularDist = math.min(diff, 12 - diff);

    if (numA == numB && letA == letB) {
      return HarmonicMatch(
        compatibility: HarmonicCompatibility.perfect,
        score: 1.0,
        description: 'Coincidencia armónica perfecta (${a.camelotCode} -> ${b.camelotCode})',
      );
    }

    if (numA == numB && letA != letB) {
      return HarmonicMatch(
        compatibility: HarmonicCompatibility.relative,
        score: 0.90,
        description: 'Relativo mayor/menor (${a.camelotCode} -> ${b.camelotCode})',
      );
    }

    if (circularDist == 1 && letA == letB) {
      return HarmonicMatch(
        compatibility: HarmonicCompatibility.adjacentFifth,
        score: 0.85,
        description: 'Quinta adyacente en rueda Camelot (${a.camelotCode} -> ${b.camelotCode})',
      );
    }

    if ((diff == 2 || diff == 7) && letA == letB) {
      return HarmonicMatch(
        compatibility: HarmonicCompatibility.energyBoost,
        score: 0.72,
        description: 'Cambio de energía armónico (${a.camelotCode} -> ${b.camelotCode})',
      );
    }

    if (circularDist == 1 && letA != letB) {
      return HarmonicMatch(
        compatibility: HarmonicCompatibility.energyBoost,
        score: 0.65,
        description: 'Transición diagonal compatible (${a.camelotCode} -> ${b.camelotCode})',
      );
    }

    return HarmonicMatch(
      compatibility: HarmonicCompatibility.clash,
      score: 0.25,
      description: 'Choque tonal (${a.camelotCode} -> ${b.camelotCode})',
    );
  }
}

class MusicalKeyDetector {
  const MusicalKeyDetector._();

  // Krumhansl-Schmuckler key profiles (C-aligned).
  static const List<double> _majorProfile = [
    6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88,
  ];
  static const List<double> _minorProfile = [
    6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17,
  ];

  /// Detects the musical key from mono PCM samples in [-1.0, 1.0].
  static MusicalKey? detectFromPcm(
    List<double> samples, {
    required int sampleRate,
  }) {
    if (samples.length < sampleRate ~/ 2 || sampleRate <= 0) return null;

    final chroma = computeChromagram(samples, sampleRate: sampleRate);
    var totalEnergy = 0.0;
    for (final v in chroma) {
      totalEnergy += v;
    }
    if (totalEnergy <= 1e-9) return null;

    var bestPitch = 0;
    var bestMode = MusicalMode.major;
    var bestCorr = -double.infinity;
    var secondCorr = -double.infinity;

    for (var root = 0; root < 12; root++) {
      final majCorr = _pearsonCorrelation(chroma, _majorProfile, root);
      if (majCorr > bestCorr) {
        secondCorr = bestCorr;
        bestCorr = majCorr;
        bestPitch = root;
        bestMode = MusicalMode.major;
      } else if (majCorr > secondCorr) {
        secondCorr = majCorr;
      }

      final minCorr = _pearsonCorrelation(chroma, _minorProfile, root);
      if (minCorr > bestCorr) {
        secondCorr = bestCorr;
        bestCorr = minCorr;
        bestPitch = root;
        bestMode = MusicalMode.minor;
      } else if (minCorr > secondCorr) {
        secondCorr = minCorr;
      }
    }

    final margin = (bestCorr - secondCorr).clamp(0.0, 1.0);
    final baseConf = ((bestCorr + 1.0) * 0.5).clamp(0.0, 1.0);
    final confidence = (baseConf * 0.65 + (margin * 2.5).clamp(0.0, 1.0) * 0.35)
        .clamp(0.0, 1.0);

    return MusicalKey(
      pitchClass: bestPitch,
      mode: bestMode,
      confidence: confidence,
    );
  }

  /// Computes a 12-bin L2-normalized chromagram using Goertzel filters
  /// across octaves 2..6 (MIDI notes 36..95).
  static List<double> computeChromagram(
    List<double> samples, {
    required int sampleRate,
  }) {
    final chroma = List<double>.filled(12, 0.0);
    // Analyze up to ~12 seconds evenly spaced or from the start to stay fast.
    final windowSize = math.min(samples.length, 4096);
    if (windowSize < 256) return chroma;

    final maxWindows = 12;
    final step = samples.length <= windowSize
        ? windowSize
        : math.max(windowSize, (samples.length - windowSize) ~/ maxWindows);

    // Precompute Hann window.
    final hann = List<double>.generate(
      windowSize,
      (i) => 0.5 * (1.0 - math.cos(2.0 * math.pi * i / (windowSize - 1))),
    );

    final windowed = List<double>.filled(windowSize, 0.0);
    for (var start = 0; start + windowSize <= samples.length; start += step) {
      for (var i = 0; i < windowSize; i++) {
        windowed[i] = samples[start + i] * hann[i];
      }
      for (var midi = 36; midi <= 95; midi++) {
        final freq = 440.0 * math.pow(2.0, (midi - 69) / 12.0);
        if (freq >= sampleRate * 0.45) continue;
        final power = _goertzelPower(windowed, freq, sampleRate);
        chroma[midi % 12] += power;
      }
    }

    var normSq = 0.0;
    for (final v in chroma) {
      normSq += v * v;
    }
    if (normSq > 1e-12) {
      final invNorm = 1.0 / math.sqrt(normSq);
      for (var i = 0; i < 12; i++) {
        chroma[i] *= invNorm;
      }
    }
    return chroma;
  }

  static double _goertzelPower(
    List<double> frame,
    double targetFreq,
    int sampleRate,
  ) {
    final k = (0.5 + (frame.length * targetFreq) / sampleRate).floor();
    final omega = (2.0 * math.pi * k) / frame.length;
    final coeff = 2.0 * math.cos(omega);
    var s1 = 0.0;
    var s2 = 0.0;
    for (var i = 0; i < frame.length; i++) {
      final s0 = frame[i] + coeff * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    final power = s1 * s1 + s2 * s2 - coeff * s1 * s2;
    return power > 0 ? power : 0.0;
  }

  static double _pearsonCorrelation(
    List<double> chroma,
    List<double> profile,
    int rootShift,
  ) {
    var meanX = 0.0;
    var meanY = 0.0;
    for (var i = 0; i < 12; i++) {
      meanX += chroma[(i + rootShift) % 12];
      meanY += profile[i];
    }
    meanX /= 12.0;
    meanY /= 12.0;

    var num = 0.0;
    var denX = 0.0;
    var denY = 0.0;
    for (var i = 0; i < 12; i++) {
      final dx = chroma[(i + rootShift) % 12] - meanX;
      final dy = profile[i] - meanY;
      num += dx * dy;
      denX += dx * dx;
      denY += dy * dy;
    }
    final den = math.sqrt(denX * denY);
    return den > 1e-12 ? num / den : 0.0;
  }
}

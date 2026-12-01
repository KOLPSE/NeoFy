library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'automix_models.dart';
import 'harmonic_matcher.dart';

class AudioAnalyzer {
  const AudioAnalyzer._();

  static const int _hopMs = 20;
  static const int _windowMs = 40;
  static const double _minBpm = 60.0;
  static const double _maxBpm = 180.0;
  // -45 dBFS in linear amplitude (~0.00562).
  static const double _silenceThresholdLinear = 0.00562341325;

  /// Analyzes mono PCM samples in [-1.0, 1.0] and extracts BPM/beat-grid,
  /// musical key, intro/outro silence boundaries, and phrase segments.
  static TrackAudioAnalysis analyzePcm(
    List<double> samples, {
    required int sampleRate,
    String trackId = '',
    int? knownDurationMs,
  }) {
    final computedDurationMs = sampleRate > 0
        ? ((samples.length * 1000) / sampleRate).round()
        : 0;
    final durationMs = knownDurationMs ?? computedDurationMs;

    if (samples.isEmpty || sampleRate <= 0 || durationMs <= 0) {
      return TrackAudioAnalysis(trackId: trackId, durationMs: durationMs);
    }

    final hopSamples = math.max(1, (sampleRate * _hopMs) ~/ 1000);
    final winSamples = math.max(hopSamples, (sampleRate * _windowMs) ~/ 1000);
    final rms = _computeRmsEnvelope(samples, hopSamples, winSamples);

    final silenceBounds = _detectSilenceBounds(
      rms,
      hopMs: _hopMs,
      durationMs: durationMs,
    );

    final beatGrid = _detectBeatGrid(
      rms,
      hopMs: _hopMs,
      durationMs: durationMs,
      introStartMs: silenceBounds.introStartMs,
      outroSilenceStartMs: silenceBounds.outroSilenceStartMs,
    );

    // Use active audio slice for key detection so leading/trailing silence
    // does not dilute the chromagram.
    final startSample = ((silenceBounds.introStartMs * sampleRate) ~/ 1000)
        .clamp(0, samples.length);
    final endSample = ((silenceBounds.outroSilenceStartMs * sampleRate) ~/ 1000)
        .clamp(startSample, samples.length);
    final activeSlice = endSample - startSample >= sampleRate ~/ 2
        ? samples.sublist(startSample, endSample)
        : samples;

    final musicalKey = MusicalKeyDetector.detectFromPcm(
      activeSlice,
      sampleRate: sampleRate,
    );

    final phrases = _detectPhrases(
      rms,
      hopMs: _hopMs,
      durationMs: durationMs,
      beatGrid: beatGrid,
    );

    return TrackAudioAnalysis(
      trackId: trackId,
      durationMs: durationMs,
      beatGrid: beatGrid,
      musicalKey: musicalKey,
      introAudioStartMs: silenceBounds.introStartMs,
      outroSilenceStartMs: silenceBounds.outroSilenceStartMs,
      phrases: phrases,
      energyProfile: rms,
    );
  }

  static List<double> _computeRmsEnvelope(
    List<double> samples,
    int hopSamples,
    int winSamples,
  ) {
    if (samples.length < winSamples) {
      var sumSq = 0.0;
      for (final s in samples) {
        sumSq += s * s;
      }
      return [math.sqrt(sumSq / samples.length)];
    }

    final count = ((samples.length - winSamples) ~/ hopSamples) + 1;
    final rms = List<double>.filled(count, 0.0);
    for (var f = 0; f < count; f++) {
      final offset = f * hopSamples;
      var sumSq = 0.0;
      for (var i = 0; i < winSamples; i++) {
        final s = samples[offset + i];
        sumSq += s * s;
      }
      rms[f] = math.sqrt(sumSq / winSamples);
    }
    return rms;
  }

  static ({int introStartMs, int outroSilenceStartMs}) _detectSilenceBounds(
    List<double> rms, {
    required int hopMs,
    required int durationMs,
  }) {
    if (rms.isEmpty) {
      return (introStartMs: 0, outroSilenceStartMs: durationMs);
    }

    var peak = 0.0;
    for (final v in rms) {
      if (v > peak) peak = v;
    }
    if (peak <= 1e-7) {
      return (introStartMs: 0, outroSilenceStartMs: durationMs);
    }

    // Use the higher of absolute -45 dBFS or -38 dB below peak so very quiet
    // noise floors are still trimmed cleanly.
    final threshold = math.max(_silenceThresholdLinear, peak * 0.0125);

    var firstActive = 0;
    for (var i = 0; i < rms.length; i++) {
      if (rms[i] >= threshold) {
        firstActive = i;
        break;
      }
    }

    var lastActive = rms.length - 1;
    for (var i = rms.length - 1; i >= firstActive; i--) {
      if (rms[i] >= threshold) {
        lastActive = i;
        break;
      }
    }

    final introStartMs = (firstActive * hopMs).clamp(0, durationMs);
    final outroSilenceStartMs = ((lastActive + 1) * hopMs).clamp(
      introStartMs,
      durationMs,
    );

    return (
      introStartMs: introStartMs,
      outroSilenceStartMs: outroSilenceStartMs,
    );
  }

  static BeatGrid? _detectBeatGrid(
    List<double> rms, {
    required int hopMs,
    required int durationMs,
    required int introStartMs,
    required int outroSilenceStartMs,
  }) {
    if (rms.length < 40) return null;

    // 1. Onset strength envelope (positive half-wave rectified energy flux).
    final onset = List<double>.filled(rms.length, 0.0);
    for (var i = 1; i < rms.length; i++) {
      final diff = rms[i] - rms[i - 1];
      if (diff > 0) onset[i] = diff;
    }

    // Local mean subtraction (5-frame neighborhood) to sharpen transients.
    final flux = List<double>.filled(onset.length, 0.0);
    var totalFlux = 0.0;
    for (var i = 0; i < onset.length; i++) {
      final lo = math.max(0, i - 2);
      final hi = math.min(onset.length - 1, i + 2);
      var localSum = 0.0;
      for (var j = lo; j <= hi; j++) {
        localSum += onset[j];
      }
      final localMean = localSum / (hi - lo + 1);
      final v = math.max(0.0, onset[i] - localMean * 0.85);
      flux[i] = v;
      totalFlux += v;
    }
    if (totalFlux <= 1e-8) return null;

    // 2. Autocorrelation over BPM range [60, 180].
    final minLag = (60000.0 / (_maxBpm * hopMs)).floor();
    final maxLag = (60000.0 / (_minBpm * hopMs)).ceil();
    if (maxLag >= flux.length ~/ 2) return null;

    final scores = <int, double>{};
    var bestLag = minLag;
    var bestScore = -1.0;
    var meanScore = 0.0;
    var count = 0;

    for (var lag = minLag; lag <= maxLag; lag++) {
      var sum = 0.0;
      final limit = flux.length - lag;
      for (var i = 0; i < limit; i++) {
        sum += flux[i] * flux[i + lag];
      }
      final normalized = limit > 0 ? sum / limit : 0.0;
      // Mild preference for the 85..155 BPM DJ sweet spot to reduce octave errors.
      final bpm = 60000.0 / (lag * hopMs);
      final prior = (bpm >= 85.0 && bpm <= 155.0) ? 1.12 : 1.0;
      final weighted = normalized * prior;

      scores[lag] = weighted;
      meanScore += weighted;
      count++;

      if (weighted > bestScore) {
        bestScore = weighted;
        bestLag = lag;
      }
    }

    if (count == 0 || bestScore <= 0) return null;
    meanScore /= count;

    // Parabolic interpolation around bestLag for sub-frame BPM precision.
    var refinedLag = bestLag.toDouble();
    final sPrev = scores[bestLag - 1];
    final sNext = scores[bestLag + 1];
    if (sPrev != null && sNext != null) {
      final denom = sPrev - 2.0 * bestScore + sNext;
      if (denom.abs() > 1e-12) {
        final delta = (0.5 * (sPrev - sNext) / denom).clamp(-0.5, 0.5);
        refinedLag += delta;
      }
    }

    final bpm = (60000.0 / (refinedLag * hopMs)).clamp(_minBpm, _maxBpm);
    final beatIntervalMs = 60000.0 / bpm;

    // Confidence based on peak-to-mean autocorrelation ratio.
    final ratio = meanScore > 1e-12 ? bestScore / meanScore : 1.0;
    final confidence = ((ratio - 1.0) / 3.5).clamp(0.0, 1.0);

    // 3. Phase alignment (firstBeatMs) via comb-filter energy on flux.
    final stepMs = hopMs;
    var bestPhaseMs = introStartMs;
    var bestPhaseEnergy = -1.0;
    final searchLimitMs = beatIntervalMs.round();
    for (var phase = 0; phase < searchLimitMs; phase += stepMs) {
      var energy = 0.0;
      var t = introStartMs + phase.toDouble();
      while (t < outroSilenceStartMs) {
        final idx = (t / hopMs).round().clamp(0, flux.length - 1);
        energy += flux[idx];
        t += beatIntervalMs;
      }
      if (energy > bestPhaseEnergy) {
        bestPhaseEnergy = energy;
        bestPhaseMs = introStartMs + phase;
      }
    }

    // Generate beat grid positions.
    final beatPositions = <int>[];
    var t = bestPhaseMs.toDouble();
    while (t < durationMs) {
      beatPositions.add(t.round());
      t += beatIntervalMs;
    }

    // 4. Downbeat estimation (4/4 bar): pick bar offset 0..3 with highest
    // average RMS + onset accent.
    const beatsPerBar = 4;
    var bestBarOffset = 0;
    var bestBarEnergy = -1.0;
    for (var offset = 0; offset < beatsPerBar; offset++) {
      var barEnergy = 0.0;
      var hits = 0;
      for (var i = offset; i < beatPositions.length; i += beatsPerBar) {
        final idx = (beatPositions[i] / hopMs).round().clamp(0, rms.length - 1);
        barEnergy += rms[idx] + flux[idx] * 2.0;
        hits++;
      }
      final avg = hits > 0 ? barEnergy / hits : 0.0;
      if (avg > bestBarEnergy) {
        bestBarEnergy = avg;
        bestBarOffset = offset;
      }
    }

    final downbeatPositions = <int>[];
    for (var i = bestBarOffset; i < beatPositions.length; i += beatsPerBar) {
      downbeatPositions.add(beatPositions[i]);
    }
    final downbeatMs = downbeatPositions.isNotEmpty
        ? downbeatPositions.first
        : bestPhaseMs;

    return BeatGrid(
      bpm: double.parse(bpm.toStringAsFixed(2)),
      confidence: confidence,
      firstBeatMs: bestPhaseMs,
      downbeatMs: downbeatMs,
      beatsPerBar: beatsPerBar,
      beatPositionsMs: beatPositions,
      downbeatPositionsMs: downbeatPositions,
    );
  }

  static List<PhraseSegment> _detectPhrases(
    List<double> rms, {
    required int hopMs,
    required int durationMs,
    BeatGrid? beatGrid,
  }) {
    if (rms.isEmpty || durationMs <= 0) return const [];

    // Window size: 1 bar if beatGrid is reliable, otherwise ~2000ms.
    final windowMs = (beatGrid != null && beatGrid.confidence >= 0.25)
        ? beatGrid.barIntervalMs.round().clamp(1200, 4000)
        : 2000;
    final framesPerWin = math.max(1, windowMs ~/ hopMs);

    final winEnergies = <double>[];
    for (var i = 0; i < rms.length; i += framesPerWin) {
      final end = math.min(rms.length, i + framesPerWin);
      var sum = 0.0;
      for (var j = i; j < end; j++) {
        sum += rms[j];
      }
      winEnergies.add(sum / (end - i));
    }
    if (winEnergies.isEmpty) return const [];

    var peak = 0.0;
    for (final e in winEnergies) {
      if (e > peak) peak = e;
    }
    final silenceFloor = math.max(_silenceThresholdLinear, peak * 0.015);

    // Group adjacent windows into phrases when relative energy shifts > 35%
    // or silence state changes.
    final segments = <PhraseSegment>[];
    var segStartWin = 0;
    var segEnergySum = winEnergies[0];
    var segIsSilence = winEnergies[0] < silenceFloor;

    for (var w = 1; w < winEnergies.length; w++) {
      final cur = winEnergies[w];
      final curSilence = cur < silenceFloor;
      final avgPrev = segEnergySum / (w - segStartWin);
      final relDiff = avgPrev > 1e-6 ? (cur - avgPrev).abs() / avgPrev : 0.0;

      final boundary =
          curSilence != segIsSilence ||
          (!curSilence && relDiff > 0.35 && (w - segStartWin) >= 2);

      if (boundary) {
        final startMs = (segStartWin * windowMs).clamp(0, durationMs);
        final endMs = (w * windowMs).clamp(startMs, durationMs);
        segments.add(
          PhraseSegment(
            startMs: startMs,
            endMs: endMs,
            energy: avgPrev,
            isSilence: segIsSilence,
          ),
        );
        segStartWin = w;
        segEnergySum = cur;
        segIsSilence = curSilence;
      } else {
        segEnergySum += cur;
      }
    }

    final lastStartMs = (segStartWin * windowMs).clamp(0, durationMs);
    final lastAvg = segEnergySum / (winEnergies.length - segStartWin);
    segments.add(
      PhraseSegment(
        startMs: lastStartMs,
        endMs: durationMs,
        energy: lastAvg,
        isSilence: segIsSilence,
      ),
    );

    return segments;
  }

  /// Analiza una ventana al principio o al final de la pista fuera del isolate de UI.
  static Future<TrackAudioAnalysis?> analyzeMedia(
    String pathOrUrl, {
    required String trackId,
    Duration? trackEnd,
  }) async {
    final ffmpeg = _findFfmpeg();
    if (ffmpeg == null) return null;
    final executable = ffmpeg.path;
    final endMs = trackEnd?.inMilliseconds;
    const windowMs = 26000;
    const sampleRate = 11025;
    final offset = math.max(0, (endMs ?? 0) - windowMs);

    return Isolate.run(() async {
      try {
        final proc = await Process.start(executable, [
          '-nostdin',
          '-v',
          'error',
          if (offset > 0) ...['-ss', (offset / 1000).toStringAsFixed(3)],
          '-i',
          pathOrUrl,
          '-t',
          (windowMs / 1000).toStringAsFixed(3),
          '-vn',
          '-ac',
          '1',
          '-ar',
          '$sampleRate',
          '-f',
          'f32le',
          'pipe:1',
        ]);
        final read = proc.stdout.fold(BytesBuilder(copy: false), (bytes, data) {
          bytes.add(data);
          return bytes;
        });
        final result =
            await Future.wait<Object?>([
              proc.exitCode,
              read,
              proc.stderr.drain<void>(),
            ]).timeout(
              const Duration(seconds: 10),
              onTimeout: () {
                proc.kill();
                throw const ProcessException(
                  'ffmpeg',
                  [],
                  'Tiempo de análisis agotado.',
                );
              },
            );
        final bytes = (result[1] as BytesBuilder).takeBytes();
        if (result[0] != 0 || bytes.length < sampleRate * 4 * 3) return null;
        final data = ByteData.sublistView(bytes);
        final samples = Float64List(data.lengthInBytes ~/ 4);
        for (var i = 0; i < samples.length; i++) {
          samples[i] = data.getFloat32(i * 4, Endian.little);
        }
        final local = analyzePcm(
          samples,
          sampleRate: sampleRate,
          trackId: trackId,
        );
        if (endMs != null && (offset + local.durationMs - endMs).abs() > 900) {
          return null;
        }
        if (offset == 0) return local;
        final grid = local.beatGrid;
        return TrackAudioAnalysis(
          trackId: local.trackId,
          durationMs: endMs!,
          beatGrid: grid == null
              ? null
              : BeatGrid(
                  bpm: grid.bpm,
                  confidence: grid.confidence,
                  firstBeatMs: offset + grid.firstBeatMs,
                  downbeatMs: offset + grid.downbeatMs,
                  beatsPerBar: grid.beatsPerBar,
                  beatPositionsMs: [
                    for (final ms in grid.beatPositionsMs) offset + ms,
                  ],
                  downbeatPositionsMs: [
                    for (final ms in grid.downbeatPositionsMs) offset + ms,
                  ],
                ),
          musicalKey: local.musicalKey,
          introAudioStartMs: offset + local.introAudioStartMs,
          outroSilenceStartMs: math.min(
            endMs,
            offset + local.outroSilenceStartMs,
          ),
          phrases: [
            for (final phrase in local.phrases)
              PhraseSegment(
                startMs: offset + phrase.startMs,
                endMs: offset + phrase.endMs,
                energy: phrase.energy,
                isSilence: phrase.isSilence,
              ),
          ],
          energyProfile: local.energyProfile,
        );
      } on Exception {
        return null;
      }
    });
  }

  static File? _findFfmpeg() {
    final name = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final besideExe = File(
      p.join(p.dirname(Platform.resolvedExecutable), name),
    );
    if (besideExe.existsSync()) return besideExe;
    final pathEnv = Platform.environment['PATH'];
    if (pathEnv == null) return null;
    for (final dir in pathEnv.split(Platform.isWindows ? ';' : ':')) {
      if (dir.trim().isEmpty) continue;
      try {
        final f = File(p.join(dir, name));
        if (f.existsSync()) return f;
      } catch (_) {}
    }
    return null;
  }
}

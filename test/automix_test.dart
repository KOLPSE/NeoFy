import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/automix/audio_analyzer.dart';
import 'package:neofy/core/automix/automix_controller.dart';
import 'package:neofy/core/automix/automix_engine.dart';
import 'package:neofy/core/automix/automix_models.dart';
import 'package:neofy/core/automix/harmonic_matcher.dart';
import 'package:neofy/core/models.dart';

/// Generates synthetic mono PCM with a 4/4 rhythmic pulse at [bpm]
/// and optional leading/trailing silence.
List<double> _generateRhythmicPcm({
  required double bpm,
  int sampleRate = 8000,
  double durationSec = 16.0,
  double leadingSilenceSec = 0.0,
  double trailingSilenceSec = 0.0,
  List<double> chordFreqsHz = const [220.0, 261.63, 329.63], // A minor (A3, C4, E4)
}) {
  final totalSamples = (durationSec * sampleRate).round();
  final samples = List<double>.filled(totalSamples, 0.0);
  final leadSamples = (leadingSilenceSec * sampleRate).round();
  final activeEnd = totalSamples - (trailingSilenceSec * sampleRate).round();
  final beatSamples = (60.0 / bpm) * sampleRate;

  for (var i = leadSamples; i < activeEnd; i++) {
    final t = (i - leadSamples) / sampleRate;
    final beatPos = (i - leadSamples) % beatSamples;
    final beatIdx = ((i - leadSamples) / beatSamples).floor();
    final isDownbeat = beatIdx % 4 == 0;

    // Sharp transient kick/percussion envelope at each beat (stronger on downbeat).
    final env = beatPos < sampleRate * 0.08
        ? (isDownbeat ? 0.95 : 0.65) *
            math.exp(-beatPos / (sampleRate * 0.025))
        : 0.12;

    var harmonic = 0.0;
    for (final f in chordFreqsHz) {
      harmonic += math.sin(2.0 * math.pi * f * t);
    }
    harmonic /= chordFreqsHz.length;

    samples[i] = (env * math.sin(2.0 * math.pi * 80.0 * t) + 0.35 * harmonic)
        .clamp(-1.0, 1.0);
  }
  return samples;
}

class _FakeDeck implements AutoMixDeck {
  double volume = 100.0;
  double rate = 1.0;
  bool lastPreservePitch = false;
  Duration seekedTo = Duration.zero;
  bool playing = false;
  int playCount = 0;
  int pauseCount = 0;
  final List<double> volumeHistory = [];

  @override
  Duration get position => seekedTo;

  @override
  Duration get duration => const Duration(minutes: 3);

  @override
  Future<void> pause() async {
    playing = false;
    pauseCount++;
  }

  @override
  Future<void> play() async {
    playing = true;
    playCount++;
  }

  @override
  Future<void> seek(Duration position) async {
    seekedTo = position;
  }

  @override
  Future<void> setRate(double rate, {bool preservePitch = true}) async {
    this.rate = rate;
    lastPreservePitch = preservePitch;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    volumeHistory.add(volume);
  }
}

Track _track(String id, {String album = 'Album A', String artists = 'Artist 1'}) {
  return Track(
    id: id,
    uri: 'spotify:track:$id',
    name: 'Track $id',
    artists: artists,
    album: album,
    artSmall: null,
    artMedium: null,
    durationMs: 180000,
    isLocal: false,
  );
}

void main() {
  group('AudioAnalyzer - BPM, silencios y clave', () {
    test('detecta BPM de 120 BPM con precisión y recorta silencios', () {
      final pcm = _generateRhythmicPcm(
        bpm: 120.0,
        durationSec: 18.0,
        leadingSilenceSec: 1.5,
        trailingSilenceSec: 2.0,
      );

      final analysis = AudioAnalyzer.analyzePcm(
        pcm,
        sampleRate: 8000,
        trackId: 't1',
      );

      expect(analysis.beatGrid, isNotNull);
      expect(analysis.beatGrid!.bpm, closeTo(120.0, 2.5));
      expect(analysis.beatGrid!.confidence, greaterThan(0.25));
      expect(analysis.introAudioStartMs, inInclusiveRange(1400, 1600));
      expect(analysis.outroSilenceStartMs, inInclusiveRange(15800, 16200));
      expect(analysis.phrases, isNotEmpty);
    });

    test('detecta clave musical A menor (8A) en tríada de La menor', () {
      final pcm = _generateRhythmicPcm(
        bpm: 124.0,
        durationSec: 10.0,
        chordFreqsHz: const [220.0, 261.63, 329.63, 440.0], // A3, C4, E4, A4
      );

      final key = MusicalKeyDetector.detectFromPcm(pcm, sampleRate: 8000);
      expect(key, isNotNull);
      // A minor = pitchClass 9, mode minor, Camelot 8A (or relative C major 8B)
      expect(key!.camelotNumber, equals(8));
    });
  });

  group('HarmonicMatcher - Rueda Camelot', () {
    test('evalúa coincidencia perfecta, relativo, quinta y choque tonal', () {
      const aMin = MusicalKey(pitchClass: 9, mode: MusicalMode.minor, confidence: 0.9); // 8A
      const cMaj = MusicalKey(pitchClass: 0, mode: MusicalMode.major, confidence: 0.9); // 8B
      const eMin = MusicalKey(pitchClass: 4, mode: MusicalMode.minor, confidence: 0.9); // 9A
      const fSharpMin = MusicalKey(pitchClass: 6, mode: MusicalMode.minor, confidence: 0.9); // 11A

      expect(HarmonicMatcher.evaluate(aMin, aMin).compatibility, HarmonicCompatibility.perfect);
      expect(HarmonicMatcher.evaluate(aMin, cMaj).compatibility, HarmonicCompatibility.relative);
      expect(HarmonicMatcher.evaluate(aMin, eMin).compatibility, HarmonicCompatibility.adjacentFifth);
      expect(HarmonicMatcher.evaluate(aMin, fSharpMin).compatibility, HarmonicCompatibility.clash);
    });
  });

  group('AutoMixEngine - Planificación de transiciones', () {
    const engine = AutoMixEngine();

    test('planifica beatMatchedHarmonic con time-stretching dentro del rango seguro', () {
      final outAnalysis = TrackAudioAnalysis(
        trackId: 'out',
        durationMs: 180000,
        introAudioStartMs: 200,
        outroSilenceStartMs: 178000,
        beatGrid: BeatGrid(
          bpm: 120.0,
          confidence: 0.85,
          firstBeatMs: 200,
          downbeatMs: 200,
          downbeatPositionsMs: [
            for (var t = 200; t < 178000; t += 2000) t,
          ],
        ),
        musicalKey: const MusicalKey(pitchClass: 9, mode: MusicalMode.minor, confidence: 0.8),
      );

      final inAnalysis = TrackAudioAnalysis(
        trackId: 'in',
        durationMs: 190000,
        introAudioStartMs: 500,
        outroSilenceStartMs: 188000,
        beatGrid: BeatGrid(
          bpm: 124.0,
          confidence: 0.85,
          firstBeatMs: 500,
          downbeatMs: 500,
          downbeatPositionsMs: [
            for (var t = 500; t < 188000; t += 1935) t,
          ],
        ),
        musicalKey: const MusicalKey(pitchClass: 4, mode: MusicalMode.minor, confidence: 0.8), // 9A
      );

      final plan = engine.planTransition(
        outgoing: outAnalysis,
        incoming: inAnalysis,
      );

      expect(plan.strategy, AutoMixStrategy.beatMatchedHarmonic);
      expect(plan.usesTimeStretch, isTrue);
      expect(plan.incomingInitialRate, closeTo(120.0 / 124.0, 0.002));
      expect(plan.incomingFinalRate, 1.0);
      expect(plan.mixInStartMs, greaterThanOrEqualTo(500));
      expect(plan.transitionDurationMs, greaterThanOrEqualTo(4000));
      expect(plan.harmonicMatch?.isCompatible, isTrue);
    });

    test('usa corte gapless en álbumes continuos', () {
      final outTrack = _track('1', album: 'Dark Side', artists: 'Pink Floyd');
      final inTrack = _track('2', album: 'Dark Side', artists: 'Pink Floyd');

      final plan = engine.planTransition(
        outgoing: const TrackAudioAnalysis(
          trackId: '1',
          durationMs: 180000,
          outroSilenceStartMs: 179500,
        ),
        incoming: const TrackAudioAnalysis(
          trackId: '2',
          durationMs: 180000,
          introAudioStartMs: 100,
        ),
        outgoingTrack: outTrack,
        incomingTrack: inTrack,
      );

      expect(plan.strategy, AutoMixStrategy.gaplessCut);
      expect(plan.transitionDurationMs, 0);
      expect(plan.mixOutStartMs, 179500);
      expect(plan.mixInStartMs, 100);
    });

    test('hace fallback a crossfade suave cuando falta análisis o BPM incompatible', () {
      final fallbackNoData = engine.planTransition(
        outgoing: null,
        incoming: null,
        outgoingTrack: _track('a', album: 'Album X'),
        incomingTrack: _track('b', album: 'Album Y'),
      );
      expect(fallbackNoData.strategy, AutoMixStrategy.smoothCrossfade);
      expect(fallbackNoData.transitionDurationMs, 6000);

      final outSlow = TrackAudioAnalysis(
        trackId: 's1',
        durationMs: 180000,
        beatGrid: const BeatGrid(bpm: 80.0, confidence: 0.9, firstBeatMs: 0, downbeatMs: 0),
      );
      final inFast = TrackAudioAnalysis(
        trackId: 's2',
        durationMs: 180000,
        beatGrid: const BeatGrid(bpm: 135.0, confidence: 0.9, firstBeatMs: 0, downbeatMs: 0),
      );

      final fallbackTempo = engine.planTransition(
        outgoing: outSlow,
        incoming: inFast,
      );
      expect(
        fallbackTempo.strategy,
        anyOf(AutoMixStrategy.phraseAligned, AutoMixStrategy.smoothCrossfade),
      );
      expect(fallbackTempo.usesTimeStretch, isFalse);
    });
  });

  group('AutoMixCurves y AutoMixController', () {
    test('curva equal-power mantiene energía constante (cos^2 + sin^2 = 1)', () {
      for (var i = 0; i <= 10; i++) {
        final t = i / 10.0;
        final outG = AutoMixCurves.equalPowerOut(t);
        final inG = AutoMixCurves.equalPowerIn(t);
        expect(outG * outG + inG * inG, closeTo(1.0, 1e-9));
      }
    });

    test('AutoMixController aplica time-stretch con pitch preservado y equal-power', () async {
      final controller = AutoMixController(
        tickInterval: const Duration(milliseconds: 15),
      );
      final outDeck = _FakeDeck();
      final inDeck = _FakeDeck();

      const plan = TransitionPlan(
        strategy: AutoMixStrategy.beatMatchedHarmonic,
        outgoingTrackId: '1',
        incomingTrackId: '2',
        mixOutStartMs: 170000,
        mixInStartMs: 400,
        transitionDurationMs: 120,
        outgoingTargetRate: 1.0,
        incomingInitialRate: 0.97,
        incomingFinalRate: 1.0,
        rateRestoreDurationMs: 60,
        reason: 'test',
      );

      await controller.executeTransition(
        plan: plan,
        outgoing: outDeck,
        incoming: inDeck,
        masterVolume: 80.0,
      );

      expect(inDeck.seekedTo, const Duration(milliseconds: 400));
      expect(inDeck.lastPreservePitch, isTrue);
      expect(inDeck.playCount, 1);
      expect(outDeck.pauseCount, 1);
      expect(outDeck.volume, 80.0);
      expect(inDeck.volume, 80.0);
      expect(inDeck.volumeHistory.first, 0.0);

      // Wait for rate restoration ramp to finish.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(inDeck.rate, closeTo(1.0, 0.02));
      controller.dispose();
    });
  });
}

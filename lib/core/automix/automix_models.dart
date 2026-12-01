library;

enum MusicalMode { major, minor }

class MusicalKey {
  const MusicalKey({
    required this.pitchClass,
    required this.mode,
    required this.confidence,
  });

  /// 0 = C, 1 = C#, 2 = D, ..., 11 = B.
  final int pitchClass;
  final MusicalMode mode;
  final double confidence;

  static const List<String> _noteNames = [
    'C',
    'C#',
    'D',
    'Eb',
    'E',
    'F',
    'F#',
    'G',
    'Ab',
    'A',
    'Bb',
    'B',
  ];

  // Camelot numbers indexed by pitchClass (0=C .. 11=B).
  // Major: C=8B, C#=3B, D=10B, Eb=5B, E=12B, F=7B, F#=2B, G=9B, Ab=4B, A=11B, Bb=6B, B=1B
  static const List<int> _majorCamelot = [8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1];
  // Minor: C=5A, C#=12A, D=7A, Eb=2A, E=9A, F=4A, F#=11A, G=6A, Ab=1A, A=8A, Bb=3A, B=10A
  static const List<int> _minorCamelot = [5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10];

  int get normalizedPitchClass => ((pitchClass % 12) + 12) % 12;

  int get camelotNumber => mode == MusicalMode.major
      ? _majorCamelot[normalizedPitchClass]
      : _minorCamelot[normalizedPitchClass];

  String get camelotLetter => mode == MusicalMode.major ? 'B' : 'A';

  String get camelotCode => '$camelotNumber$camelotLetter';

  String get name =>
      '${_noteNames[normalizedPitchClass]} ${mode == MusicalMode.major ? 'major' : 'minor'}';

  @override
  String toString() => '$name ($camelotCode, ${(confidence * 100).round()}%)';
}

enum HarmonicCompatibility {
  perfect,
  relative,
  adjacentFifth,
  energyBoost,
  clash,
}

class HarmonicMatch {
  const HarmonicMatch({
    required this.compatibility,
    required this.score,
    required this.description,
  });

  final HarmonicCompatibility compatibility;
  final double score;
  final String description;

  bool get isCompatible => compatibility != HarmonicCompatibility.clash;
}

class BeatGrid {
  const BeatGrid({
    required this.bpm,
    required this.confidence,
    required this.firstBeatMs,
    required this.downbeatMs,
    this.beatsPerBar = 4,
    this.beatPositionsMs = const [],
    this.downbeatPositionsMs = const [],
  });

  final double bpm;
  final double confidence;
  final int firstBeatMs;
  final int downbeatMs;
  final int beatsPerBar;
  final List<int> beatPositionsMs;
  final List<int> downbeatPositionsMs;

  double get beatIntervalMs => bpm > 0 ? 60000.0 / bpm : 0.0;
  double get barIntervalMs => beatIntervalMs * beatsPerBar;

  /// Returns the nearest downbeat (or beat if downbeats are empty) to [targetMs].
  int nearestDownbeatMs(int targetMs) {
    final candidates =
        downbeatPositionsMs.isNotEmpty ? downbeatPositionsMs : beatPositionsMs;
    if (candidates.isEmpty) return targetMs;
    var best = candidates.first;
    var bestDist = (best - targetMs).abs();
    for (final c in candidates) {
      final d = (c - targetMs).abs();
      if (d < bestDist) {
        best = c;
        bestDist = d;
      }
    }
    return best;
  }
}

class PhraseSegment {
  const PhraseSegment({
    required this.startMs,
    required this.endMs,
    required this.energy,
    this.isSilence = false,
  });

  final int startMs;
  final int endMs;
  final double energy;
  final bool isSilence;

  int get durationMs => endMs - startMs;
}

class TrackAudioAnalysis {
  const TrackAudioAnalysis({
    required this.trackId,
    required this.durationMs,
    this.beatGrid,
    this.musicalKey,
    this.introAudioStartMs = 0,
    int? outroSilenceStartMs,
    this.phrases = const [],
    this.energyProfile = const [],
  }) : outroSilenceStartMs = outroSilenceStartMs ?? durationMs;

  final String trackId;
  final int durationMs;
  final BeatGrid? beatGrid;
  final MusicalKey? musicalKey;
  final int introAudioStartMs;
  final int outroSilenceStartMs;
  final List<PhraseSegment> phrases;
  final List<double> energyProfile;

  int get trimmedDurationMs =>
      (outroSilenceStartMs - introAudioStartMs).clamp(0, durationMs);
}

enum AutoMixStrategy {
  beatMatchedHarmonic,
  beatMatched,
  phraseAligned,
  smoothCrossfade,
  gaplessCut,
}

class TransitionPlan {
  const TransitionPlan({
    required this.strategy,
    required this.outgoingTrackId,
    required this.incomingTrackId,
    required this.mixOutStartMs,
    required this.mixInStartMs,
    required this.transitionDurationMs,
    required this.outgoingTargetRate,
    required this.incomingInitialRate,
    required this.incomingFinalRate,
    required this.rateRestoreDurationMs,
    this.harmonicMatch,
    this.effectiveBpm,
    required this.reason,
  });

  final AutoMixStrategy strategy;
  final String outgoingTrackId;
  final String incomingTrackId;
  final int mixOutStartMs;
  final int mixInStartMs;
  final int transitionDurationMs;
  final double outgoingTargetRate;
  final double incomingInitialRate;
  final double incomingFinalRate;
  final int rateRestoreDurationMs;
  final HarmonicMatch? harmonicMatch;
  final double? effectiveBpm;
  final String reason;

  bool get usesTimeStretch =>
      (outgoingTargetRate - 1.0).abs() > 0.001 ||
      (incomingInitialRate - 1.0).abs() > 0.001;
}

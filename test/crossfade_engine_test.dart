import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/crossfade_engine.dart';
import 'package:neofy/core/yt_player.dart';

class _FakeAudioDeck implements AudioDeck {
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double volume = 100.0;
  String? openedSource;
  bool? lastOpenPlay;
  int openCalls = 0;
  int stopCalls = 0;
  int playCalls = 0;
  int pauseCalls = 0;
  bool disposed = false;

  final _playingCtrl = StreamController<bool>.broadcast();
  final _positionCtrl = StreamController<Duration>.broadcast();
  final _durationCtrl = StreamController<Duration>.broadcast();
  final _completedCtrl = StreamController<bool>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  @override
  bool get playing => _playing;

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  Stream<bool> get playingStream => _playingCtrl.stream;

  @override
  Stream<Duration> get positionStream => _positionCtrl.stream;

  @override
  Stream<Duration> get durationStream => _durationCtrl.stream;

  @override
  Stream<bool> get completedStream => _completedCtrl.stream;

  @override
  Stream<String> get errorStream => _errorCtrl.stream;

  void setDuration(Duration d) {
    _duration = d;
    _durationCtrl.add(d);
  }

  void emitPosition(Duration p) {
    _position = p;
    _positionCtrl.add(p);
  }

  void emitCompleted() {
    _playing = false;
    _playingCtrl.add(false);
    _completedCtrl.add(true);
  }

  @override
  Future<void> open(String source, {bool play = true}) async {
    openCalls++;
    openedSource = source;
    lastOpenPlay = play;
    _position = Duration.zero;
    _playing = play;
    _playingCtrl.add(play);
  }

  @override
  Future<void> play() async {
    playCalls++;
    _playing = true;
    _playingCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _playing = false;
    _playingCtrl.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    _positionCtrl.add(position);
  }

  @override
  Future<void> setVolume(double v) async {
    volume = v;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _playing = false;
    _position = Duration.zero;
    _playingCtrl.add(false);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _playingCtrl.close();
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _completedCtrl.close();
    await _errorCtrl.close();
  }
}

void main() {
  group('EqualPowerCurve', () {
    test('mantiene potencia constante (cos^2 + sin^2 == 1) en todo el rango', () {
      for (var i = 0; i <= 20; i++) {
        final t = i / 20.0;
        final outG = EqualPowerCurve.outgoingGain(t);
        final inG = EqualPowerCurve.incomingGain(t);
        expect(outG * outG + inG * inG, closeTo(1.0, 1e-9));
      }
      expect(EqualPowerCurve.outgoingGain(0.0), closeTo(1.0, 1e-9));
      expect(EqualPowerCurve.incomingGain(0.0), closeTo(0.0, 1e-9));
      expect(EqualPowerCurve.outgoingGain(0.5), closeTo(math.sqrt1_2, 1e-9));
      expect(EqualPowerCurve.incomingGain(0.5), closeTo(math.sqrt1_2, 1e-9));
      expect(EqualPowerCurve.outgoingGain(1.0), closeTo(0.0, 1e-9));
      expect(EqualPowerCurve.incomingGain(1.0), closeTo(1.0, 1e-9));
    });
  });

  group('DualDeckCrossfadeController', () {
    late List<_FakeAudioDeck> decks;
    late DateTime fakeNow;
    late DualDeckCrossfadeController<String> ctrl;
    String? nextTrack;
    final promoted = <String>[];
    final started = <String>[];

    setUp(() {
      decks = [];
      fakeNow = DateTime(2026, 12, 1, 12, 0, 0);
      nextTrack = 'track_2';
      promoted.clear();
      started.clear();

      ctrl = DualDeckCrossfadeController<String>(
        deckFactory: () {
          final d = _FakeAudioDeck();
          decks.add(d);
          return d;
        },
        resolveNextTrack: () async => nextTrack,
        resolveSource: (t) async => 'https://audio.test/$t',
        trackKey: (t) => t,
        config: const CrossfadeConfig(
          enabled: true,
          duration: Duration(seconds: 5),
          prebufferWindow: Duration(seconds: 8),
          tickInterval: Duration(seconds: 10),
        ),
        initialVolume: 80.0,
        now: () => fakeNow,
      );
      ctrl.onCrossfadeStarted = started.add;
      ctrl.onTrackPromoted = (t) async => promoted.add(t);
    });

    tearDown(() async {
      await ctrl.dispose();
    });

    test('prebuffea y decodifica por adelantado en el deck en espera', () async {
      await ctrl.openTrack('https://audio.test/track_1');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;
      final deckB = ctrl.standbyDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 60));
      deckA.emitPosition(const Duration(seconds: 40));
      await pumpEventQueue();

      expect(ctrl.hasPrebufferedTrack, isFalse);
      expect(deckB.openCalls, 0);

      // Entramos en la ventana de prebuffering (quedan 8s).
      deckA.emitPosition(const Duration(seconds: 52));
      await pumpEventQueue();

      expect(ctrl.hasPrebufferedTrack, isTrue);
      expect(deckB.openCalls, 1);
      expect(deckB.openedSource, 'https://audio.test/track_2');
      expect(deckB.lastOpenPlay, isFalse);
      expect(deckB.volume, 0.0);
      expect(ctrl.isCrossfading, isFalse);
    });

    test('dispara crossfade equal-power al restar N segundos y libera el deck saliente', () async {
      await ctrl.openTrack('https://audio.test/track_1');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;
      final deckB = ctrl.standbyDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 60));
      deckA.emitPosition(const Duration(seconds: 52));
      await pumpEventQueue();

      // Al restar 5s se dispara el crossfade.
      deckA.emitPosition(const Duration(seconds: 55));
      await pumpEventQueue();

      expect(ctrl.isCrossfading, isTrue);
      expect(started, ['track_2']);
      expect(deckB.playing, isTrue);

      // Punto medio (t = 0.5 -> +2500ms): ambos decks a 80 * sqrt(2)/2.
      fakeNow = fakeNow.add(const Duration(milliseconds: 2500));
      await ctrl.stepCrossfadeForTest();
      expect(deckA.volume, closeTo(80.0 * math.sqrt1_2, 1e-6));
      expect(deckB.volume, closeTo(80.0 * math.sqrt1_2, 1e-6));

      // Final del crossfade (t = 1.0 -> +2500ms): intercambio de roles y limpieza.
      fakeNow = fakeNow.add(const Duration(milliseconds: 2500));
      await ctrl.stepCrossfadeForTest();

      expect(ctrl.isCrossfading, isFalse);
      expect(ctrl.activeDeck, same(deckB));
      expect(ctrl.standbyDeck, same(deckA));
      expect(deckB.volume, closeTo(80.0, 1e-6));
      expect(deckA.stopCalls, greaterThanOrEqualTo(1));
      expect(deckA.volume, 0.0);
      expect(promoted, ['track_2']);
    });

    test('pausar y reanudar durante crossfade congela el progreso y pausa ambos decks', () async {
      await ctrl.openTrack('https://audio.test/track_1');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;
      final deckB = ctrl.standbyDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 60));
      deckA.emitPosition(const Duration(seconds: 52));
      await pumpEventQueue();
      deckA.emitPosition(const Duration(seconds: 55));
      await pumpEventQueue();

      fakeNow = fakeNow.add(const Duration(milliseconds: 1000));
      await ctrl.pause();
      expect(deckA.playing, isFalse);
      expect(deckB.playing, isFalse);

      // Pasa tiempo mientras está pausado; no debe avanzar el crossfade.
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      await ctrl.play();
      expect(deckA.playing, isTrue);
      expect(deckB.playing, isTrue);

      // Al avanzar 1500ms más, el acumulado real es 2500ms (t = 0.5).
      fakeNow = fakeNow.add(const Duration(milliseconds: 1500));
      await ctrl.stepCrossfadeForTest();
      expect(deckA.volume, closeTo(80.0 * math.sqrt1_2, 1e-6));
      expect(deckB.volume, closeTo(80.0 * math.sqrt1_2, 1e-6));
    });

    test('seek durante crossfade cancela la transición y restaura volumen del deck activo', () async {
      await ctrl.openTrack('https://audio.test/track_1');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;
      final deckB = ctrl.standbyDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 60));
      deckA.emitPosition(const Duration(seconds: 52));
      await pumpEventQueue();
      deckA.emitPosition(const Duration(seconds: 55));
      await pumpEventQueue();
      expect(ctrl.isCrossfading, isTrue);

      await ctrl.seek(const Duration(seconds: 20));
      expect(ctrl.isCrossfading, isFalse);
      expect(deckA.volume, closeTo(80.0, 1e-6));
      expect(deckB.playing, isFalse);
      expect(deckB.volume, 0.0);
    });

    test('no dispara crossfade si la pista es más corta que la duración del crossfade', () async {
      await ctrl.openTrack('https://audio.test/short');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 4));
      deckA.emitPosition(const Duration(seconds: 2));
      await pumpEventQueue();

      expect(ctrl.isCrossfading, isFalse);
    });

    test('cambiar volumen maestro durante crossfade reescala ambos decks', () async {
      await ctrl.openTrack('https://audio.test/track_1');
      final deckA = ctrl.activeDeck as _FakeAudioDeck;
      final deckB = ctrl.standbyDeck as _FakeAudioDeck;

      deckA.setDuration(const Duration(seconds: 60));
      deckA.emitPosition(const Duration(seconds: 52));
      await pumpEventQueue();
      deckA.emitPosition(const Duration(seconds: 55));
      await pumpEventQueue();

      fakeNow = fakeNow.add(const Duration(milliseconds: 2500));
      await ctrl.stepCrossfadeForTest();
      await ctrl.setMasterVolume(40.0);

      expect(deckA.volume, closeTo(40.0 * math.sqrt1_2, 1e-6));
      expect(deckB.volume, closeTo(40.0 * math.sqrt1_2, 1e-6));
    });
  });

  group('YtPlayer con DualDeckCrossfadeController', () {
    test('permite actualizar CrossfadeConfig en caliente', () async {
      final player = YtPlayer(
        volumenInicial: 70,
        deckFactory: _FakeAudioDeck.new,
      );
      addTearDown(player.dispose);

      expect(player.disponible, isTrue);
      expect(player.crossfadeConfig.enabled, isFalse);

      const nueva = CrossfadeConfig(
        enabled: true,
        duration: Duration(seconds: 6),
        prebufferWindow: Duration(seconds: 9),
      );
      player.setCrossfadeConfig(nueva);
      expect(player.crossfadeConfig, nueva);
      expect(player.dualDeckForTest?.config, nueva);
    });
  });
}

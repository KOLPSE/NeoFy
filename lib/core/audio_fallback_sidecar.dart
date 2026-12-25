import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'acceso_youtube.dart';
import 'prioridad_proceso.dart';
import 'procesos.dart';
import 'volumen_local.dart';

enum FallbackSidecarStatus { idle, starting, running, failed }

sealed class AudioSidecarEvent {
  const AudioSidecarEvent();
}

@immutable
final class AudioReadyEvent extends AudioSidecarEvent {
  const AudioReadyEvent();
}

@immutable
final class AudioStateEvent extends AudioSidecarEvent {
  const AudioStateEvent({
    required this.status,
    required this.trackId,
    required this.positionMs,
    required this.durationMs,
    required this.crossfadeActive,
    this.outputLatencyMs = 0,
  });

  final String status; // 'playing' | 'paused' | 'stopped' | 'buffering'
  final String trackId;
  final int positionMs;
  final int durationMs;
  final bool crossfadeActive;

  /// Milisegundos que tarda lo ya decodificado en oírse por la salida de
  /// audio. Lo que suena ahora es `positionMs - outputLatencyMs`. Los motores
  /// antiguos no lo envían y valen 0.
  final int outputLatencyMs;
}

@immutable
final class AudioEndedEvent extends AudioSidecarEvent {
  const AudioEndedEvent(this.trackId);

  final String trackId;
}

@immutable
final class AudioErrorEvent extends AudioSidecarEvent {
  const AudioErrorEvent({
    required this.trackId,
    required this.code,
    required this.message,
  });

  final String trackId;
  final String code;
  final String message;

  bool get isHttpForbidden => code == 'http_403' || message.contains('403');
}

/// YouTube necesita algo del usuario para seguir con [trackId]; `null` cuando
/// deja de necesitarlo.
@immutable
final class AudioAccessEvent extends AudioSidecarEvent {
  const AudioAccessEvent(this.trackId, this.acceso);

  final String trackId;
  final AccesoYouTube? acceso;
}

/// Contrato minimo del motor de audio Rust consumido por [LocalFallbackBackend].
abstract interface class AudioSidecarClient {
  Stream<AudioSidecarEvent> get events;
  bool get isRunning;
  int? get pid;

  Future<bool> ensureStarted();
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  });
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  });
  Future<bool> crossfade({
    required String url,
    required String trackId,
    int startMs = 0,
    required int durationMs,
    String? userAgent,
    String? mimeType,
  });
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(int positionMs);
  Future<void> setVolume({required int volume, required bool muted});
  Future<void> setCrossfade(bool enabled, int durationMs);
  Future<void> stopPlayback();
  Future<void> stop();
}

/// Gestiona el subproceso `audio-fallback-sidecar` mediante JSON-lines por stdin/stdout.
class AudioFallbackSidecar implements AudioSidecarClient {
  AudioFallbackSidecar({
    this._binaryOverride,
    this._startProcessFn,
  });

  final String? _binaryOverride;
  final Future<Process> Function(String executable, List<String> arguments)?
      _startProcessFn;
  static const String _nombreProceso = 'audio-fallback-sidecar';

  final StreamController<AudioSidecarEvent> _events =
      StreamController<AudioSidecarEvent>.broadcast();
  final List<String> _logs = <String>[];

  Process? _proc;
  FallbackSidecarStatus _status = FallbackSidecarStatus.idle;
  String? _lastError;
  Future<bool>? _starting;
  Completer<void>? _readyCompleter;
  int _requestId = 0;
  Completer<bool>? _preparacion;
  bool _deteniendo = false;
  bool _disposed = false;

  void _emitEvent(AudioSidecarEvent event) {
    if (!_disposed && !_events.isClosed) {
      _events.add(event);
    }
  }

  @override
  Stream<AudioSidecarEvent> get events => _events.stream;

  FallbackSidecarStatus get status => _status;
  String? get lastError => _lastError;
  List<String> get logs => List<String>.unmodifiable(_logs);

  @override
  bool get isRunning =>
      _proc != null && _status == FallbackSidecarStatus.running;

  @override
  int? get pid => _proc?.pid;

  static File? findBinary({String? overridePath}) {
    if (overridePath != null && overridePath.isNotEmpty) {
      final f = File(overridePath);
      if (f.existsSync()) return f;
    }

    final dll = bibliotecaAuxiliar('neofy_respaldo');
    if (dll != null) return dll;

    final exeName = '$_nombreProceso$sufijoEjecutable';
    final candidatos = <String>[
      p.join(File(Platform.resolvedExecutable).parent.path, exeName),
    ];

    var dir = Directory.current;
    for (var i = 0; i < 6; i++) {
      candidatos.add(
        p.join(dir.path, 'tool', _nombreProceso, 'target', 'release', exeName),
      );
      candidatos.add(
        p.join(dir.path, 'tool', _nombreProceso, 'target', 'debug', exeName),
      );
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }

    for (final ruta in candidatos) {
      final f = File(ruta);
      if (f.existsSync()) return f;
    }
    return null;
  }

  @override
  Future<bool> ensureStarted() async {
    if (_disposed || isRunning) return !_disposed;
    final enCurso = _starting;
    if (enCurso != null) return enCurso;

    final future = _arrancarInterno();
    _starting = future;
    try {
      return await future;
    } finally {
      if (identical(_starting, future)) {
        _starting = null;
      }
    }
  }

  Future<bool> _arrancarInterno() async {
    final bin = _startProcessFn != null
        ? File(_binaryOverride ?? _nombreProceso)
        : findBinary(overridePath: _binaryOverride);
    if (bin == null) {
      _status = FallbackSidecarStatus.failed;
      _lastError = 'No se encontro el binario $_nombreProceso.';
      return false;
    }

    _deteniendo = false;
    _status = FallbackSidecarStatus.starting;
    _lastError = null;
    if (_startProcessFn == null) {
      await matarHuerfano(_nombreProceso, bin);
    }
    if (_deteniendo || _disposed) {
      _status = FallbackSidecarStatus.idle;
      return false;
    }

    try {
      final starter = _startProcessFn;
      final proc = starter != null
          ? await starter(bin.path, const <String>[])
          : await lanzarAuxiliar(bin, const <String>[]);
      if (_deteniendo || _disposed) {
        await _matarProceso(proc);
        olvidarPid(_nombreProceso);
        _status = FallbackSidecarStatus.idle;
        return false;
      }
      _proc = proc;
      anotarPid(_nombreProceso, proc.pid);
      if (_startProcessFn == null) {
        subirPrioridadDeAudio(proc.pid);
      }
      _sesionAlMaximo = false;
      _readyCompleter = Completer<void>();

      proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_onStdoutLine);
      proc.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        if (line.trim().isEmpty) return;
        _logs.add(line);
        if (_logs.length > 200) _logs.removeAt(0);
      });

      unawaited(
        proc.exitCode.then((code) {
          olvidarPid(_nombreProceso);
          if (identical(_proc, proc)) {
            _proc = null;
            if (!_deteniendo && !_disposed) {
              _status = FallbackSidecarStatus.failed;
              _lastError = 'Motor de audio cerrado inesperadamente ($code)';
              _emitEvent(
                AudioErrorEvent(
                  trackId: '',
                  code: 'process_exit',
                  message: _lastError!,
                ),
              );
            } else {
              _status = FallbackSidecarStatus.idle;
            }
          }
          final rc = _readyCompleter;
          if (rc != null && !rc.isCompleted) rc.complete();
        }),
      );

      await _readyCompleter!.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );

      if (_deteniendo || _disposed) {
        if (identical(_proc, proc)) {
          await _matarProceso(proc);
          _proc = null;
        }
        olvidarPid(_nombreProceso);
        _status = FallbackSidecarStatus.idle;
        return false;
      }

      if (_proc != null) {
        _status = FallbackSidecarStatus.running;
        return true;
      }
      return false;
    } catch (e) {
      _status = FallbackSidecarStatus.failed;
      _lastError = 'No se pudo iniciar $_nombreProceso: $e';
      return false;
    }
  }

  Future<void> _matarProceso(Process proc) async {
    try {
      proc.kill(ProcessSignal.sigterm);
      await proc.exitCode.timeout(const Duration(seconds: 1));
    } catch (_) {
      try {
        proc.kill(ProcessSignal.sigkill);
      } catch (_) {}
    }
  }

  bool _sesionAlMaximo = false;

  /// Windows recuerda el volumen por ejecutable, y este proceso comparte el
  /// suyo con el reproductor: sin esto heredaría su volumen y se sumaría al
  /// que ya aplica este motor.
  Future<void> _subirSesionAlMaximo() async {
    if (!Platform.isWindows || _sesionAlMaximo || _startProcessFn != null) {
      return;
    }
    _sesionAlMaximo = true;
    final proceso = pid;
    final ok = await VolumenLocal(pidReproductor: () => proceso).aplicar(100);
    if (!ok && proceso == pid) _sesionAlMaximo = false;
  }

  void _onStdoutLine(String line) {
    if (_disposed || _events.isClosed) return;
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return;
      final m = decoded.cast<String, dynamic>();
      final ev = m['event']?.toString();
      switch (ev) {
        case 'ready':
          _status = FallbackSidecarStatus.running;
          final rc = _readyCompleter;
          if (rc != null && !rc.isCompleted) rc.complete();
          _emitEvent(const AudioReadyEvent());
        case 'prepared':
          if (m['request_id'] == _requestId) {
            _terminarPreparacion(m['success'] == true);
          }
        case 'state':
          unawaited(_subirSesionAlMaximo());
          _emitEvent(
            AudioStateEvent(
              status: m['status']?.toString() ?? 'playing',
              trackId: m['track_id']?.toString() ?? '',
              positionMs: (m['position_ms'] as num?)?.toInt() ?? 0,
              durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
              crossfadeActive: m['crossfade_active'] == true,
              outputLatencyMs: ((m['output_latency_ms'] as num?)?.toInt() ?? 0)
                  .clamp(0, 2000),
            ),
          );
        case 'ended':
          _emitEvent(AudioEndedEvent(m['track_id']?.toString() ?? ''));
        case 'error':
          _emitEvent(
            AudioErrorEvent(
              trackId: m['track_id']?.toString() ?? '',
              code: m['code']?.toString() ?? 'unknown',
              message: m['message']?.toString() ?? 'Error de audio',
            ),
          );
      }
    } catch (_) {
      // Ignoramos lineas no JSON que pudiera soltar una libreria nativa.
    }
  }

  void _enviar(Map<String, dynamic> cmd) {
    final proc = _proc;
    if (proc == null) return;
    try {
      proc.stdin.writeln(jsonEncode(cmd));
    } catch (_) {}
  }

  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async {
    if (!await ensureStarted()) return false;
    _enviar(<String, dynamic>{
      'cmd': 'play',
      'url': url,
      'track_id': trackId,
      'start_ms': startMs,
      if (userAgent != null && userAgent.isNotEmpty) 'user_agent': userAgent,
      if (mimeType != null && mimeType.isNotEmpty) 'mime_type': mimeType,
    });
    return true;
  }

  void _terminarPreparacion(bool ok) {
    _preparacion?.complete(ok);
    _preparacion = null;
  }

  @override
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  }) async {
    _terminarPreparacion(false);
    if (!isRunning) return false;
    final pendiente = _preparacion = Completer<bool>();
    _enviar({
      'cmd': 'prepare_crossfade',
      'request_id': ++_requestId,
      'url': url,
      'track_id': trackId,
      'user_agent': userAgent,
      'mime_type': mimeType,
    });
    return pendiente.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => false,
    );
  }

  @override
  Future<bool> crossfade({
    required String url,
    required String trackId,
    int startMs = 0,
    required int durationMs,
    String? userAgent,
    String? mimeType,
  }) async {
    if (!await ensureStarted()) return false;
    _enviar(<String, dynamic>{
      'cmd': 'crossfade',
      'url': url,
      'track_id': trackId,
      'start_ms': startMs,
      'duration_ms': durationMs,
      if (userAgent != null && userAgent.isNotEmpty) 'user_agent': userAgent,
      if (mimeType != null && mimeType.isNotEmpty) 'mime_type': mimeType,
    });
    return true;
  }

  @override
  Future<void> pause() async => _enviar(const {'cmd': 'pause'});

  @override
  Future<void> resume() async => _enviar(const {'cmd': 'resume'});

  @override
  Future<void> seek(int positionMs) async =>
      _enviar({'cmd': 'seek', 'position_ms': positionMs < 0 ? 0 : positionMs});

  @override
  Future<void> setVolume({required int volume, required bool muted}) async =>
      _enviar({
        'cmd': 'set_volume',
        'volume': volume.clamp(0, 100),
        'muted': muted,
      });

  @override
  Future<void> setCrossfade(bool enabled, int durationMs) async => _enviar({
        'cmd': 'set_crossfade',
        'enabled': enabled,
        'duration_ms': durationMs.clamp(0, 12000),
      });

  @override
  Future<void> stopPlayback() async => _enviar(const {'cmd': 'stop'});

  @override
  Future<void> stop() async {
    _terminarPreparacion(false);
    _deteniendo = true;
    final proc = _proc;
    if (proc == null) {
      _status = FallbackSidecarStatus.idle;
      return;
    }
    _enviar(const {'cmd': 'quit'});
    try {
      await proc.stdin.flush();
    } catch (_) {}
    try {
      await proc.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      try {
        proc.kill(ProcessSignal.sigterm);
        await proc.exitCode.timeout(const Duration(seconds: 1));
      } catch (_) {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    }
    await _starting?.catchError((_) => false);
    final procActual = _proc;
    if (procActual != null) {
      await _matarProceso(procActual);
      olvidarPid(_nombreProceso);
      if (identical(_proc, procActual)) _proc = null;
    }
    _status = FallbackSidecarStatus.idle;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(
      stop().whenComplete(() {
        if (!_events.isClosed) {
          _events.close();
        }
      }),
    );
  }
}

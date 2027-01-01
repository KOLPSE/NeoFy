import 'dart:async';

import 'package:flutter/foundation.dart';

import 'player_state.dart';

/// Temporizador real de apagado de reproducción.
///
/// Soporta cuenta atrás en minutos o pausa automática al cambiar/terminar la
/// canción actual. Al cumplirse invoca [onPausar] (por defecto pausa el
/// [PlayerController] si sigue sonando).
///
/// «Al final de la canción» no puede esperar a que cambie la pista: con repetir
/// canción no cambia nunca, y con crossfade ya se oye la siguiente. Sin Premium
/// para el propio motor; en Spotify se pausa justo antes del final.
class TemporizadorApagado extends ChangeNotifier {
  TemporizadorApagado(
    this._player, {
    this.onPausar,
  }) {
    _player.currentUri.addListener(_alCambiarPista);
    _player.addListener(_vigilarFinal);
  }

  final PlayerController _player;
  final Future<void> Function()? onPausar;

  Timer? _timer;
  Duration? _restante;
  bool _alFinalDeLaCancion = false;
  String? _uriEsperada;
  bool _enElMotor = false;
  bool _disposed = false;

  bool get activo => _restante != null || _alFinalDeLaCancion;
  bool get alFinalDeLaCancion => _alFinalDeLaCancion;
  Duration? get restante => _restante;

  String get etiquetaRestante {
    if (_alFinalDeLaCancion) return 'Al final de la canción';
    final r = _restante;
    if (r == null) return '';
    final minutos = r.inMinutes;
    final segundos = (r.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutos:$segundos';
  }

  void activarMinutos(int minutos) {
    if (minutos <= 0) {
      cancelar();
      return;
    }
    _olvidar();
    _restante = Duration(minutes: minutos);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (!_disposed) notifyListeners();
  }

  void activarFinDeCancion() {
    _olvidar();
    _alFinalDeLaCancion = true;
    _uriEsperada = _player.currentUri.value ?? _player.state.track?.uri;
    _vigilarFinal();
    if (!_disposed) notifyListeners();
  }

  void cancelar() {
    if (!activo) return;
    _olvidar();
    if (!_disposed) notifyListeners();
  }

  void _olvidar() {
    _timer?.cancel();
    _timer = null;
    _restante = null;
    _alFinalDeLaCancion = false;
    _uriEsperada = null;
    if (_enElMotor) _player.pararAlAcabar = false;
    _enElMotor = false;
  }

  void _vigilarFinal() {
    if (!_alFinalDeLaCancion) return;
    if (_player.usaMotorYouTube) {
      if (!_enElMotor) {
        _timer?.cancel();
        _timer = null;
        _enElMotor = true;
        _player.pararAlAcabar = true;
      } else if (!_player.pararAlAcabar) {
        cancelar();
      }
      return;
    }
    final pista = _player.state.track;
    _timer?.cancel();
    _timer = null;
    if (pista == null || pista.durationMs <= 0 || !_player.state.isPlaying) {
      return;
    }
    final falta =
        pista.durationMs - _player.posicionActualMs - _player.margenFinalMs;
    if (falta <= 0) {
      unawaited(_ejecutarPausa());
      return;
    }
    // La posición se corrige cada pocos segundos: se vuelve a calcular.
    _timer = Timer(Duration(milliseconds: falta.clamp(1, 1000)), _vigilarFinal);
  }

  void _tick() {
    final actual = _restante;
    if (actual == null) return;
    final siguiente = actual - const Duration(seconds: 1);
    if (siguiente <= Duration.zero) {
      unawaited(_ejecutarPausa());
    } else {
      _restante = siguiente;
      if (!_disposed) notifyListeners();
    }
  }

  void _alCambiarPista() {
    if (!_alFinalDeLaCancion) return;
    final actual = _player.currentUri.value ?? _player.state.track?.uri;
    if (_uriEsperada == null) {
      _uriEsperada = actual;
      return;
    }
    if (actual != null && actual != _uriEsperada) {
      unawaited(_ejecutarPausa());
    }
  }

  Future<void> _ejecutarPausa() async {
    _olvidar();
    if (!_disposed) notifyListeners();
    if (onPausar != null) {
      await onPausar!();
    } else if (_player.state.isPlaying) {
      await _player.pause();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _olvidar();
    _player.removeListener(_vigilarFinal);
    _player.currentUri.removeListener(_alCambiarPista);
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'almacen.dart';
import 'motor.dart';

/// NeoFy no debe pasar de aqui. Se empieza a soltar un poco antes para no
/// llegar a verlo superado.
const int kTopeMemoriaMb = 150;
const int _avisoKb = (kTopeMemoriaMb - 10) * 1024;

/// Mantiene la memoria de la app bajo [kTopeMemoriaMb]: limita las portadas y la
/// memoria grafica, y suelta lo que sobra al acercarse al tope o al ocultarse.
class GuardaMemoria {
  GuardaMemoria(this.motor) {
    modoRendimiento.addListener(_limitar);
    _limitar();
    _ciclo = AppLifecycleListener(onShow: _vigilar, onHide: _alOcultar);
    _vigilar();
  }

  static const _cada = Duration(seconds: 10);

  /// Soltar no es gratis: hay que volver a cargar lo que siga en pantalla.
  static const _descansoTrasLimpiar = 2;

  final Motor motor;
  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  int _descanso = 0; // comprobaciones que faltan para poder limpiar otra vez

  /// Limpiar no basto para bajar del tope en este movil: desde entonces se
  /// guarda lo minimo, sin quitar nada de lo que se ve.
  bool _apretado = false;

  /// Desde donde se vuelve a limpiar. Si ya no queda nada que soltar, insistir
  /// solo obligaria a cargar otra vez lo que se esta viendo.
  int _limite = _avisoKb;
  static const _margenKb = 25 * 1024;

  bool get _minimo => _apretado || modoRendimiento.value;
  int get _graficaMb => _minimo ? 8 : 24;

  void _limitarPortadas() {
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = (modoRendimiento.value ? 1 : _apretado ? 3 : 8) << 20
      ..maximumSize = modoRendimiento.value ? 20 : _apretado ? 30 : 60;
  }

  void _limitar() {
    _limitarPortadas();
    if (modoRendimiento.value) {
      liberar();
    } else {
      _topeGrafico(_graficaMb);
    }
  }

  Future<void> _topeGrafico(int mb) async {
    try {
      await SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', mb << 20);
    } on MissingPluginException {
      // Sin motor grafico (pruebas).
    }
  }

  void _vigilar() {
    _reloj ??= Timer.periodic(_cada, (_) => comprobar());
  }

  void _alOcultar() {
    _limite = _avisoKb;
    _reloj?.cancel();
    _reloj = null;
    liberar();
  }

  Future<void> comprobar() async {
    if (_descanso > 0) {
      _descanso--;
      return;
    }
    final antes = await motor.memoriaKb();
    if (antes <= _limite) return;
    await liberar();
    // Las texturas y lo recogido tardan un momento en volver al sistema.
    await Future<void>.delayed(const Duration(seconds: 2));
    final queda = await motor.memoriaKb();
    motor.anotar('memoria: ${antes >> 10} → ${queda >> 10} MB${_apretado ? ' (al mínimo)' : ''}');
    if (queda <= _avisoKb) return;
    if (_apretado) {
      _limite = queda + _margenKb;
      return;
    }
    _apretado = true;
    _limitarPortadas();
    await liberar();
  }

  Future<void> liberar() async {
    _descanso = _descansoTrasLimpiar;
    PaintingBinding.instance.imageCache.clear();
    // Bajar el tope a cero obliga a soltar las texturas que no se esten usando.
    await _topeGrafico(0);
    await _topeGrafico(_graficaMb);
    await motor.liberarMemoria();
  }

  void dispose() {
    _reloj?.cancel();
    _ciclo.dispose();
    modoRendimiento.removeListener(_limitar);
  }
}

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

  static const _cada = Duration(seconds: 5);

  /// Soltar no es gratis: hay que volver a cargar lo que siga en pantalla.
  static const _entreLimpiezas = Duration(seconds: 20);

  final Motor motor;
  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  final _desdeLimpieza = Stopwatch();

  int get _graficaMb => modoRendimiento.value ? 8 : 24;

  void _limitar() {
    final bajo = modoRendimiento.value;
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = (bajo ? 1 : 8) << 20
      ..maximumSize = bajo ? 20 : 60;
    if (bajo) {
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
    _reloj?.cancel();
    _reloj = null;
    liberar();
  }

  Future<void> comprobar() async {
    if (_desdeLimpieza.isRunning && _desdeLimpieza.elapsed < _entreLimpiezas) return;
    if (await motor.memoriaKb() > _avisoKb) await liberar();
  }

  Future<void> liberar() async {
    _desdeLimpieza
      ..reset()
      ..start();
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

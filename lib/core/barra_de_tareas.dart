import 'dart:io';

import 'package:flutter/services.dart';

/// Avisa cuando el explorador de Windows se reinicia: olvida los iconos de al
/// lado del reloj y cada programa tiene que volver a poner el suyo.
class BarraDeTareas {
  BarraDeTareas({required this.alCrearse});

  static const _canal = MethodChannel('neofy/bandeja');

  final Future<void> Function() alCrearse;

  void start() {
    if (!Platform.isWindows) return;
    _canal.setMethodCallHandler((llamada) async {
      if (llamada.method == 'barraCreada') await alCrearse();
      return null;
    });
  }

  void stop() {
    if (Platform.isWindows) _canal.setMethodCallHandler(null);
  }
}

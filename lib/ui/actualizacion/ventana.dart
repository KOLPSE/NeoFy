import 'dart:ui';

import 'package:window_manager/window_manager.dart';

/// Posición y tamaño de la ventana en píxeles de la pantalla: cada proceso
/// puede arrancar en un monitor con otra escala.
Future<List<double>> leerVentana() async {
  final r = await windowManager.getBounds();
  final escala = windowManager.getDevicePixelRatio();
  return [
    for (final v in [r.left, r.top, r.width, r.height]) v * escala,
  ];
}

Future<void> colocarVentana(List<double> v) async {
  Future<double> poner() async {
    final escala = windowManager.getDevicePixelRatio();
    await windowManager.setBounds(
      Rect.fromLTWH(v[0] / escala, v[1] / escala, v[2] / escala, v[3] / escala),
    );
    return escala;
  }

  final antes = await poner();
  // Al caer en un monitor con otra escala, Windows cambia el tamaño.
  await Future<void>.delayed(const Duration(milliseconds: 40));
  if (windowManager.getDevicePixelRatio() != antes) await poner();
}

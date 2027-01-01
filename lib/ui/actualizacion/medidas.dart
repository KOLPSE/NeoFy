import 'package:flutter/widgets.dart';

/// Medidas de la pantalla de actualización. El logo y los textos forman un
/// bloque centrado en la ventana; los botones van aparte, abajo. Las usa
/// también la animación, que deja cada cosa justo en su sitio.
class MedidasActualizacion {
  const MedidasActualizacion._({
    required this.ventana,
    required this.lado,
    required this.hueco,
    required this.titulo,
    required this.anchoBarra,
    required this.margenBotones,
  });

  factory MedidasActualizacion.de(Size ventana) => ventana.width < 1000
      ? MedidasActualizacion._(
          ventana: ventana,
          lado: 140,
          hueco: 28,
          titulo: 28,
          anchoBarra: 320,
          margenBotones: 36,
        )
      : MedidasActualizacion._(
          ventana: ventana,
          lado: 184,
          hueco: 36,
          titulo: 34,
          anchoBarra: 400,
          margenBotones: 52,
        );

  static const double altoBloque = 146;
  static const double altoBarra = 6;

  final Size ventana;
  final double lado;
  final double hueco;
  final double titulo;
  final double anchoBarra;
  final double margenBotones;

  double get arribaLogo =>
      (ventana.height - lado - hueco - altoBloque) / 2;
  Offset get centroLogo => Offset(ventana.width / 2, arribaLogo + lado / 2);
  double get arribaBloque => arribaLogo + lado + hueco;
  double get altoTitulo => titulo * 1.2;
  double get yBarra => arribaBloque + altoTitulo + 24 + altoBarra / 2;
}

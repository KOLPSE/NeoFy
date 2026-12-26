import 'package:flutter/material.dart';

import '../core/almacen.dart';

/// Colores del diseño NeoFy de escritorio (`temaNeoFyExperimental` y su
/// variante clara en lib/core/temas_incluidos.dart). `tema_test.dart` comprueba
/// que las dos apps siguen usando los mismos.
class Paleta {
  const Paleta({
    required this.primario,
    required this.sobrePrimario,
    required this.fondo,
    required this.superficie,
    required this.panel,
    required this.texto,
    required this.textoTenue,
    required this.borde,
    required this.error,
  });

  final Color primario, sobrePrimario, fondo, superficie, panel;
  final Color texto, textoTenue, borde, error;

  static const oscura = Paleta(
    primario: Color(0xFF1ED760),
    sobrePrimario: Color(0xFF071A0E),
    fondo: Color(0xFF000000),
    superficie: Color(0xFF1F1F1F),
    panel: Color(0xFF121212),
    texto: Color(0xFFFFFFFF),
    textoTenue: Color(0xFFB3B3B3),
    borde: Color(0xFF363636),
    error: Color(0xFFFF8A95),
  );

  static const clara = Paleta(
    primario: Color(0xFF117A35),
    sobrePrimario: Color(0xFFFFFFFF),
    fondo: Color(0xFFE6E6E6),
    superficie: Color(0xFFEFEFEF),
    panel: Color(0xFFFFFFFF),
    texto: Color(0xFF0F0F0F),
    textoTenue: Color(0xFF5E5E5E),
    borde: Color(0xFFD2D2D2),
    error: Color(0xFFC62828),
  );

  /// Diseño clasico de escritorio: NeoFy Nocturno y NeoFy Claro.
  static const clasicaOscura = Paleta(
    primario: Color(0xFF55DF79),
    sobrePrimario: Color(0xFF0C1910),
    fondo: Color(0xFF090909),
    superficie: Color(0xFF252525),
    panel: Color(0xFF161616),
    texto: Color(0xFFF7F7F7),
    textoTenue: Color(0xFFB8B8B8),
    borde: Color(0xFF595959),
    error: Color(0xFFFFA0AA),
  );

  static const clasicaClara = Paleta(
    primario: Color(0xFF15803D),
    sobrePrimario: Color(0xFFFFFFFF),
    fondo: Color(0xFFEEF0EE),
    superficie: Color(0xFFE4E7E4),
    panel: Color(0xFFFFFFFF),
    texto: Color(0xFF111312),
    textoTenue: Color(0xFF555956),
    borde: Color(0xFFA2A8A4),
    error: Color(0xFFC62828),
  );

  /// La del diseño y el acento elegidos en Ajustes.
  static Paleta actual(Brightness brillo) {
    final oscuro = brillo == Brightness.dark;
    final a = aspecto.value;
    final base = a.clasico ? (oscuro ? clasicaOscura : clasicaClara) : (oscuro ? oscura : clara);
    if (a.acento.isEmpty) return base;
    final acento = _legible(Color(int.parse('FF${a.acento.substring(1)}', radix: 16)), base, oscuro);
    return Paleta(
      primario: acento,
      sobrePrimario: contraste(acento, Colors.black) > contraste(acento, Colors.white) ? Colors.black : Colors.white,
      fondo: base.fondo,
      superficie: base.superficie,
      panel: base.panel,
      texto: base.texto,
      textoTenue: base.textoTenue,
      borde: base.borde,
      error: base.error,
    );
  }

  /// Aclara u oscurece el acento hasta que se lee sobre fondo y panel, con la
  /// misma regla que escritorio.
  static Color _legible(Color c, Paleta p, bool oscuro) {
    for (var i = 0; i < 34 && [p.fondo, p.panel].any((f) => contraste(c, f) < 4.5); i++) {
      final h = HSLColor.fromColor(c);
      c = h.withLightness((h.lightness + (oscuro ? 0.03 : -0.03)).clamp(0.0, 1.0)).toColor();
    }
    return c;
  }
}

double contraste(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// Medidas y movimiento compartidos con escritorio (temas.dart y movimiento.dart).
const double kRadio = 8;
const double kRadioCaratula = 4;
const double kMargen = 16;
const Curve kCurvaNeoFy = Cubic(0.22, 1.0, 0.36, 1.0);
const Duration kDuracionFeedback = Duration(milliseconds: 140);
const Duration kDuracionPanel = Duration(milliseconds: 180);
const Duration kDuracionVista = Duration(milliseconds: 240);

/// Degradado de «Canciones que te gustan» y tono ambiental de Inicio.
const kDegradadoMeGusta = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF450AF5), Color(0xFF8E8EE5)],
);
const kColorMeGusta = Color(0xFF4B3792);
const kColorInicio = Color(0xFF43356E);
const kColorCorazon = Color(0xFFE53935);

bool permitirMovimiento(BuildContext context) =>
    !modoRendimiento.value && !MediaQuery.disableAnimationsOf(context);

Duration duracionNeoFy(BuildContext context, Duration base) =>
    permitirMovimiento(context) ? base : Duration.zero;

ThemeData construirTema(Brightness brillo) {
  final oscuro = brillo == Brightness.dark;
  final p = Paleta.actual(brillo);
  Color mezcla(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  final esquema = ColorScheme(
    brightness: brillo,
    primary: p.primario,
    onPrimary: p.sobrePrimario,
    primaryContainer: mezcla(p.primario, p.fondo, oscuro ? 0.68 : 0.78),
    onPrimaryContainer: p.texto,
    secondary: p.primario,
    onSecondary: p.sobrePrimario,
    secondaryContainer: mezcla(p.primario, p.fondo, oscuro ? 0.72 : 0.82),
    onSecondaryContainer: p.texto,
    error: p.error,
    onError: oscuro ? Colors.black : Colors.white,
    surface: p.fondo,
    onSurface: p.texto,
    surfaceContainerLowest: p.panel,
    surfaceContainerLow: mezcla(p.panel, p.superficie, 0.5),
    surfaceContainer: p.panel,
    surfaceContainerHigh: p.superficie,
    surfaceContainerHighest: mezcla(p.superficie, p.texto, oscuro ? 0.06 : 0.04),
    onSurfaceVariant: p.textoTenue,
    outline: p.borde,
    outlineVariant: mezcla(p.borde, p.fondo, 0.5),
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: esquema, useMaterial3: true, fontFamily: 'Figtree');
  final t = base.textTheme;
  TextStyle? negrita(TextStyle? e) => e?.copyWith(fontWeight: FontWeight.w700);
  final textos = t.copyWith(
    headlineMedium: negrita(t.headlineMedium)?.copyWith(letterSpacing: -0.6),
    headlineSmall: negrita(t.headlineSmall)?.copyWith(letterSpacing: -0.4),
    titleLarge: negrita(t.titleLarge)?.copyWith(letterSpacing: -0.2),
    titleMedium: negrita(t.titleMedium),
    titleSmall: negrita(t.titleSmall),
    labelLarge: negrita(t.labelLarge),
  );
  const boton = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(22)));
  final carril = mezcla(p.fondo, oscuro ? Colors.white : Colors.black, oscuro ? 0.38 : 0.22);
  return base.copyWith(
    textTheme: textos,
    scaffoldBackgroundColor: p.panel,
    canvasColor: p.panel,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: esquema.onSurface.withValues(alpha: 0.07),
    dividerTheme: DividerThemeData(color: esquema.outlineVariant, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: p.panel,
      foregroundColor: p.texto,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Figtree',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: p.texto,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: boton)),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: boton, foregroundColor: p.texto),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: esquema.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadio * 2)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: esquema.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadio * 2)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: esquema.surfaceContainerHighest,
      contentTextStyle: TextStyle(fontFamily: 'Figtree', color: p.texto),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadio)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (e) => e.contains(WidgetState.selected) ? p.sobrePrimario : p.panel,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (e) => e.contains(WidgetState.selected) ? p.primario : carril,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.primario),
  );
}

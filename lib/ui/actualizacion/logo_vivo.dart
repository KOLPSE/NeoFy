import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

const Color kMorado = Color(0xFF5D479B);
const Color kCrema = Color(0xFFF6F3E9);
const Color kLima = Color(0xFFDCF3AA);

/// Las tres líneas del logo en un lienzo de 512, de la corta a la larga, con
/// su grosor.
const List<({Offset a, Offset control, Offset b, double grosor})> kLineas = [
  (a: Offset(186, 346), control: Offset(268, 289), b: Offset(326, 325), grosor: 34),
  (a: Offset(153, 289), control: Offset(272, 206), b: Offset(363, 260), grosor: 38),
  (a: Offset(121, 229), control: Offset(285, 129), b: Offset(389, 192), grosor: 43),
];
const Offset kPunto = Offset(382, 344);
const double kRadioPunto = 24;
const double kRadioLogo = 243;

final List<Path> _trazos = [
  for (final l in kLineas)
    Path()
      ..moveTo(l.a.dx, l.a.dy)
      ..quadraticBezierTo(l.control.dx, l.control.dy, l.b.dx, l.b.dy),
];

Paint _pincel(double grosor, double opacidad) => Paint()
  ..color = kCrema.withValues(alpha: opacidad)
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeWidth = grosor;

/// El logo entero, centrado en el origen y de [lado] de ancho.
void pintarLogo(Canvas canvas, double lado) {
  canvas
    ..save()
    ..scale(lado / 512)
    ..translate(-256, -256)
    ..drawCircle(const Offset(256, 256), kRadioLogo, Paint()..color = kMorado);
  for (var i = 0; i < kLineas.length; i++) {
    canvas.drawPath(_trazos[i], _pincel(kLineas[i].grosor, 1));
  }
  canvas
    ..drawCircle(kPunto, kRadioPunto, Paint()..color = kLima)
    ..restore();
}

enum ModoLogo { cargando, lista, quieto }

/// Logo de la pantalla de actualización. Mientras carga, las líneas se dibujan
/// una tras otra; al terminar, el punto da un salto.
class LogoVivo extends StatefulWidget {
  const LogoVivo({
    super.key,
    required this.lado,
    required this.modo,
    required this.desde,
  });

  final double lado;
  final ModoLogo modo;

  /// Cuándo empezó la animación: la siguiente ventana la sigue por donde va.
  final DateTime desde;

  @override
  State<LogoVivo> createState() => _LogoVivoState();
}

class _LogoVivoState extends State<LogoVivo>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((t) => _salto.value = t);
  final ValueNotifier<Duration> _salto = ValueNotifier(Duration.zero);

  void _ajustar() {
    final mueve =
        widget.modo != ModoLogo.quieto &&
        !MediaQuery.disableAnimationsOf(context);
    if (mueve && !_ticker.isActive) {
      _ticker.start();
    } else if (!mueve && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ajustar();
  }

  @override
  void didUpdateWidget(LogoVivo anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.modo != widget.modo) {
      _ticker.stop();
      _salto.value = Duration.zero;
    }
    _ajustar();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _salto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(widget.lado),
      painter: _PintorLogoVivo(
        modo: MediaQuery.disableAnimationsOf(context)
            ? ModoLogo.quieto
            : widget.modo,
        desde: widget.desde,
        reloj: _salto,
      ),
    ),
  );
}

class _PintorLogoVivo extends CustomPainter {
  _PintorLogoVivo({
    required this.modo,
    required this.desde,
    required this.reloj,
  }) : super(repaint: reloj);

  final ModoLogo modo;
  final DateTime desde;
  final ValueNotifier<Duration> reloj;

  static const _ciclo = 2200;
  static const _curva = Cubic(0.3, 0.6, 0.3, 1);
  static const _rebote = Cubic(0.2, 1.6, 0.4, 1);

  /// Cada línea sale 0,17 s después de la anterior. Empieza con el logo entero,
  /// que es como lo deja la animación de entrada.
  static const _desfases = [1050, 880, 710];

  double _fase(int desfase) =>
      ((DateTime.now().difference(desde).inMilliseconds + desfase) % _ciclo) /
      _ciclo;

  static double _tramo(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (modo != ModoLogo.cargando) {
      canvas
        ..save()
        ..translate(size.width / 2, size.height / 2);
      pintarLogo(canvas, size.width);
      canvas.restore();
      if (modo == ModoLogo.lista) {
        final t = _tramo(reloj.value.inMilliseconds / 550, 0, 1);
        if (t < 1) _punto(canvas, size, 0.3 + 0.7 * _rebote.transform(t), 1, true);
      }
      return;
    }
    canvas
      ..save()
      ..scale(size.width / 512)
      ..drawCircle(const Offset(256, 256), kRadioLogo, Paint()..color = kMorado);
    for (var i = 0; i < kLineas.length; i++) {
      final grosor = kLineas[i].grosor;
      canvas.drawPath(_trazos[i], _pincel(grosor, 0.18));
      final t = _fase(_desfases[i]);
      final dibujado = _curva.transform(_tramo(t, 0, 0.32)) * 112 - 12;
      final opacidad = 1 - _curva.transform(_tramo(t, 0.62, 0.84));
      if (dibujado <= 0 || opacidad <= 0) continue;
      final metrica = _trazos[i].computeMetrics().first;
      canvas.drawPath(
        metrica.extractPath(0, metrica.length * math.min(1, dibujado / 100)),
        _pincel(grosor, opacidad),
      );
    }
    canvas.restore();

    final t = _fase(_desfases.last);
    final double escala;
    final double opacidad;
    if (t < 0.24) {
      (escala, opacidad) = (1, 0.3);
    } else if (t < 0.36) {
      final v = Curves.easeOut.transform(_tramo(t, 0.24, 0.36));
      (escala, opacidad) = (1 + 0.3 * v, 0.3 + 0.7 * v);
    } else if (t < 0.5) {
      (escala, opacidad) = (
        1.3 - 0.3 * Curves.easeOut.transform(_tramo(t, 0.36, 0.5)),
        1,
      );
    } else {
      (escala, opacidad) = (
        1,
        1 - 0.7 * Curves.easeOut.transform(_tramo(t, 0.62, 0.84)),
      );
    }
    _punto(canvas, size, escala, opacidad, false);
  }

  void _punto(
    Canvas canvas,
    Size size,
    double escala,
    double opacidad,
    bool tapar,
  ) {
    final k = size.width / 512;
    if (tapar) {
      canvas.drawCircle(kPunto * k, (kRadioPunto + 1) * k, Paint()..color = kMorado);
    }
    canvas.drawCircle(
      kPunto * k,
      kRadioPunto * k * escala,
      Paint()..color = kLima.withValues(alpha: opacidad),
    );
  }

  @override
  bool shouldRepaint(_PintorLogoVivo viejo) =>
      viejo.modo != modo || viejo.desde != desde;
}

/// El logo de la barra de NeoFy. La animación de actualizar lo saca de su sitio
/// y se lo lleva aparte: por eso sabe dónde está y se puede esconder.
class LogoNeoFy extends StatefulWidget {
  const LogoNeoFy({super.key, this.lado = 24});

  final double lado;

  static final ValueNotifier<bool> aparte = ValueNotifier(false);
  static final Set<_LogoNeoFyState> _visibles = {};

  /// Dónde se ve ahora mismo dentro de [caja], o `null` si no está en pantalla.
  static Rect? sitioEn(RenderBox caja) {
    final zona = Offset.zero & caja.size;
    for (final e in _visibles) {
      final r = e.context.findRenderObject();
      if (r is! RenderBox || !r.attached || !r.hasSize) continue;
      final sitio = r.localToGlobal(Offset.zero, ancestor: caja) & r.size;
      if (zona.contains(sitio.center)) return sitio;
    }
    return null;
  }

  @override
  State<LogoNeoFy> createState() => _LogoNeoFyState();
}

class _LogoNeoFyState extends State<LogoNeoFy> {
  @override
  void initState() {
    super.initState();
    LogoNeoFy._visibles.add(this);
  }

  @override
  void dispose() {
    LogoNeoFy._visibles.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pixeles = (widget.lado * MediaQuery.devicePixelRatioOf(context))
        .round();
    return ValueListenableBuilder<bool>(
      valueListenable: LogoNeoFy.aparte,
      builder: (context, aparte, hijo) =>
          Opacity(opacity: aparte ? 0 : 1, child: hijo),
      child: Image.asset(
        'assets/neofy.png',
        width: widget.lado,
        height: widget.lado,
        cacheWidth: pixeles,
        cacheHeight: pixeles,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// Banda de grosor variable: [ancho] recibe de 0 (cola) a 1 (cabeza).
void pintarCinta(
  Canvas canvas,
  List<Offset> puntos,
  double Function(double) ancho,
  Color color,
) {
  final n = puntos.length - 1;
  if (n < 1) return;
  final ida = <Offset>[];
  final vuelta = <Offset>[];
  for (var i = 0; i <= n; i++) {
    final d = puntos[math.min(n, i + 1)] - puntos[math.max(0, i - 1)];
    final largo = d.distance == 0 ? 1.0 : d.distance;
    final normal = Offset(-d.dy, d.dx) / largo * (ancho(i / n) / 2);
    ida.add(puntos[i] + normal);
    vuelta.add(puntos[i] - normal);
  }
  canvas.drawPath(
    Path()..addPolygon([...ida, ...vuelta.reversed], true),
    Paint()
      ..color = color
      ..isAntiAlias = true,
  );
}

/// Carga el sombreador una sola vez. `null` si el equipo no lo admite.
Future<ui.FragmentProgram?> cargarVinilo() => _vinilo ??= () async {
  try {
    return await ui.FragmentProgram.fromAsset('shaders/vinilo.frag');
  } catch (_) {
    return null;
  }
}();
Future<ui.FragmentProgram?>? _vinilo;

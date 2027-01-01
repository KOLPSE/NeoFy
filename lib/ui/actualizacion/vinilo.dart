import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'logo_vivo.dart';
import 'medidas.dart';

/// Lo que hace falta para convertir la interfaz en un vinilo.
class FotoDeNeoFy {
  FotoDeNeoFy({
    required this.imagen,
    required ui.FragmentProgram programa,
    this.hoja,
  }) : sombreador = programa.fragmentShader()..setImageSampler(0, imagen);

  final ui.Image imagen;
  final ui.FragmentShader sombreador;

  /// El panel de Ajustes, lo único que no está bajo el velo oscuro.
  final Rect? hoja;

  void soltar() {
    sombreador.dispose();
    imagen.dispose();
  }
}

/// Animaciones de entrada y salida de la pantalla de actualización. El tiempo
/// va en segundos.
///
/// Entrada: 0–2,9 la interfaz se hace vinilo y se cuela por el agujero, con el
/// logo de último; 2,8–6,4 un punto crece a tres golpes, cada golpe suelta una
/// onda, las ondas vuelven como cuerdas y el logo sube a su sitio.
/// Salida: lo mismo al revés en 2,7 s.
class PintorVinilo extends CustomPainter {
  PintorVinilo({
    required this.reloj,
    required this.foto,
    required this.logo,
    required this.fondo,
    required this.barra,
    this.alReves = false,
  }) : super(repaint: reloj);

  final ValueNotifier<double> reloj;
  final FotoDeNeoFy? foto;

  /// Sitio del logo en la barra de NeoFy.
  final Rect? logo;
  final Color fondo;

  /// Color de la barra de progreso, que nace de la gota que suelta el logo.
  final Color barra;
  final bool alReves;

  static const double finEntrada = 6.4;
  static const double entranTextos = 5.45;
  static const double finSalida = 2.7;

  /// Opacidad con la que queda la interfaz bajo el velo de un diálogo.
  static const double _bajoVelo = 1 - 0x8A / 0xFF;

  static double _tr(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);
  static double _sale(double x) => 1 - math.pow(1 - x, 3).toDouble();
  static double _mece(double x) => x < 0.5
      ? 4 * x * x * x
      : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
  static double _mix(double a, double b, double x) => a + (b - a) * x;
  static double _pot(double x, double n) => math.pow(x, n).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(rect, Paint()..color = fondo);
    final t = reloj.value;
    if (alReves) {
      _devolver(canvas, size, t);
    } else {
      if (t < 3) _tragar(canvas, size, t, false);
      if (t >= 2.8) _nacer(canvas, size, t);
    }
    canvas.restore();
  }

  static double _escala(Size s) => math.min(s.width, s.height) / 720;

  void _disco(
    Canvas canvas,
    Size size, {
    required double disco,
    required double tirar,
    required double giro,
    required double barrido,
    required double hueco,
    required double luz,
    required double radio,
    required double aro,
  }) {
    final f = foto;
    if (f == null) return;
    final e = _escala(size);
    final mitad = size.center(Offset.zero) / e;
    final hoja = f.hoja;
    final s = f.sombreador;
    final centro = hoja == null
        ? Offset.zero
        : hoja.center / e - mitad;
    var i = 0;
    for (final v in [
      mitad.dx, mitad.dy, e, disco, tirar, giro, barrido, hueco,
      hoja == null ? 1.0 : luz, radio, aro,
      centro.dx, centro.dy,
      hoja == null ? 0.0 : hoja.width / 2 / e,
      hoja == null ? 0.0 : hoja.height / 2 / e,
      fondo.r, fondo.g, fondo.b,
    ]) {
      s.setFloat(i++, v);
    }
    final pincel = Paint()..shader = s;
    final pixeles = size.width * size.height;
    // Mezclar 40 tomas por píxel pesa en ventanas grandes, y girando no se
    // nota que haya menos.
    const maximo = 1300000.0;
    if (barrido < 0.01 || pixeles <= maximo) {
      canvas.drawRect(Offset.zero & size, pincel);
      return;
    }
    final k = math.sqrt(maximo / pixeles);
    final w = (size.width * k).ceil();
    final h = (size.height * k).ceil();
    final grabador = ui.PictureRecorder();
    Canvas(grabador)
      ..scale(w / size.width, h / size.height)
      ..drawRect(Offset.zero & size, pincel);
    final dibujo = grabador.endRecording();
    final imagen = dibujo.toImageSync(w, h);
    canvas.drawImageRect(
      imagen,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    imagen.dispose();
    dibujo.dispose();
  }

  void _tragar(Canvas canvas, Size size, double t, bool vuelve) {
    double tr(double a, double b) => _tr(t, a, b);
    final double hueco;
    if (t < 2.5) {
      final q = tr(0, 0.5) - 1;
      hueco = 34 * (1 + 3 * q * q * q + 2 * q * q) + 16 * tr(0.4, 2.2);
    } else {
      hueco =
          50 *
          (1 + 0.34 * math.sin(tr(2.5, 2.68) * math.pi)) *
          (1 - _pot(tr(2.62, 2.9), 2.2));
    }
    final velo = vuelve || foto?.hoja == null
        ? 1.0
        : _bajoVelo + (1 - _bajoVelo) * _mece(tr(0, 0.5));
    final pulso =
        _pot(math.max(0, math.cos((t % 0.5) / 0.5 * math.pi / 2)), 5) *
        tr(0.9, 1.3);
    _disco(
      canvas,
      size,
      disco: _mece(tr(0.12, 1.3)),
      tirar: _pot(tr(0.15, 2.3), 2.1),
      giro: 0.35 * _mece(tr(0, 0.9)) + 9 * _pot(tr(0.3, 2.5), 2.3),
      barrido: 6.28 * _pot(tr(1, 2), 1.7),
      hueco: t <= 0 ? 0 : math.max(0.0, hueco),
      luz: velo / _bajoVelo,
      radio: 318 * (1 + 0.025 * pulso),
      aro: tr(0, 0.3),
    );
    if (t >= 2.6) return;

    // El logo recorre el disco como la aguja de un tocadiscos.
    final e = _escala(size);
    final centro = size.center(Offset.zero);
    final sitio =
        logo ?? Rect.fromCenter(center: const Offset(24, 30), width: 24, height: 24);
    final inicio = (sitio.center - centro) / e;
    final r0 = math.max(2.0, inicio.distance);
    final a0 = inicio.direction;
    final lado = sitio.width / e;
    final u = _pot(tr(1.0, 2.6), 1.25);
    final tira = _mece(tr(0.3, 1.1));
    double giro(double r) =>
        1.1 *
        (math.log(1 + _pot(255 / r, 4)) - math.log(1 + _pot(255 / r0, 4)));
    Offset en(double v) {
      final r = math.max(
        2.0,
        r0 * _pot(1 - v.clamp(0.0, 1.0), 1.6),
      );
      return Offset.fromDirection(a0 + giro(r), r);
    }

    final tam = u <= 0
        ? _mix(lado, 40, tira)
        : _mix(40, 64, math.min(1, u * 2.6)) - 54 * _pot(u, 3.2);
    canvas
      ..save()
      ..translate(centro.dx, centro.dy)
      ..scale(e);
    if (u > 0.01) {
      final cola = math.max(0.0, u - 0.3);
      pintarCinta(
        canvas,
        [for (var i = 0; i <= 60; i++) en(cola + (u - cola) * i / 60)],
        (z) => tam * 0.16 * z * z,
        kCrema,
      );
    }
    final aqui = en(u);
    final tiembla = u > 0 ? 0.0 : tira * 1.3;
    final rumbo = (en(u + 0.006) - aqui).direction;
    final estira = 1 + 0.55 * u * u;
    canvas
      ..translate(
        aqui.dx + tiembla * math.sin(t * 71),
        aqui.dy + tiembla * math.cos(t * 83),
      )
      ..rotate(rumbo)
      ..scale(estira, 1 / math.sqrt(estira))
      ..rotate(-rumbo + u * u * 5);
    pintarLogo(canvas, tam);
    if (velo < 1) {
      canvas.drawCircle(
        Offset.zero,
        tam / 2,
        Paint()..color = Colors.black.withValues(alpha: 1 - velo),
      );
    }
    canvas.restore();
  }

  void _nacer(Canvas canvas, Size size, double t) {
    double tr(double a, double b) => _tr(t, a, b);
    final m = MedidasActualizacion.de(size);
    final e = m.lado / 184;
    final centro = size.center(Offset.zero);
    final sube = _mece(tr(5.1, 5.95));
    final cy = _mix(0, (m.centroLogo.dy - centro.dy) / e, sube);
    final yBarra = (m.yBarra - centro.dy) / e;
    final k = _mix(240, 184, sube) / 512;
    const k0 = 240 / 512;
    final rf = kRadioLogo * k;
    const golpes = [3.0, 3.34, 3.68];
    const radios = [7.0, 26.0, 62.0, kRadioLogo * k0];

    canvas
      ..save()
      ..translate(centro.dx, centro.dy)
      ..scale(e);

    var r = radios[0] * _sale(tr(2.8, 2.95));
    for (var i = 0; i < 3; i++) {
      final s = t - golpes[i];
      if (s > 0) {
        r +=
            (radios[i + 1] - radios[i]) *
            (1 - math.exp(-9 * s) * math.cos(15 * s));
      }
    }
    if (t > 5) r = rf;

    // Gota que se queda abajo al subir el logo: de ahí sale la barra.
    final suelta = tr(5.2, 5.5);
    if (suelta > 0 && t < 5.62) {
      final y1 = cy + rf - 3;
      final rompe = tr(5.34, 5.54);
      final pincel = Paint()
        ..color = barra.withValues(alpha: 1 - tr(5.52, 5.62));
      canvas.drawCircle(Offset(0, yBarra), 6.5 * _sale(suelta), pincel);
      if (rompe < 1 && y1 < yBarra - 3) {
        final w = 9 * (1 - rompe);
        final ya = _mix(y1, yBarra - 3, rompe);
        canvas.drawPath(
          Path()
            ..moveTo(-w, ya)
            ..quadraticBezierTo(-w * 0.12, (ya + yBarra) / 2, -4.5, yBarra)
            ..lineTo(4.5, yBarra)
            ..quadraticBezierTo(w * 0.12, (ya + yBarra) / 2, w, ya)
            ..close(),
          pincel,
        );
      }
    }

    final medio = Offset(0, cy);
    canvas.drawCircle(medio, math.max(0, r), Paint()..color = kMorado);

    for (var i = 0; i < 3; i++) {
      final l = kLineas[i];
      final golpe = golpes[i];
      final llega = 4.34 + i * 0.17;
      final grueso = l.grosor * k;
      final a = (l.a - const Offset(256, 256)) * k;
      final lejos = 178.0 + i * 46;
      if (t > golpe && t < llega) {
        final abre = _sale(tr(golpe, golpe + 0.46));
        final z = tr(golpe + 0.4, llega);
        final radio = z > 0
            ? _mix(lejos, a.distance, z * z)
            : _mix(radios[i], lejos, abre);
        final largo = _mix(math.pi * 2, 0.3, _pot(z, 0.62));
        final cabeza = a.direction - (1 - _mece(z)) * 2.3 * math.pi;
        final puntos = <Offset>[];
        for (var n = 0; n <= 80; n++) {
          final q = 1 - n / 80;
          final rr = _mix(
            radio,
            _mix(radio, lejos, 0.9),
            _pot(q, 1.2) * math.min(1, z * 3),
          );
          puntos.add(medio + Offset.fromDirection(cabeza - q * largo, rr));
        }
        final gordo = _mix(2.4, grueso, _pot(z, 1.4));
        final cola = _mix(2.4, 0.5, math.min(1, z * 3));
        final color = kCrema.withValues(alpha: math.min(1, (t - golpe) * 8));
        pintarCinta(canvas, puntos, (q) => _mix(cola, gordo, q * q * q), color);
        if (z > 0) {
          canvas.drawCircle(puntos.last, gordo / 2, Paint()..color = color);
        }
      }
      if (t >= llega) {
        // Se clava como una cuerda y vibra hasta quedarse quieta.
        final s = t - llega;
        final d = _sale(tr(llega, llega + 0.3));
        final amplitud = 34 * d * d * math.exp(-4.6 * s) * math.cos(40 * s);
        final cuerda = Path();
        for (var n = 0; n <= 56; n++) {
          final q = d * n / 56;
          final p = 1 - q;
          var punto = l.a * (p * p) + l.control * (2 * p * q) + l.b * (q * q);
          final tg =
              (l.control - l.a) * (2 * p) + (l.b - l.control) * (2 * q);
          final v = amplitud * math.sin((2 + i) * math.pi * n / 56);
          punto += Offset(-tg.dy, tg.dx) / tg.distance * v;
          n == 0
              ? cuerda.moveTo(punto.dx, punto.dy)
              : cuerda.lineTo(punto.dx, punto.dy);
        }
        canvas
          ..save()
          ..translate(0, cy)
          ..scale(k)
          ..translate(-256, -256)
          ..drawPath(
            cuerda,
            Paint()
              ..color = kCrema
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = l.grosor,
          )
          ..restore();
      }
    }

    // La última cuerda lanza el punto verde, que bota hasta su sitio.
    final s = t - 4.92;
    if (s > 0) {
      var x = kPunto.dx;
      var y = kPunto.dy;
      var aplasta = 0.0;
      if (s < 0.4) {
        final v = s / 0.4;
        x = _mix(389, 382, v) + 50 * math.sin(v * math.pi);
        y = 192 - 260 * v + 412 * v * v;
      } else if (s < 0.64) {
        final v = (s - 0.4) / 0.24;
        y = 344 - 4 * 50 * v * (1 - v);
        aplasta = math.max(0, 1 - v * 5);
      } else if (s < 0.8) {
        final v = (s - 0.64) / 0.16;
        y = 344 - 4 * 15 * v * (1 - v);
        aplasta = math.max(0, 0.5 - v * 3);
      }
      canvas
        ..save()
        ..translate((x - 256) * k, cy + (y - 256 + aplasta * 8) * k)
        ..scale(1 + 0.3 * aplasta, 1 - 0.34 * aplasta)
        ..drawCircle(
          Offset.zero,
          kRadioPunto * k * math.min(1, s * 14),
          Paint()..color = kLima,
        )
        ..restore();
    }
    canvas.restore();
  }

  void _devolver(Canvas canvas, Size size, double t) {
    double tr(double a, double b) => _tr(t, a, b);
    if (t >= 0.75) {
      _tragar(
        canvas,
        size,
        2.58 * _pot(1 - tr(0.75, finSalida), 1.25),
        true,
      );
      return;
    }
    final z = _mece(tr(0, 0.5));
    final c = _mece(tr(0.38, 0.75));
    if (c > 0) {
      _disco(
        canvas,
        size,
        disco: 1,
        tirar: 1,
        giro: 9,
        barrido: 6.28,
        hueco: 50 * c,
        luz: 1,
        radio: 318,
        aro: c,
      );
    }
    final m = MedidasActualizacion.de(size);
    final centro = size.center(Offset.zero);
    canvas
      ..save()
      ..translate(centro.dx, _mix(m.centroLogo.dy, centro.dy, z))
      ..scale(1 - 0.965 * c)
      ..rotate(c * 3);
    pintarLogo(canvas, m.lado);
    canvas.restore();
  }

  @override
  bool shouldRepaint(PintorVinilo viejo) =>
      viejo.foto != foto || viejo.alReves != alReves || viejo.fondo != fondo;
}
